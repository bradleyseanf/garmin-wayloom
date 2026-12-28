"""Stage locally signed programs and let the owner-only main workflow publish them."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import time
import xml.etree.ElementTree as ET

import release_gate as gate
import watch_bundle
from release_gate import require, run

ROOT = Path(__file__).resolve().parents[1]
LOCK = ROOT / 'release/SHA256SUMS'
APP = ET.parse(ROOT / "resources/strings.xml").findtext("string[@id='AppName']")
REPO = "bradleyseanf/garmin-" + APP.lower()
VERSION = ET.parse(ROOT / "manifest.xml").getroot()[0].attrib["version"]
TAG = "v" + VERSION
PRODUCTS = [APP] + (["WayloomWorkout"] if (ROOT / "field.xml").exists() else [])
FILES = sorted([f"{name}-{size}mm.prg" for name in PRODUCTS for size in (41, 45)]
               + [f"{name}-Watches.zip" for name in PRODUCTS])


def limit(name):
    return 48_000_000 if name.endswith("-Watches.zip") else 2_000_000


def api(path, *args):
    return json.loads(run("gh", "api", f"repos/{REPO}/{path}", *args))


def digest(data):
    return hashlib.sha256(data).hexdigest()


def sums(binaries):
    require(sorted(binaries) == FILES, "Unexpected program list.")
    lines = []
    for name in FILES:
        data = binaries[name]
        require(0 < len(data) <= limit(name), "Bad program size.")
        lines.append(f"{digest(data)}  {name}\n")
    return "".join(lines).encode("ascii")


def verify_builds(sha, dev_only=False):
    gate.verify_builds(REPO, "venu", sha, dev_only)
    require(not gate.tagged(REPO, TAG), "That tag already exists.")


def local_key():
    require(not os.environ.get("CI"), "The signing step runs on your own Mac.")
    key = Path(os.environ["GARMIN_KEY"]).resolve(strict=True)
    require(ROOT not in key.parents and key.is_file(), "Keep the signing key outside the repository.")
    return key


def build(mode):
    subprocess.run(["scripts/build.sh", mode], cwd=ROOT, check=True, timeout=1200)


def outputs():
    folder = ROOT / "bin"
    files = [folder / name for name in FILES]
    checksum = folder / "SHA256SUMS"
    require(not folder.is_symlink() and not any(path.is_symlink() for path in [*files, checksum]),
            "Build outputs cannot be symlinks.")
    for product in PRODUCTS:
        content = watch_bundle.export(product, folder)
        require(0 < len(content) <= limit(product + "-Watches.zip"), "Unexpected watch bundle size.")
        (folder / (product + "-Watches.zip")).write_bytes(content)
    data = sums({path.name: path.read_bytes() for path in files})
    checksum.write_bytes(data)
    return files, checksum, data


def prepare():
    local_key()
    build("release")
    build("package")
    _, _, manifest = outputs()
    require(not LOCK.parent.is_symlink() and not LOCK.is_symlink(), "Check the release path.")
    LOCK.parent.mkdir(exist_ok=True)
    LOCK.write_bytes(manifest)
    print(f"Commit release/SHA256SUMS with {TAG} and push dev.")


def drafts_for(sha):
    return [r for r in api("releases?per_page=100") if r["draft"] and
            r["tag_name"] == TAG and r["target_commitish"] == sha]


def stage(notes, before_main):
    key = local_key()
    require(run("gh", "api", "user", "--jq", ".login") == REPO.split("/")[0], "Use the release owner account.")
    require(not run("git", "status", "--porcelain"), "Commit your changes first.")
    notes = Path(notes).resolve(strict=True)
    require(notes.is_file() and notes.suffix == ".md" and notes != key, "Choose a Markdown notes file.")
    sha = run("git", "rev-parse", "HEAD")
    verify_builds(sha, before_main)
    require(not drafts_for(sha), "A draft exists. Review the draft and retry its publish job.")
    for mode in ("test", "release", "package"):
        build(mode)
    require(not run("git", "status", "--porcelain"), "Unexpected build changes.")
    files, checksum, data = outputs()
    require(LOCK.is_file() and not LOCK.is_symlink() and LOCK.read_bytes() == data,
            "Signed files differ. Run prepare with the intended profiles and commit the checksums.")
    verify_builds(sha, before_main)
    run("gh", "release", "create", TAG, "--repo", REPO, "--draft", "--target", sha,
        "--title", f"{APP} {VERSION}", "--notes-file", str(notes), *map(str, files), str(checksum))
    for attempt in range(8):
        drafts = drafts_for(sha)
        if drafts:
            break
        time.sleep(2)
    require(len(drafts) == 1, "Expected exactly one draft for this revision.")
    release_id = drafts[0]["id"]
    print(f"Draft {release_id}, SHA256SUMS {digest(data)}")
    if before_main:
        print("Fast-forward main to this commit. A passing main build will publish the signed draft.")
    else:
        print(run("gh", "workflow", "run", "release.yml", "--repo", REPO, "--ref", "main",
                  "-f", f"release_id={release_id}", "-f", f"checksum={digest(data)}"))


def publish():
    env = os.environ
    sha = gate.authorize(REPO)
    if gate.tagged(REPO, TAG):
        print(f"{TAG} already exists. Leaving it unchanged.")
        return
    require(LOCK.is_file() and not LOCK.is_symlink(), "Commit release/SHA256SUMS before promotion.")
    checksum = digest(LOCK.read_bytes())
    verify_builds(sha)
    if env["GITHUB_EVENT_NAME"] == "push":
        drafts = drafts_for(sha)
        require(len(drafts) == 1, "Missing signed draft. Run release.py stage on the same commit.")
        release_id = str(drafts[0]["id"])
    else:
        release_id = env["RELEASE_ID"]
        require(env.get("CHECKSUM") == checksum, "Checksum does not match this commit.")
    require(re.fullmatch(r"[0-9]{1,19}", release_id), "Malformed release ID.")
    path = "releases/" + release_id
    draft = api(path)
    require(draft["draft"] and not draft["prerelease"] and draft["author"]["login"] == env["GITHUB_ACTOR"]
            and draft["target_commitish"] == sha and draft["tag_name"] == TAG, "Unexpected draft.")
    require(sorted(a["name"] for a in draft["assets"]) == sorted([*FILES, "SHA256SUMS"]),
            "The draft must contain just the programs and their checksums.")
    blobs = {}
    for asset in draft["assets"]:
        require(asset["uploader"]["login"] == env["GITHUB_ACTOR"] and asset["state"] == "uploaded" and 0 < asset["size"] <= limit(asset["name"]), "Bad upload.")
        data = subprocess.check_output(["gh", "api", f"repos/{REPO}/releases/assets/{asset['id']}",
                                        "-H", "Accept: application/octet-stream"], timeout=120)
        require(len(data) == asset["size"] and asset["digest"] == "sha256:" + digest(data), "Broken asset.")
        blobs[asset["name"]] = data
    manifest = blobs.pop("SHA256SUMS")
    require(digest(manifest) == checksum and manifest == sums(blobs), "Signed downloads changed.")
    # Reading a binary may increment the download counter.
    latest = api(path)
    require(all(draft[key] == latest[key] for key in (
        "draft", "prerelease", "tag_name", "target_commitish", "name", "body", "author"
    )), "Draft changed during verification.")
    def inventory(release):
        return sorted((a["id"], a["name"], a["size"], a["digest"], a["state"], a["uploader"]["login"]) for a in release["assets"])
    require(inventory(latest) == inventory(draft), "Uploads changed during verification.")
    verify_builds(sha)
    published = api(path, "--method", "PATCH", "-F", "draft=false", "-f", "make_latest=true")
    require(not published["draft"] and published["tag_name"] == TAG, "Publication incomplete.")
    print(published["html_url"])


if __name__ == "__main__":
    require(re.fullmatch(r"[0-9]+\.[0-9]+\.[0-9]+", VERSION), "Use a three-part release version.")
    if (ROOT / "field.xml").exists():
        require(ET.parse(ROOT / "field.xml").getroot()[0].attrib["version"] == VERSION, "Field version mismatch.")
    parser = argparse.ArgumentParser(description=__doc__)
    tasks = parser.add_subparsers(dest="task", required=True)
    tasks.add_parser("prepare")
    staging = tasks.add_parser("stage")
    staging.add_argument("notes")
    staging.add_argument("--before-main", action="store_true")
    tasks.add_parser("publish")
    args = parser.parse_args()
    if args.task == "prepare":
        prepare()
    elif args.task == "stage":
        stage(args.notes, args.before_main)
    else:
        publish()
