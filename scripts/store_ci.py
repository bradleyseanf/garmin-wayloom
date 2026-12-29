"""Qualify owner main pushes and build store packages on a private signing host."""
import csv
import hashlib
import json
import os
from pathlib import Path, PurePosixPath
import re
import stat
import subprocess
import sys
import xml.etree.ElementTree as ET
import zipfile

ROOT = Path(__file__).resolve().parents[1]
SDK_VERSION = "9.3.1"
PRIVATE_REPO = "bradleyseanf/garmin-store-signing"
SHA = re.compile(r"[0-9a-f]{40}")
VERSION = re.compile(r"[0-9]+\.[0-9]+\.[0-9]+")
HEX = re.compile(r"[0-9a-f]{64}")
MAX_MEMBER = 32_000_000
MAX_PACKAGE = 128_000_000
PRODUCTS = {
    "garmin-wayloom": [
        ("Wayloom", "manifest.xml", "monkey.jungle", "f6acd6aa710940ed95d3a8f639cad777", "watch-app"),
        ("WayloomWorkout", "field.xml", "field.jungle", "615fdd935d2c429da377ec0290d24fef", "datafield"),
    ],
    "garmin-thermlet": [("Thermlet", "manifest.xml", "monkey.jungle", "adc19f90f7b64b38ba629b2d98f397ef", "watch-app")],
    "garmin-stillcue": [("Stillcue", "manifest.xml", "monkey.jungle", "4b49239dcb144af39b8d53c1df0851e1", "watch-app")],
    "garmin-roomtap": [("Roomtap", "manifest.xml", "monkey.jungle", "af492ae4889a4ff0bc31e5b83201d99b", "watch-app")],
}


def run(root, *args):
    return subprocess.check_output(args, cwd=root, text=True, timeout=90).strip()


def listings(repo):
    require(repo.startswith("bradleyseanf/") and repo.split("/")[-1] in PRODUCTS,
            "Repository not authorized for signing.")
    return PRODUCTS[repo.split("/")[-1]]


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
    env = os.environ
    repo = env.get("GITHUB_REPOSITORY", "")
    products = listings(repo)
    sha = env.get("GITHUB_SHA", "")
    require(env.get("GITHUB_EVENT_NAME") == "push" and env.get("GITHUB_REF") == "refs/heads/main"
            and env.get("GITHUB_ACTOR") == "bradleyseanf"
            and env.get("GITHUB_TRIGGERING_ACTOR") == "bradleyseanf"
            and SHA.fullmatch(sha) and run(ROOT, "git", "rev-parse", "HEAD") == sha,
            "Only the owner main push qualifies.")
    before = env.get("PUSH_BEFORE", "")
    require(SHA.fullmatch(before) and before != "0" * 40 and before != sha,
            "Expected the previous main revision.")
    require(subprocess.run(["git", "merge-base", "--is-ancestor", before, sha],
                           cwd=ROOT, timeout=30).returncode == 0, "Main must advance.")
    names = [product[1] for product in products]
    previous = [subprocess.check_output(["git", "show", f"{before}:{name}"],
                                       cwd=ROOT, timeout=30) for name in names]
    current = [(ROOT / name).read_bytes() for name in names]
    for product, source in zip(products, current):
        require((app(source).get("id"), app(source).get("type")) == product[3:],
                "Unexpected store listing.")
    eligible = versions(current, previous)
    with open(env["GITHUB_OUTPUT"], "a", encoding="ascii") as output:
        output.write("eligible=" + str(eligible).lower() + "\n")
    print("Versioned store intent." if eligible else "No store version increment.")


def read_index(root, products):
    with (root / "devices.csv").open(encoding="utf-8", newline="") as source:
        rows = list(csv.DictReader(source))
    names = [row["device"] for row in rows]
    parts = [p for row in rows for p in [row["part"], *row["regional"].split()]]
    require(rows and len(names) == len(set(names)) and len(parts) == len(set(parts))
            and all(re.fullmatch(r"[a-z0-9]+", name) for name in names)
            and all(re.fullmatch(r"006-B[0-9]+-[0-9]{2}", p) for p in parts),
            "Invalid or duplicate device/region index.")
    for product in products:
        node = app((root / product[1]).read_bytes())
        selected = rows if product[4] != "datafield" else [
            r for r in rows if r.get("workout") == "1"]
        expected = sorted(r["device"] for r in selected)
        actual = sorted(p.get("id") for p in node.findall("./{*}products/{*}product"))
        require(actual == expected, "Manifest and device index differ.")
    return rows


