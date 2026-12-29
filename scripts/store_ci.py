"""Qualify owner main pushes and build store packages on a private signing host."""
import hashlib
import json
import os
from pathlib import Path, PurePosixPath
import re
import stat
import subprocess
import sys
import tarfile
import xml.etree.ElementTree as ET
import zipfile

import profiles
import release
import release_gate as gate

ROOT = release.ROOT
SDK_VERSION = "9.3.1"
PRIVATE_REPO = "bradleyseanf/garmin-store-signing"
SHA = re.compile(r"[0-9a-f]{40}")
VERSION = re.compile(r"[0-9]+\.[0-9]+\.[0-9]+")
HEX = re.compile(r"[0-9a-f]{64}")
MAX_MEMBER = 32_000_000
MAX_PACKAGE = 128_000_000
MANIFESTS = ["manifest.xml"] + (["field.xml"] if (ROOT / "field.xml").exists() else [])


def require(condition, message):
    if not condition:
        raise ValueError(message)


def app(xml):
    target = ET.fromstring(xml)[0]
    require(VERSION.fullmatch(target.get("version", "")), "Use a three-part version.")
    return target


def versions(current, previous):
    """A new version must preserve each listing's application ID/type."""
    require(len(current) == len(previous) and len(current) in (1, 2),
            "Unexpected number of listings.")
    new, old = [app(x) for x in current], [app(x) for x in previous]
    for a, b in zip(new, old):
        require(all(a.get(k) == b.get(k) for k in ("id", "type")),
                "Do not change an existing store listing identity.")
    require(len({x.get("id") for x in new}) == len(new)
            and len({x.get("version") for x in new}) == 1
            and len({x.get("version") for x in old}) == 1,
            "Listings must have distinct IDs and a common version.")
    def parts(node):
        return tuple(map(int, node.get("version").split(".")))
    require(parts(new[0]) >= parts(old[0]), "Do not decrease the store version.")
    return parts(new[0]) > parts(old[0])


def intent():
    sha = gate.authorize(release.REPO)
    require(os.environ.get("GITHUB_EVENT_NAME") == "push", "Only a main push qualifies.")
    before = os.environ.get("PUSH_BEFORE", "")
    require(SHA.fullmatch(before) and before != "0" * 40 and before != sha,
            "Expected the previous main revision.")
    require(subprocess.run(["git", "merge-base", "--is-ancestor", before, sha],
                           cwd=ROOT, timeout=30).returncode == 0, "Main must advance.")
    previous = [subprocess.check_output(["git", "show", f"{before}:{name}"],
                                       cwd=ROOT, timeout=30) for name in MANIFESTS]
    current = [(ROOT / name).read_bytes() for name in MANIFESTS]
    eligible = versions(current, previous)
    with open(os.environ["GITHUB_OUTPUT"], "a", encoding="ascii") as output:
        output.write("eligible=" + str(eligible).lower() + "\n")
    print("Versioned store intent." if eligible else "No store version increment.")


def profile_check(folder, rows):
    """Reject our generated CI profiles and incomplete official region data."""
    require(folder.is_dir() and not folder.is_symlink(), "Missing SDK Manager device library.")
    for row in rows:
        path = folder / row["device"] / "compiler.json"
        require(path.is_file() and not path.is_symlink(), "Missing device: " + row["device"])
        data = json.loads(path.read_text(encoding="utf-8"))
        require(data.get("deviceId") == row["device"]
                and not data.get("displayName", "").endswith(" CI")
                and data.get("worldWidePartNumber") == row["part"],
                "Expected the full SDK Manager device profile: " + row["device"])
        actual = {p.get("number") for p in data.get("partNumbers", [])}
        require({row["part"], *row["regional"].split()} <= actual,
                "Missing official regional profiles: " + row["device"])


