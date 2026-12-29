"""Build a public, data-only Connect IQ request. No Garmin account or signing material."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import xml.etree.ElementTree as ET

ROOT = Path(__file__).resolve().parents[1]
PLAN = "release/connect-iq.json"
OWNER = "bradleyseanf"
OWNER_ID = 11214309
# Repository number, app key, Connect IQ listing ID and SDK manifest ID are distinct.
PROJECTS = {
    "garmin-thermlet": (1514096875, ("Thermlet",)),
    "garmin-roomtap": (1514107570, ("Roomtap",)),
    "garmin-stillcue": (1514115833, ("Stillcue",)),
    "garmin-wayloom": (1514141324, ("Wayloom", "WayloomWorkout")),
}
LISTINGS = {
    "Thermlet": ("6cdc0493-a0ca-4983-b8e7-6560962c509d", "adc19f90f7b64b38ba629b2d98f397ef"),
    "Roomtap": ("01de8160-8d2b-46c3-bc3c-032e045e9646", "af492ae4889a4ff0bc31e5b83201d99b"),
    "Stillcue": ("799e2635-d4a8-4829-9fa4-aff3f39fd952", "4b49239dcb144af39b8d53c1df0851e1"),
    "Wayloom": ("608603db-51bb-4feb-8157-151a5f462a45", "f6acd6aa710940ed95d3a8f639cad777"),
    "WayloomWorkout": ("743b9615-a5d4-4a7c-8662-09d160ec1c02", "615fdd935d2c429da377ec0290d24fef"),
}


def require(ok, reason):
    if not ok:
        raise ValueError(reason)


def version(text):
    require(isinstance(text, str) and len(text) <= 20 and
            re.fullmatch(r"(?:0|[1-9][0-9]{0,4})(?:\.(?:0|[1-9][0-9]{0,4})){2}", text),
            "Use a three-part version such as 1.2.3.")
    return tuple(map(int, text.split(".")))


def unique(items):
    obj = dict(items)
    require(len(obj) == len(items), "Duplicate field in release request.")
    return obj


def parse(data, repo):
    require(len(data) <= 8192, "Release request is too large.")
    plan = json.loads(data, object_pairs_hook=unique)
    require(isinstance(plan, dict) and set(plan) == {"version", "notes"}, "Expected version and notes.")
    version(plan["version"])
    notes = plan["notes"]
    require(isinstance(notes, dict) and set(notes) == set(PROJECTS[repo][1]), "Wrong listing names.")
    for note in notes.values():
        require(isinstance(note, str) and 8 <= len(note) <= 500 and note == note.strip()
                and note.isprintable() and not any(x in note for x in ("<", ">", "`", "://", "@", "](")),
                "Provide short, single-line public release notes without links or mentions.")
    return plan


def manifest(app):
    return "field.xml" if app == "WayloomWorkout" else "manifest.xml"


def info(data, app):
    root = ET.fromstring(data)
    require(len(root) == 1, "Unexpected manifest.")
    fields = root[0].attrib
    kind = "datafield" if app == "WayloomWorkout" else "watch-app"
    require(fields["id"] == LISTINGS[app][1] and fields["type"] == kind, "Wrong manifest or app type.")
    version(fields["version"])
    return fields["version"]


def render(data, app, target):
    current = info(data, app)
    require(version(target) >= version(current), "Refusing a downgrade.")
    old = f'version="{current}"'.encode()
    require(data.count(old) == 1, "Unexpected version field.")
    updated = data.replace(old, f'version="{target}"'.encode())
    require(info(updated, app) == target, "Bad manifest update.")
    return updated


def digest(data):
    return hashlib.sha256(data).hexdigest()


def request(repo, sha, plan):
    require(re.fullmatch("[0-9a-f]{40}", sha), "Expected an exact Git commit.")
    obj = {"schema": 1, "repo": f"{OWNER}/{repo}", "sha": sha, "release": plan,
           "apps": {app: list(LISTINGS[app]) for app in PROJECTS[repo][1]}}
    return json.dumps(obj, sort_keys=True, separators=(",", ":")).encode() + b"\n"


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("task", choices=["prepare", "queue", "check"])
    task = parser.parse_args().task
    repo = os.environ.get("GITHUB_REPOSITORY", ROOT.name).split("/")[-1]
    plan = parse((ROOT / PLAN).read_bytes(), repo)
    target = plan["version"]
    for app in PROJECTS[repo][1]:
        path = ROOT / manifest(app)
        data = path.read_bytes()
        updated = render(data, app, target)
        if task == "prepare" and os.environ.get("GITHUB_REF") != "refs/heads/main":
            if data != updated:
                path.write_bytes(updated)
        else:
            require(data == updated, "Signed main must carry the requested version in every manifest.")
    if task != "queue":
        return
    env = os.environ
    require(env["GITHUB_REF"] == "refs/heads/dev" and env["GITHUB_REPOSITORY"] == f"{OWNER}/{repo}"
            and env["GITHUB_ACTOR"] == env["GITHUB_TRIGGERING_ACTOR"] == OWNER
            and env["GITHUB_EVENT_NAME"] in ("push", "workflow_dispatch"), "Only the owner may queue dev.")
    sha = subprocess.check_output(["git", "rev-parse", "HEAD"], cwd=ROOT, text=True).strip()
    require(sha == env["GITHUB_SHA"], "Checkout differs from event.")
    tagged = subprocess.check_output(["git", "tag", "--list", "v" + target], cwd=ROOT, text=True).strip()
    status = "already released" if tagged else "candidate"
    if env["GITHUB_EVENT_NAME"] == "workflow_dispatch":
        status = "preview only"
    body = request(repo, sha, plan)
    path = ROOT / "dist" / "connect-iq.json"
    path.parent.mkdir(exist_ok=True)
    path.write_bytes(body)
    summary = f"Connect IQ {target} ({status})\n\n"
    summary += "The build passed for " + ", ".join(PROJECTS[repo][1]) + ". "
    summary += "This is a CI result. The Garmin dashboard confirms delivery.\n"
    print(summary)
    with open(env["GITHUB_STEP_SUMMARY"], "a", encoding="utf-8") as out:
        out.write(summary)
    with open(env["GITHUB_OUTPUT"], "a", encoding="utf-8") as out:
        out.write("digest=" + digest(body) + "\n")


if __name__ == "__main__":
    main()
