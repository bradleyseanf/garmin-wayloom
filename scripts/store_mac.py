"""Trusted Mac worker. Use the separately installed, reviewed copy outside the checkout."""
import argparse
import base64
import fcntl
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile
import time
import zipfile

from connect_iq import (OWNER, OWNER_ID, LISTINGS, PLAN, PROJECTS, digest, info,
                        manifest, parse, render, request, require, version)
from store_gate import (advance, controls, file_lock, pending, ticket, trusted_run,
                        validate_tree, verify_assets)

HOME = Path(__file__).resolve().parent
LEDGER = HOME / "submitted.json"
POLICY = HOME / "policy.json"
WAIT = 900


def raw(*args, cwd=HOME, timeout=120):
    return subprocess.check_output(args, cwd=cwd, timeout=timeout)


def cmd(*args, cwd=HOME, timeout=120):
    return raw(*args, cwd=cwd, timeout=timeout).decode().strip()


def git(root, *args):
    return cmd("git", "-c", "core.hooksPath=/dev/null", *args, cwd=root)


def api(repo, path):
    return json.loads(raw("gh", "api", f"repos/{OWNER}/{repo}/{path}"))


def sha(repo, ref):
    value = api(repo, "git/ref/" + ref)["object"]["sha"]
    require(re.fullmatch("[a-f0-9]{40}", value), "Bad commit.")
    return value


def save(path, obj):
    temp = path.with_suffix(".writing")
    with open(temp, "w", encoding="utf-8") as f:
        json.dump(obj, f, indent=2, sort_keys=True)
        f.write("\n")
        f.flush()
        os.fsync(f.fileno())
    os.replace(temp, path)


def latest_plan(repo, ref):
    body = api(repo, f"contents/{PLAN}?ref={ref}")
    require(body["type"] == "file" and body["encoding"] == "base64" and body["size"] <= 8192, "Invalid plan.")
    return parse(base64.b64decode(body["content"]), repo)


def verify_ci(repo, ref, branch, plan, wait=WAIT):
    deadline = time.monotonic() + wait
    while True:
        require(sha(repo, "heads/" + branch) == ref, "Branch moved during release. Recheck the candidate.")
        runs = api(repo, f"actions/runs?head_sha={ref}&branch={branch}&per_page=40")["workflow_runs"]
        runs = [r for r in runs if r["head_sha"] == ref and r["head_branch"] == branch]
        build = next((r for r in runs if r["path"] == ".github/workflows/venu.yml" and r["event"] == "push"), None)
        scan = next((r for r in runs if r["path"] == "dynamic/github-code-scanning/codeql"), None)
        for r in (build, scan if branch == "dev" else None):
            if r and r["status"] == "completed":
                require(r["conclusion"] == "success", f"CI failed or stopped. Inspect run {r['id']}.")
        if build and build["conclusion"] == "success" and (branch == "main" or scan and scan["conclusion"] == "success"):
            break
        require(time.monotonic() < deadline, "Build is still pending. Continue on the next check.")
        time.sleep(20)
    trusted_run(build, repo, branch, ref)
    if branch == "dev":
        verify_ticket(repo, ref, plan, build)
    return build["id"]


def verify_ticket(repo, ref, plan, run):
    items = api(repo, f"actions/runs/{run['id']}/artifacts?per_page=100")["artifacts"]
    name = f"connect-iq-{run['id']}-{run['run_attempt']}-{digest(request(repo, ref, plan))}"
    found = [i for i in items if i["name"] == name and not i["expired"]]
    require(len(found) == 1 and found[0]["size_in_bytes"] <= 32768, "Missing exact CI request. Check artifact retention.")
    item = found[0]
    data = raw("gh", "api", f"repos/{OWNER}/{repo}/actions/artifacts/{int(item['id'])}/zip")
    ticket(run, item, data, repo, ref, plan)


def checkout(root, repo, ref, policy):
    git(root, "init", "-q")
    git(root, "remote", "add", "origin", f"https://github.com/{OWNER}/{repo}.git")
    git(root, "fetch", "--quiet", "--no-tags", "origin", "dev", "main")
    require(git(root, "rev-parse", "origin/dev") == ref, "New dev head. Recheck before signing.")
    git(root, "merge-base", "--is-ancestor", "origin/main", ref)
    validate_tree(raw("git", "ls-tree", "-rz", ref, cwd=root))
    git(root, "checkout", "--quiet", "--detach", ref)
    require(controls(root, repo) == policy["controls"][repo],
            "Signing inputs, permissions, profiles or CI tooling changed. Review the local trust policy.")
    require(not git(root, "status", "--porcelain"), "Dirty checkout.")