def key_fingerprint(path, expected, root=ROOT):
    require(HEX.fullmatch(expected or ""), "Set the original key's public SHA-256 fingerprint.")
    require(path.is_file() and not path.is_symlink(), "Missing original signing key.")
    path = path.resolve()
    require(root not in path.parents and path.stat().st_mode & 0o077 == 0,
            "Keep the original key outside the checkout with mode 600.")
    public = subprocess.check_output(["openssl", "pkey", "-inform", "DER", "-in", str(path),
                                     "-pubout", "-outform", "DER"], timeout=30)
    info = subprocess.check_output(["openssl", "pkey", "-pubin", "-inform", "DER",
                                   "-text_pub", "-noout"], input=public, timeout=30)
    require(b"4096 bit" in info, "The developer key must be RSA 4096.")
    require(hashlib.sha256(public).hexdigest() == expected,
            "Wrong signing key. Use the key that signed this existing Garmin listing.")
    return expected


def safe_name(name):
    path = PurePosixPath(name)
    return bool(name and not path.is_absolute() and not "\\" in name and
                not any(p in (".", "..") for p in name.split("/")))


def package_members(path):
    """Read SDK packages safely (ZIP or tar), without extracting anything."""
    require(path.is_file() and not path.is_symlink()
            and 0 < path.stat().st_size <= MAX_PACKAGE, "Missing or oversized IQ file.")
    members, total = {}, 0

    def add(name, size, data):
        nonlocal total
        require(safe_name(name) and name not in members and 0 < size <= MAX_MEMBER,
                "Invalid IQ package member.")
        total += size
        require(total <= MAX_PACKAGE, "IQ package is oversized.")
        members[name] = data()
        require(len(members[name]) == size, "Incomplete IQ package member.")

    if zipfile.is_zipfile(path):
        with zipfile.ZipFile(path) as source:
            for item in source.infolist():
                require(safe_name(item.filename) and not stat.S_ISLNK(item.external_attr >> 16),
                        "Unexpected IQ package path.")
                if item.is_dir():
                    continue
                add(item.filename, item.file_size, lambda: source.read(item))
    else:
        with tarfile.open(path, "r:*") as source:
            for item in source:
                require(safe_name(item.name) and (item.isdir() or item.isfile()),
                        "Unexpected IQ package entry.")
                if item.isdir():
                    continue
                add(item.name, item.size, lambda: source.extractfile(item).read())
    return members


def check_package(path, source, rows, direct_folder, key_bytes):
    members = package_members(path)
    require({"manifest.xml", "manifest.sig2", "dev_key.pub"} <= members.keys(),
            "Incomplete signed SDK package.")
    markers = (b"/home/", b"/Users/", b"PRIVATE KEY", key_bytes)
    require(all(not any(marker in value for marker in markers) for value in members.values()),
            "Unexpected private content in IQ file.")
    raw, generated = app(source), app(members["manifest.xml"])
    require(all(raw.get(k) == generated.get(k) for k in ("id", "type", "entry", "version")),
            "Built the wrong listing or version.")
    expected = {p for row in rows for p in [row["part"], *row["regional"].split()]}
    products = generated.findall("./{*}products/{*}product")
    numbers = {p.get("partNumber") for p in products}
    require(len(numbers) == len(products) and numbers == expected,
            "Store package does not cover the full device and region index.")
    name = path.stem
    for product in products:
        number = product.get("partNumber")
        member = f"{number}/{name}.prg"
        require(member in members and product.get("filename") == member
                and len(product.get("sig", "")) > 32, "Missing signed program: " + number)
    for row in rows:
        if row["device"] in ("venu441mm", "venu445mm"):
            direct = direct_folder / f"{name}-{row['device'][5:]}.prg"
            require(not direct.is_symlink() and direct.read_bytes() ==
                    members[f"{row['part']}/{name}.prg"], "Direct and packaged programs differ.")
    return len(numbers)


