"""Read-only checks for the Mac signer. Use a trusted local copy, never a PR checkout."""
from pathlib import Path
import io
import json
import re
import zipfile
import xml.etree.ElementTree as ET

from connect_iq import (OWNER, OWNER_ID, PROJECTS, digest, info, manifest,
                        request, require, version)


def trusted_run(run, repo, branch, sha, event="push"):
    ident = PROJECTS[repo][0]
    require(run["event"] == event and run["status"] == "completed" and run["conclusion"] == "success"
            and run["head_branch"] == branch and run["head_sha"] == sha and
            run["path"] == ".github/workflows/venu.yml" and
            run["repository"]["id"] == run["head_repository"]["id"] == ident and
            all(run[key]["login"] == OWNER and run[key]["id"] == OWNER_ID
                for key in ("actor", "triggering_actor")), "No trusted owner build for this exact commit.")


def ticket(run, meta, data, repo, sha, plan):
    body = request(repo, sha, plan)
    expected = f"connect-iq-{run['id']}-{run['run_attempt']}-{digest(body)}"
    require(meta["name"] == expected and not meta["expired"]
            and meta["size_in_bytes"] == len(data) and len(data) <= 32768
            and meta["digest"] == "sha256:" + digest(data), "Release request archive mismatch.")
    with zipfile.ZipFile(io.BytesIO(data)) as z:
        require(z.namelist() == ["connect-iq.json"] and z.infolist()[0].file_size == len(body)
                and z.read("connect-iq.json") == body, "CI and local release plan differ.")


def controls(root, repo):
    # Pin all programs run by the Mac, CI policy, paths that drive the compiler,
    # permissions, device lists and listing identities. App code can change normally.
    out = {}
    for d in ("scripts", ".github/workflows"):
        for path in sorted((root / d).rglob("*")):
            if path.is_file() and "__pycache__" not in path.parts:
                out[path.relative_to(root).as_posix()] = digest(path.read_bytes())
    for p in [root / "devices.csv", *root.glob("*.jungle")]:
        out[p.name] = digest(p.read_bytes())
    for app in PROJECTS[repo][1]:
        file = manifest(app)
        data = (root / file).read_bytes()
        current = info(data, app)
        out[file] = digest(data.replace(f'version="{current}"'.encode(), b'version="0.0.0"'))
    require((root / "field.xml").exists() == (repo == "garmin-wayloom"), "Unexpected workout manifest.")
    require(ET.parse(root / "resources/strings.xml").findtext("string[@id='AppName']") == PROJECTS[repo][1][0],
            "Wrong product name.")
    return digest(json.dumps(out, sort_keys=True).encode())


def validate_tree(listing):
    names = set()
    for row in listing.rstrip(b"\0").split(b"\0"):
        meta, path = row.split(b"\t", 1)
        key = path.decode().lower()
        require(meta.split()[0] in (b"100644", b"100755") and key not in names and
                not any(part in ("", ".", "..", ".git", ".gitmodules", ".gitattributes", "__pycache__")
                        for part in key.split("/")) and
                not key.startswith(("bin/", "dist/", "build/")) and not key.endswith((".pyc", ".pyo", ".so"))
                and key.isprintable(), "Unexpected checkout entry.")
        names.add(key)


def pending(repo, entries, target):
    result = []
    for app in PROJECTS[repo][1]:
        previous = version(entries[app])
        require(version(target) >= previous, "Release is older than the local delivery record.")
        if previous < version(target):
            result.append(app)
    return result


def advance(entries, app, previous, current):
    require(entries[app] == previous and version(current) > version(previous),
            "Cannot record an older or duplicate submission.")
    return {**entries, app: current}


def file_lock(root, repo):
    products = PROJECTS[repo][1]
    paths = [f"{app}-{suffix}" for app in products for suffix in ("41mm.prg", "45mm.prg", "Watches.zip")]
    raw = (root / "release/SHA256SUMS").read_bytes()
    sums = {}
    for line in raw.decode("ascii").splitlines():
        value, filename = line.split("  ")
        require(filename in paths and filename not in sums and re.fullmatch("[a-f0-9]{64}", value),
                "Unexpected signed file.")
        sums[filename] = value
    require(set(sums) == set(paths), "Missing signed files.")
    sums["SHA256SUMS"] = digest(raw)
    return sums


def verify_assets(release, target, sha, lock, draft):
    require(release["tag_name"] == "v" + target and release["target_commitish"] == sha
            and release["author"]["id"] == OWNER_ID and release["draft"] is draft and not release["prerelease"],
            "Unexpected GitHub release.")
    assets = release["assets"]
    require(len(assets) == len(lock) and {i["name"] for i in assets} == set(lock) and
            all(i["state"] == "uploaded" and i["uploader"]["id"] == OWNER_ID
                and i["digest"] == "sha256:" + lock[i["name"]] for i in assets),
            "GitHub release files differ from the signing record.")