def script(root, log, *args):
    with log.open("ab") as stream:
        subprocess.run(args, cwd=root, timeout=1800, stdout=stream, stderr=subprocess.STDOUT, check=True)


def simulator():
    # Start the SDK simulator if necessary. Never kill a user's session.
    def listening():
        return subprocess.run(["lsof", "-nP", "-iTCP:42877", "-sTCP:LISTEN"],
                              capture_output=True, timeout=10).stdout.lower().find(b"simulator") >= 0
    if not listening():
        subprocess.run(["connectiq"], check=True, timeout=25)
        for _ in range(40):
            if listening():
                break
            time.sleep(0.5)
    require(listening(), "Connect IQ simulator unavailable.")
    busy = subprocess.run(["lsof", "-nP", "-iTCP:1234", "-sTCP:ESTABLISHED"], capture_output=True, timeout=10)
    require(b"simulator" not in busy.stdout.lower(), "Simulator already in use. Try later.")


def inspect_iq(package, root, app, target, key_digest, bundle=None):
    require(package.is_file() and not package.is_symlink() and 0 < package.stat().st_size < 65000000, "Bad IQ file.")
    files = cmd("tar", "-tf", package).splitlines()
    require(len(files) == len(set(files)) and all(s in ("dev_key.pub", "manifest.xml", "manifest.sig2")
            or re.fullmatch(r"006-B[0-9]+-[0-9]{2}/(debug\.xml|" + app + r"\.prg)", s)
            for s in files), "Unexpected package entries.")
    require(all(x.startswith("-") for x in cmd("tar", "-tvf", package).splitlines()), "Non-file entry.")
    with tempfile.TemporaryDirectory() as temp:
        folder = Path(temp)
        raw("tar", "-xf", package, "-C", folder)
        require(digest((folder / "dev_key.pub").read_bytes()) == key_digest, "Signing identity changed.")
        require((folder / "manifest.sig2").stat().st_size > 32, "Missing manifest signature.")
        data = (folder / "manifest.xml").read_bytes()
        import xml.etree.ElementTree as ET
        require(info(data, app) == target, "Wrong product or version.")
        source = ET.parse(root / manifest(app)).getroot()[0]
        generated = ET.fromstring(data)[0]
        require(source.attrib["entry"] == generated.attrib["entry"], "Wrong app entry point.")
        devices = {}
        for product in source[0]:
            name = product.attrib["id"]
            require(re.fullmatch("[a-z0-9]+", name), "Unexpected device.")
            profile = Path(os.environ["CIQ_HOME"]) / "Devices" / name / "compiler.json"
            for part in json.loads(profile.read_bytes())["partNumbers"]:
                devices[part["number"]] = name
        require(len(files) == 2 * len(devices) + 3 and len(generated[0]) == len(devices)
                and {p.attrib["partNumber"] for p in generated[0]} == set(devices), "Device coverage changed.")
        for entry in files:
            body = (folder / entry).read_bytes()
            require(body and all(x not in body for x in (b"/Users/", b"/home/", b"PRIVATE KEY", b"@gmail.")),
                    "Private path or credential marker in package.")
        if bundle:
            file = "WAYRUN.PRG" if app == "WayloomWorkout" else app.upper() + ".PRG"
            with zipfile.ZipFile(bundle) as archive:
                for item in generated[0]:
                    part = item.attrib["partNumber"]
                    relative = part + "/" + app + ".prg"
                    require(item.attrib["filename"] == relative and len(item.attrib["sig"]) > 32, "Unsigned program.")
                    filename = "regions/" + part + "/" + file
                    if filename not in archive.namelist():
                        filename = devices[part] + "/" + file
                    require(archive.read(filename) == (folder / relative).read_bytes(), "IQ and GitHub differ.")
    return digest(package.read_bytes())