def validate_jungle(root, file, manifest, device_ids):
    """The private signer accepts only the currently used declarative settings."""
    seen = set()
    for line in (root / file).read_text().splitlines():
        if not line.strip():
            continue
        name, sep, value = line.partition("=")
        name, value = name.strip(), value.strip()
        require(sep and name not in seen, "Invalid/duplicate Jungle setting.")
        seen.add(name)
        if name == "project.manifest":
            require(value == manifest, "Unexpected Jungle manifest.")
            continue
        prefix, _, setting = name.partition(".")
        require(prefix in {"base", *device_ids}
                and setting in ("sourcePath", "resourcePath", "excludeAnnotations"),
                "Unapproved Jungle setting: " + name)
        if setting == "excludeAnnotations":
            require(all(re.fullmatch(r"[A-Za-z][A-Za-z0-9_]*", x) for x in value.split(";")),
                    "Invalid annotation exclusion.")
            continue
        for entry in value.split(";"):
            if entry == "$(" + "base.resourcePath)":
                require(setting == "resourcePath", "Invalid Jungle path reference.")
                continue
            relative = PurePosixPath(entry)
            require(re.fullmatch(r"[A-Za-z0-9_/-]+", entry)
                    and not relative.is_absolute() and ".." not in relative.parts
                    and (root / entry).is_dir() and root in (root / entry).resolve().parents,
                    "Unexpected Jungle source/resource path.")
    require("project.manifest" in seen and "base.sourcePath" in seen
            and "base.resourcePath" in seen, "Incomplete Jungle configuration.")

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
        # Garmin's SDK uses an archive format libarchive understands on macOS.
        # Use that same reader on Ubuntu, without extracting files onto the host.
        listing = subprocess.check_output(["bsdtar", "-tf", str(path)], text=True, timeout=120).splitlines()
        details = subprocess.check_output(["bsdtar", "-tvf", str(path)], text=True, timeout=120).splitlines()
        require(len(listing) == len(details) and len(listing) == len(set(listing))
                and len(listing) <= 2000, "Invalid SDK archive inventory.")
        for name, line in zip(listing, details):
            require(safe_name(name) and line.startswith(("-", "d")), "Unexpected SDK archive entry.")
            if line.startswith("d"):
                continue
            fields = line.split(maxsplit=5)
            require(len(fields) >= 5 and fields[4].isdigit(), "Unrecognized SDK archive member size.")
            add(name, int(fields[4]), lambda: subprocess.check_output(
                ["bsdtar", "-xOf", str(path), "--", name], timeout=120))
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


def isolated_compile(root, sdk, key, profiles_dir, output, args):
    """Run only vendor compiler in a networkless, read-only input sandbox."""
    fonts = profiles_dir.parent / "Fonts"
    cmd = ["bwrap", "--unshare-all", "--die-with-parent", "--new-session",
           "--clearenv", "--setenv", "HOME", "/home/signer",
           "--setenv", "PATH", "/sdk/bin:/usr/bin:/bin",
           "--ro-bind", "/usr", "/usr",
           "--symlink", "usr/bin", "/bin", "--symlink", "usr/lib", "/lib",
           "--symlink", "usr/lib64", "/lib64",
           "--dir", "/etc", "--ro-bind-try", "/etc/ld.so.cache", "/etc/ld.so.cache",
           "--ro-bind-try", "/etc/alternatives", "/etc/alternatives",
           "--ro-bind-try", "/etc/java-17-openjdk", "/etc/java-17-openjdk",
           "--ro-bind-try", "/etc/fonts", "/etc/fonts",
           "--proc", "/proc", "--dev", "/dev", "--tmpfs", "/tmp",
           "--dir", "/home/signer", "--dir", "/home/signer/.Garmin",
           "--dir", "/home/signer/.Garmin/ConnectIQ",
           "--ro-bind", str(sdk.parent), "/sdk",
           "--ro-bind", str(profiles_dir), "/home/signer/.Garmin/ConnectIQ/Devices",
           "--ro-bind", str(root), "/src",
           "--ro-bind", str(key), "/key.der",
           "--bind", str(output), "/out", "--chdir", "/src"]
    if fonts.is_dir():
        cmd += ["--ro-bind", str(fonts), "/home/signer/.Garmin/ConnectIQ/Fonts"]
    cmd += ["/sdk/bin/monkeyc", *args]
    # No fallback to the host compiler if isolation cannot be established.
    subprocess.run(cmd, check=True, timeout=1200, env={"PATH": "/usr/bin:/bin"})


def verify_public_key(public, private):
    """Normalize an SDK package's public key and compare to the original key."""
    expected = subprocess.check_output(["openssl", "pkey", "-inform", "DER", "-in", str(private),
                                        "-pubout", "-outform", "DER"], timeout=30)
    for variant in (["pkey", "-pubin", "-inform", "DER"],
                    ["pkey", "-pubin", "-inform", "PEM"],
                    ["rsa", "-RSAPublicKey_in", "-inform", "DER"]):
        candidate = subprocess.run(["openssl", *variant, "-pubout", "-outform", "DER"],
                                   input=public, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL,
                                   timeout=30)
        if candidate.returncode == 0:
            require(candidate.stdout == expected, "Package was signed with the wrong public key.")
            return
    raise ValueError(f"Unrecognized SDK public key format ({len(public)} bytes); do not upload.")


