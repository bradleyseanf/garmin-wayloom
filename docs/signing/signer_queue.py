"""Private signer queue; copy to a dedicated private repository, never run PR code."""
import base64
import json
import os
import re
import subprocess
import sys
import urllib.parse
import xml.etree.ElementTree as ET

OWNER = "bradleyseanf"
PRIVATE_REPO = OWNER + "/garmin-store-signing"
APPS = ("wayloom", "thermlet", "stillcue", "roomtap")
SHA = re.compile(r"[0-9a-f]{40}")
VERSION = re.compile(r"[0-9]+\.[0-9]+\.[0-9]+")


def require(condition, message):
    if not condition:
        raise ValueError(message)


def api(repo, path):
    require(repo == PRIVATE_REPO or repo in {OWNER + "/garmin-" + x for x in APPS},
            "Repository is not in the signing allowlist.")
    return json.loads(subprocess.check_output(
        ["gh", "api", f"repos/{repo}/{path}"], text=True, timeout=90))


def valid_run(run, repo, sha, branch, workflow, owner=False):
    return (run.get("head_sha") == sha and run.get("head_branch") == branch
            and run.get("event") == "push" and run.get("status") == "completed"
            and run.get("head_repository", {}).get("full_name") == repo
            and run.get("path") == ".github/workflows/" + workflow + ".yml"
            and (not owner or (run.get("actor", {}).get("login") == OWNER
                               and run.get("triggering_actor", {}).get("login") == OWNER)))


def jobs(repo, run):
    return api(repo, f"actions/runs/{run['id']}/jobs?filter=latest&per_page=100")["jobs"]


def one_green(items, name, sha):
    found = [job for job in items if job.get("name") == name]
    return (len(found) == 1 and found[0].get("head_sha") == sha
            and found[0].get("conclusion") == "success")


def builds(repo, sha):
    for branch in ("dev", "main"):
        runs = api(repo, f"actions/workflows/venu.yml/runs?branch={branch}&head_sha={sha}&event=push&per_page=1")["workflow_runs"]
        if not runs:
            return False
        run = runs[0]
        if not valid_run(run, repo, sha, branch, "venu", owner=branch == "main"):
            return False
        items = jobs(repo, run)
        if not one_green(items, "build", sha):
            return False
        if run.get("conclusion") == "success":
            continue
        # The existing independent GitHub draft publication gate is unchanged.
        # A missing locally staged release may fail only that publication job.
        failed = [j.get("name", "") for j in items if j.get("conclusion") != "success"]
        if (branch != "main" or run.get("conclusion") != "failure"
                or not failed or not all(name.split(" / ", 1)[0] == "publish" for name in failed)):
            return False
    return True


def version_at(repo, sha):
    require(SHA.fullmatch(sha), "Malformed source SHA.")
    content = api(repo, f"contents/manifest.xml?ref={sha}")
    manifest = ET.fromstring(base64.b64decode(content["content"]))[0]
    version = manifest.get("version", "")
    require(VERSION.fullmatch(version), "Malformed store version.")
    return version


def candidate(app):
    repo = OWNER + "/garmin-" + app
    head = api(repo, "git/ref/heads/main")["object"]["sha"]
    version = version_at(repo, head)
    # Discover a new-version intent, even if a later documentation-only push
    # has advanced main. Never sign a superseded version.
    result = api(repo, "actions/workflows/store-intent.yml/runs?branch=main&event=push&status=success&per_page=25")
    for run in result["workflow_runs"]:
        sha = run.get("head_sha", "")
        if not SHA.fullmatch(sha) or not valid_run(run, repo, sha, "main", "store-intent", owner=True):
            continue
        if not one_green(jobs(repo, run), "Release intent", sha):
            continue
        if version_at(repo, sha) != version:
            return None
        compare = api(repo, f"compare/{sha}...{head}")
        if compare.get("status") not in ("ahead", "identical"):
            continue
        if not builds(repo, sha):
            return None
        return {
            "app": app, "repo": repo, "sha": sha, "version": version,
            "artifact": f"store-{app}-v{version}-{sha[:12]}",
            "fingerprint_var": "GARMIN_" + app.upper() + "_PUBLIC_SHA256",
        }
    return None


def exists(name):
    query = urllib.parse.urlencode({"name": name, "per_page": 100})
    result = api(PRIVATE_REPO, "actions/artifacts?" + query)
    return any(a.get("name") == name and not a.get("expired") for a in result["artifacts"])


def authorize():
    require(os.environ.get("GITHUB_REPOSITORY") == PRIVATE_REPO
            and os.environ.get("GITHUB_REF") == "refs/heads/main"
            and os.environ.get("GITHUB_EVENT_NAME") in ("schedule", "workflow_dispatch")
            and os.environ.get("GITHUB_ACTOR") == OWNER
            and os.environ.get("GITHUB_TRIGGERING_ACTOR") == OWNER,
            "Only the private owner's main signer may run.")


def requested_apps():
    if os.environ.get("GITHUB_EVENT_NAME") == "schedule":
        return APPS
    app = os.environ.get("REQUESTED_APP", "")
    sha = os.environ.get("REQUESTED_SHA", "")
    require(app in APPS and SHA.fullmatch(sha), "Select an app and its reviewed full SHA.")
    return (app,)


def main():
    authorize()
    if sys.argv[1:] == ["plan"]:
        ready = []
        for app in requested_apps():
            # Fail loudly until all four apps have adopted this workflow.
            try:
                item = candidate(app)
            except subprocess.CalledProcessError as exc:
                raise SystemExit(f"Cannot verify {app} release intent: {exc.returncode}.") from None
            if os.environ.get("GITHUB_EVENT_NAME") == "workflow_dispatch":
                require(item and item["sha"] == os.environ["REQUESTED_SHA"],
                        "The selected revision is not the current qualified release.")
            if item and not exists(item["artifact"]):
                ready.append(item)
        with open(os.environ["GITHUB_OUTPUT"], "a", encoding="utf-8") as output:
            output.write("matrix=" + json.dumps({"include": ready}, separators=(",", ":")) + "\n")
            output.write("ready=" + str(bool(ready)).lower() + "\n")
        print(f"Qualified packages awaiting signing: {len(ready)}")
    elif sys.argv[1:] == ["verify"]:
        app = os.environ.get("SOURCE_APP")
        require(app in APPS, "Unapproved source app.")
        item = candidate(app)
        require(item and item["repo"] == os.environ.get("SOURCE_REPOSITORY")
                and item["sha"] == os.environ.get("SOURCE_SHA")
                and item["version"] == os.environ.get("SOURCE_VERSION")
                and item["artifact"] == os.environ.get("SOURCE_ARTIFACT")
                and not exists(item["artifact"]),
                "Source changed, did not pass, or already has an artifact. Re-run the planner.")
        print("Exact owner release intent and both compile jobs verified.")
    else:
        raise ValueError("Use plan or verify.")


if __name__ == "__main__":
    try:
        main()
    except ValueError as exc:
        sys.exit(str(exc))