def notes_for(plan):
    lines = []
    for app, note in plan["notes"].items():
        title = "Wayloom Workout" if app == "WayloomWorkout" else app
        lines.append(f"[{title} on Connect IQ](https://apps.garmin.com/apps/{LISTINGS[app][0]})\n\n{note}")
    return "\n\n".join(lines) + "\n"


def build(root, repo, plan, box, policy):
    target = plan["version"]
    for app in PROJECTS[repo][1]:
        path = root / manifest(app)
        path.write_bytes(render(path.read_bytes(), app, target))
    log = box / "build.log"
    simulator()
    script(root, log, "bash", "scripts/build.sh", "test")
    script(root, log, sys.executable, "-B", "scripts/release.py", "prepare")
    products = root / "bin"
    lock = file_lock(root, repo)
    for name, expected in lock.items():
        require(digest((products / name).read_bytes()) == expected, "Signed file mismatch.")
    result = {}
    for app in PROJECTS[repo][1]:
        src = products / (app + ".iq")
        result[app] = inspect_iq(src, root, app, target, policy["public_key"], products / (app + "-Watches.zip"))
        shutil.copyfile(src, box / src.name)
    return result


def publish(root, repo, source, plan, box, hashes):
    target = plan["version"]
    tag = "v" + target
    paths = ["release/SHA256SUMS"] + [manifest(app) for app in PROJECTS[repo][1]]
    changed = git(root, "diff", "--name-only").splitlines()
    require(set(changed) <= set(paths), "Unexpected local changes.")
    ref = source
    lock = file_lock(root, repo)
    if changed:
        require("release/SHA256SUMS" in changed, "Version changed without fresh signed builds.")
        require(sha(repo, "heads/dev") == source, "Dev moved before signing commit.")
        git(root, "add", "--", *paths)
        git(root, "diff", "--cached", "--check")
        git(root, "commit", "-qm", f"Sign Connect IQ {target} and record release checksums")
        ref = git(root, "rev-parse", "HEAD")
        git(root, "push", "origin", "HEAD:refs/heads/dev")
        verify_ci(repo, ref, "dev", plan)
    require(not git(root, "status", "--porcelain"), "Unexpected build files.")
    previous = sha(repo, "heads/main")
    existing = [x for x in api(repo, "releases?per_page=100") if x["tag_name"] == tag]
    require(len(existing) <= 1, "Ambiguous release.")
    if previous != ref:
        git(root, "merge-base", "--is-ancestor", previous, ref)
        require(sha(repo, "heads/dev") == ref, "Release superseded.")
        if not existing:
            notes = box / "notes.md"
            notes.write_text(notes_for(plan), encoding="utf-8")
            script(root, box / "build.log", sys.executable, "-B", "scripts/release.py", "stage",
                   str(notes), "--before-main")
            existing = [x for x in api(repo, "releases?per_page=100") if x["tag_name"] == tag]
        require(len(existing) == 1 and existing[0]["body"].strip() == notes_for(plan).strip(),
                "Draft missing or notes changed.")
        verify_assets(existing[0], target, ref, lock, True)
        require(sha(repo, "heads/dev") == ref and sha(repo, "heads/main") == previous, "Branches moved.")
        git(root, "push", "origin", "HEAD:refs/heads/main")
    verify_ci(repo, ref, "main", plan)
    record = {"repo": repo, "sha": ref, "plan": plan, "hashes": hashes, "lock": lock}
    verify_published(record)
    save(box / "ready.json", record)


def verify_published(record):
    repo, ref = record["repo"], record["sha"]
    target = record["plan"]["version"]
    for branch in ("heads/dev", "heads/main", "tags/v" + target):
        require(sha(repo, branch) == ref, "Branch or release moved. Do not upload.")
    verify_assets(api(repo, "releases/latest"), target, ref, record["lock"], False)


def packet(repo, ref, plan, box, policy):
    record = json.loads((box / "ready.json").read_bytes())
    require(record["plan"] == plan and record["sha"] == ref and record["repo"] == repo, "Stale ready package.")
    verify_published(record)
    entries = json.loads(LEDGER.read_bytes())
    tasks = []
    for app in pending(repo, entries, plan["version"]):
        path = box / (app + ".iq")
        require(path.is_file() and not path.is_symlink() and digest(path.read_bytes()) == record["hashes"][app],
                "Signed file changed after verification.")
        tasks.append({"listing": "Wayloom Workout" if app == "WayloomWorkout" else app,
                      "app": app, "path": str(path), "from": entries[app], "to": plan["version"],
                      "id": LISTINGS[app][1], "url": "https://apps.garmin.com/apps/" + LISTINGS[app][0],
                      "notes": plan["notes"][app], "sha": ref})
    return tasks