def sign():
    env = os.environ
    sha = env.get("SOURCE_SHA", "")
    require(env.get("GITHUB_REPOSITORY") == PRIVATE_REPO
            and env.get("GITHUB_REF") == "refs/heads/main"
            and env.get("GITHUB_EVENT_NAME") in ("schedule", "workflow_dispatch")
            and env.get("GITHUB_ACTOR") == "bradleyseanf"
            and env.get("GITHUB_TRIGGERING_ACTOR") == "bradleyseanf"
            and env.get("SOURCE_REPOSITORY") == release.REPO
            and SHA.fullmatch(sha) and gate.run("git", "rev-parse", "HEAD") == sha
            and env.get("SOURCE_VERSION") == release.VERSION,
            "Run only on the private owner signer for the qualified revision.")
    require(not gate.run("git", "status", "--porcelain"), "Expected a clean checkout.")
    require(sys.platform == "linux", "Use the dedicated Ubuntu signer.")
    sdk = Path(env.get("GARMIN_SDK_BIN", "/missing"))
    compiler = sdk / "monkeyc"
    require(sdk.is_absolute() and compiler.is_file() and sdk.resolve() != ROOT and ROOT not in sdk.resolve().parents,
            "Configure the official SDK Manager SDK bin directory.")
    compiler_version = subprocess.check_output([str(compiler), "--version"], text=True, timeout=60)
    require(re.search(r"(?<!\d)" + re.escape(SDK_VERSION) + r"(?!\d)", compiler_version),
            "The approved Garmin SDK version does not match.")
    rows = profiles.read_index()
    profile_check(Path.home() / ".Garmin/ConnectIQ/Devices", rows)
    require(all(app((ROOT / m).read_bytes()).get("version") == release.VERSION for m in MANIFESTS),
            "Listing versions do not match.")
    key = Path.home() / ".config/garmin-store" / (release.REPO.split("/")[1] + ".der")
    fingerprint = key_fingerprint(key, env.get("GARMIN_EXPECTED_KEY_SHA256", ""))
    require(not (ROOT / "bin").exists() and not (ROOT / "dist").exists(),
            "Expected fresh checkout with no generated output.")
    # No GitHub/API token is needed by the compiler. Do not inherit one.
    build_env = {k: v for k, v in env.items()
                 if not k.startswith(("GITHUB_", "GH_", "ACTIONS_"))
                 and k not in ("GARMIN_KEY", "GARMIN_EXPECTED_KEY_SHA256")}
    build_env.update(GARMIN_KEY=str(key), PATH=str(sdk) + os.pathsep + env["PATH"])
    for mode in ("release", "package"):
        subprocess.run(["bash", "scripts/build.sh", mode], cwd=ROOT, env=build_env,
                       check=True, timeout=1200)
    key_bytes = key.read_bytes()
    deliver = ROOT / "dist/store"
    deliver.mkdir(parents=True, exist_ok=False)
    checksums, listing = [], []
    for product, manifest in zip(release.PRODUCTS, MANIFESTS, strict=True):
        package = ROOT / "bin" / (product + ".iq")
        source = (ROOT / manifest).read_bytes()
        targets = profiles.read_index(workout=manifest == "field.xml")
        count = check_package(package, source, targets, ROOT / "bin", key_bytes)
        payload = package.read_bytes()
        (deliver / package.name).write_bytes(payload)
        checksums.append(f"{hashlib.sha256(payload).hexdigest()}  {package.name}\n")
        listing.append({"file": package.name, "id": app(source).get("id"),
                        "type": app(source).get("type"), "regional_programs": count})
    (deliver / "SHA256SUMS").write_text("".join(sorted(checksums)), encoding="ascii")
    (deliver / "BUILD.json").write_text(json.dumps({
        "repository": release.REPO, "commit": sha, "version": release.VERSION,
        "sdk": SDK_VERSION, "public_key_sha256": fingerprint, "listings": listing,
    }, indent=2) + "\n", encoding="ascii")
    print("Verified store IQ files:", ", ".join(item["file"] for item in listing))


if __name__ == "__main__":
    try:
        if sys.argv[1:] == ["intent"]:
            intent()
        elif sys.argv[1:] == ["sign"]:
            sign()
        else:
            raise ValueError("Use intent or sign.")
    except ValueError as exc:
        sys.exit(str(exc))
