"""Stage locally signed programs and let the owner-only main workflow publish them."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import xml.etree.ElementTree as ET

ROOT = Path(__file__).resolve().parents[1]
APP = ET.parse(ROOT / "resources/strings.xml").findtext("string[@id='AppName']")
REPO = "bradleyseanf/garmin-" + APP.lower()
VERSION = ET.parse(ROOT / "manifest.xml").getroot()[0].attrib["version"]
TAG = "v" + VERSION
PRODUCTS = [APP] + (["WayloomWorkout"] if (ROOT / "field.xml").exists() else [])
FILES = sorted(f"{name}-{size}mm.prg" for name in PRODUCTS for size in (41, 45))


def require(condition, message):
    if not condition:
        sys.exit(message)


def run(*arguments):
    return subprocess.check_output(arguments, cwd=ROOT, timeout=90).decode().strip()


def api(path, *args):
    return json.loads(run("gh", "api", f"repos/{REPO}/{path}", *args))


def digest(data):
    return hashlib.sha256(data).hexdigest()


def sums(binaries):
    require(sorted(binaries) == FILES, "Unexpected program list.")
    lines = []
    for name in FILES:
        data = binaries[name]
        require(0 < len(data) <= 2_000_000, "Bad program size.")
        lines.append(f"{digest(data)}  {name}\n")
    return "".join(lines).encode("ascii")


def verify_builds(sha):
    for branch in ("dev", "main"):
        require(api(f"git/ref/heads/{branch}")["object"]["sha"] == sha,
                f"The {branch} branch has changed.")
        runs = api(f"actions/workflows/venu.yml/runs?branch={branch}&head_sha={sha}&event=push&per_page=1")
        require(runs["workflow_runs"] and runs["workflow_runs"][0]["conclusion"] == "success",
                f"Wait for a successful push build on {branch}.")
    existing = api(f"git/matching-refs/tags/{TAG}")
    require(not any(tag["ref"] == "refs/tags/" + TAG for tag in existing), "That tag already exists.")


def stage(notes):
    require(not os.environ.get("CI"), "The signing step runs on your own Mac.")
    require(run("gh", "api", "user", "--jq", ".login") == REPO.split("/")[0], "Use the release owner account.")
    require(not run("git", "status", "--porcelain"), "Commit your changes first.")
    key = Path(os.environ["GARMIN_KEY"]).resolve(strict=True)
    require(ROOT not in key.parents and key.is_file(), "Keep the signing key outside the repository.")
    notes = Path(notes).resolve(strict=True)
    require(notes.is_file() and notes.suffix == ".md" and notes != key, "Choose a Markdown notes file.")
    sha = run("git", "rev-parse", "HEAD")
    verify_builds(sha)
    for mode in ("test", "release", "package"):
        subprocess.run(["scripts/build.sh", mode], cwd=ROOT, check=True, timeout=420)
    require(not run("git", "status", "--porcelain"), "Unexpected build changes.")
    folder = ROOT / "bin"
    files = [folder / name for name in FILES]
    checksum = folder / "SHA256SUMS"
    require(not folder.is_symlink() and not any(path.is_symlink() for path in [*files, checksum]),
            "Build outputs cannot be symlinks.")
    data = sums({path.name: path.read_bytes() for path in files})
    checksum.write_bytes(data)
    run("gh", "release", "create", TAG, "--repo", REPO, "--draft", "--target", sha,
        "--title", f"{APP} {VERSION}", "--notes-file", str(notes), *map(str, files), str(checksum))
    drafts = [r for r in api("releases?per_page=100") if r["draft"] and
              r["tag_name"] == TAG and r["target_commitish"] == sha]
    require(len(drafts) == 1, "Expected exactly one draft for this revision.")
    release_id = drafts[0]["id"]
    print(f"Draft {release_id}, SHA256SUMS {digest(data)}")
    print(run("gh", "workflow", "run", "release.yml", "--repo", REPO, "--ref", "main",
              "-f", f"release_id={release_id}", "-f", f"checksum={digest(data)}"))


def publish():
    env = os.environ
    require(env["GITHUB_REPOSITORY"] == REPO and env["GITHUB_REF"] == "refs/heads/main"
            and env["GITHUB_ACTOR"] == REPO.split("/")[0]
            and env["GITHUB_EVENT_NAME"] == "workflow_dispatch", "Owner dispatch on main required.")
    sha = env["GITHUB_SHA"]
    release_id, checksum = env["RELEASE_ID"], env["CHECKSUM"]
    require(re.fullmatch(r"[0-9]{1,19}", release_id) and re.fullmatch(r"[0-9a-f]{64}", checksum),
            "Malformed release inputs.")
    require(run("git", "rev-parse", "HEAD") == sha, "Incorrect checkout.")
    verify_builds(sha)
    path = "releases/" + release_id
    draft = api(path)
    require(draft["draft"] and not draft["prerelease"] and draft["author"]["login"] == env["GITHUB_ACTOR"]
            and draft["target_commitish"] == sha and draft["tag_name"] == TAG, "Unexpected draft.")
    require(sorted(a["name"] for a in draft["assets"]) == sorted([*FILES, "SHA256SUMS"]),
            "The draft must contain just the programs and their checksums.")
    blobs = {}
    for asset in draft["assets"]:
        require(asset["state"] == "uploaded" and 0 < asset["size"] <= 2_000_000, "Bad upload.")
        data = subprocess.check_output(["gh", "api", f"repos/{REPO}/releases/assets/{asset['id']}",
                                        "-H", "Accept: application/octet-stream"], timeout=60)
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
        return sorted((a["id"], a["name"], a["size"], a["digest"], a["state"]) for a in release["assets"])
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
    tasks.add_parser("stage").add_argument("notes")
    tasks.add_parser("publish")
    args = parser.parse_args()
    if args.task == "stage":
        stage(args.notes)
    else:
        publish()