def execute(repo, action, policy):
    ref = sha(repo, "heads/dev")
    plan = latest_plan(repo, ref)
    target = plan["version"]
    require(version(target) >= version(policy["floor"][repo]), "Below the original release.")
    if action != "probe" and not pending(repo, json.loads(LEDGER.read_bytes()), target):
        return []
    box = HOME / ("probes" if action == "probe" else "prepared") / repo / target
    box.mkdir(parents=True, exist_ok=True)
    if action != "probe" and (box / "ready.json").is_file():
        return packet(repo, ref, plan, box, policy)
    require(action != "ready", "No verified release available.")
    verify_ci(repo, ref, "dev", plan)
    with tempfile.TemporaryDirectory(prefix="Fieldpin-", dir="/private/tmp") as temp:
        root = Path(temp)
        checkout(root, repo, ref, policy)
        require(parse((root / PLAN).read_bytes(), repo) == plan, "Wrong release plan.")
        latest = api(repo, "releases/latest")
        require(latest["tag_name"].startswith("v") and version(latest["tag_name"][1:]) <= version(target),
                "A newer release exists. Do not submit.")
        if action != "probe" and latest["tag_name"] == "v" + target:
            require(latest["target_commitish"] == ref == sha(repo, "heads/main"), "Version already used.")
        hashes = build(root, repo, plan, box, policy)
        if action == "probe":
            require(not git(root, "diff", "--name-only"), "Rebuild differs from the committed release.")
            return {"matched": sorted(hashes), "version": target, "submitted": False}
        publish(root, repo, ref, plan, box, hashes)
    return packet(repo, sha(repo, "heads/dev"), plan, box, policy)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("action", choices=["scan", "advance", "probe", "ready", "record"])
    parser.add_argument("repo", nargs="?", choices=sorted(PROJECTS))
    parser.add_argument("--app", choices=sorted(LISTINGS))
    parser.add_argument("--version")
    parser.add_argument("--sha")
    args = parser.parse_args()
    require(not os.getenv("CI") and not (HOME.parent / ".git").exists(), "Use a trusted, separate Mac installation.")
    os.umask(0o077)
    policy = json.loads(POLICY.read_bytes())
    require(cmd("gh", "api", "user", "--jq", ".id") == str(OWNER_ID), "Check the GitHub account.")
    lock = open(HOME / ".lock", "a")
    fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
    if args.action == "scan":
        entries = json.loads(LEDGER.read_bytes())
        result = {}
        for repo in PROJECTS:
            plan = latest_plan(repo, "dev")
            apps = pending(repo, entries, plan["version"])
            if apps:
                result[repo] = {"version": plan["version"], "apps": apps}
        print(json.dumps(result))
        return
    require(args.repo, "Choose a repository.")
    if args.action == "record":
        # Only after an independent read of Garmin's latest version.
        tasks = execute(args.repo, "ready", policy)
        chosen = [i for i in tasks if (i["app"], i["to"], i["sha"]) == (args.app, args.version, args.sha)]
        require(len(chosen) == 1, "Submission confirmation does not match the verified release.")
        save(LEDGER, advance(json.loads(LEDGER.read_bytes()), args.app, chosen[0]["from"], args.version))
        # Report only a verified portal upload. Publication timing belongs to Garmin.
        try:
            raw("gh", "api", "--method", "POST", f"repos/{OWNER}/{args.repo}/statuses/{args.sha}",
                "-f", "state=success", "-f", f"context=Connect IQ / {args.app}",
                "-f", "description=Garmin confirmed upload of " + args.version,
                "-f", "target_url=" + chosen[0]["url"])
        except (subprocess.CalledProcessError, subprocess.TimeoutExpired):
            print("GitHub status unavailable. Delivery already recorded. Do not repeat upload.", file=sys.stderr)
        print("Recorded", args.app, args.version)
    else:
        print(json.dumps(execute(args.repo, args.action, policy)))


if __name__ == "__main__":
    main()