def sign():
    env = os.environ
    root = (Path(env.get("GITHUB_WORKSPACE", "/missing")) / "source").resolve()
    repo, version, sha = (env.get(k, "") for k in ("SOURCE_REPOSITORY", "SOURCE_VERSION", "SOURCE_SHA"))
    products = listings(repo)
    require(env.get("GITHUB_REPOSITORY") == PRIVATE_REPO
            and env.get("GITHUB_REF") == "refs/heads/main"
            and env.get("GITHUB_EVENT_NAME") in ("schedule", "workflow_dispatch")
            and env.get("GITHUB_ACTOR") == "bradleyseanf"
            and env.get("GITHUB_TRIGGERING_ACTOR") == "bradleyseanf"
            and SHA.fullmatch(sha) and run(root, "git", "rev-parse", "HEAD") == sha
            and VERSION.fullmatch(version) and root not in Path(__file__).resolve().parents,
            "Run the privately installed signer, not a public checkout script.")
    require(not run(root, "git", "status", "--porcelain"), "Expected a clean checkout.")
    require(all(line.startswith(("100644 ", "100755 ")) for line in
                run(root, "git", "ls-files", "-s").splitlines()), "No source symlinks or submodules.")
    require(sys.platform == "linux", "Use the dedicated Ubuntu signer.")
    sdk = Path(env.get("GARMIN_SDK_BIN", "/missing")).resolve()
    compiler = sdk / "monkeyc"
    require(sdk.name == "bin" and compiler.is_file() and root not in sdk.parents,
            "Configure the official SDK Manager SDK bin directory.")
    compiler_version = subprocess.check_output([str(compiler), "--version"], text=True, timeout=60)
    require(re.search(r"(?<!\d)" + re.escape(SDK_VERSION) + r"(?!\d)", compiler_version),
            "The approved Garmin SDK version does not match.")
    rows = read_index(root, products)
    profiles_dir = Path.home() / ".Garmin/ConnectIQ/Devices"
    profile_check(profiles_dir, rows)
    for product, manifest, jungle, ident, kind in products:
        node = app((root / manifest).read_bytes())
        require((node.get("id"), node.get("type"), node.get("version")) == (ident, kind, version),
                "Listing version or identity does not match.")
        validate_jungle(root, jungle, manifest, {r["device"] for r in rows})
    key = Path.home() / ".config/garmin-store" / (repo.split("/")[1] + ".der")
    fingerprint = key_fingerprint(key, env.get("GARMIN_EXPECTED_KEY_SHA256", ""), root=root)
    require(not (root / "bin").exists() and not (root / "dist").exists(),
            "Expected fresh checkout with no generated output.")
    output = root / "bin"
    output.mkdir(mode=0o700)
    for product, manifest, jungle, _, _ in products:
        common = ["-f", jungle, "-y", "/key.der", "-l", "3", "-w", "-r", "-O", "2z"]
        for size in ("41", "45"):
            isolated_compile(root, sdk, key, profiles_dir, output,
                             [*common, "-d", "venu4" + size + "mm", "-o", f"/out/{product}-{size}mm.prg"])
        isolated_compile(root, sdk, key, profiles_dir, output,
                         [*common, "-e", "-o", f"/out/{product}.iq"])
    key_bytes = key.read_bytes()
    deliver = root / "dist/store"
    deliver.mkdir(parents=True, exist_ok=False)
    checksums, listing = [], []
    for product, manifest, _, _, kind in products:
        package = root / "bin" / (product + ".iq")
        source = (root / manifest).read_bytes()
        targets = rows if kind != "datafield" else [row for row in rows if row.get("workout") == "1"]
        verify_public_key(package_members(package)["dev_key.pub"], key)
        count = check_package(package, source, targets, root / "bin", key_bytes)
        payload = package.read_bytes()
        (deliver / package.name).write_bytes(payload)
        checksums.append(f"{hashlib.sha256(payload).hexdigest()}  {package.name}\n")
        listing.append({"file": package.name, "id": app(source).get("id"),
                        "type": app(source).get("type"), "regional_programs": count})
    (deliver / "SHA256SUMS").write_text("".join(sorted(checksums)), encoding="ascii")
    (deliver / "BUILD.json").write_text(json.dumps({
        "repository": repo, "commit": sha, "version": version, "sdk": SDK_VERSION,
        "public_key_sha256": fingerprint, "listings": listing,
    }, indent=2) + "\n", encoding="ascii")
    print("Verified store IQ files:", ", ".join(item["file"] for item in listing))


if __name__ == "__main__":
    try:
        if sys.argv[1:] == ["intent"]:
            intent()
        elif sys.argv[1:] == ["sign"]:
            sign()
        elif len(sys.argv) == 4 and sys.argv[1] == "verify-dev-key":
            verify_public_key(package_members(Path(sys.argv[3]))["dev_key.pub"], Path(sys.argv[2]))
        else:
            raise ValueError("Use intent or sign.")
    except ValueError as exc:
        sys.exit(str(exc))
