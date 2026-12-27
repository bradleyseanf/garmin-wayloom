"""Restrict publication to reviewed branch builds and the repository owner."""
import json
import os
from pathlib import Path
import re
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[1]


def require(condition, message):
    if not condition:
        sys.exit(message)


def run(*args):
    return subprocess.check_output(args, cwd=ROOT, text=True, timeout=90).strip()


def api(repo, path, *args):
    return json.loads(run("gh", "api", f"repos/{repo}/{path}", *args))


def authorize(repo):
    env = os.environ
    owner = repo.split("/")[0]
    require(env.get("GITHUB_REPOSITORY") == repo and env.get("GITHUB_REF") == "refs/heads/main"
            and env.get("GITHUB_ACTOR") == owner and env.get("GITHUB_TRIGGERING_ACTOR") == owner
            and env.get("GITHUB_EVENT_NAME") in ("workflow_dispatch", "push"),
            "Only the owner can release a main build.")
    sha = env["GITHUB_SHA"]
    require(re.fullmatch("[0-9a-f]{40}", sha) and run("git", "rev-parse", "HEAD") == sha,
            "Unexpected checkout.")
    return sha


def tagged(repo, tag):
    refs = api(repo, "git/matching-refs/tags/" + tag)
    return any(ref["ref"] == "refs/tags/" + tag for ref in refs)


def verify_builds(repo, workflow, sha, dev_only=False):
    for branch in (("dev",) if dev_only else ("dev", "main")):
        require(api(repo, f"git/ref/heads/{branch}")["object"]["sha"] == sha,
                f"The {branch} branch has changed.")
        path = f"actions/workflows/{workflow}.yml/runs?branch={branch}&head_sha={sha}&event=push&per_page=1"
        runs = api(repo, path)["workflow_runs"]
        require(runs and runs[0]["head_sha"] == sha and runs[0]["head_branch"] == branch
                and runs[0]["event"] == "push", f"Missing {branch} push build.")
        current = runs[0]
        automatic = branch == "main" and os.environ.get("GITHUB_EVENT_NAME") == "push"
        if automatic:
            # The caller cannot finish until this downstream job returns.
            require(str(current["id"]) == os.environ.get("GITHUB_RUN_ID")
                    and str(current["run_attempt"]) == os.environ.get("GITHUB_RUN_ATTEMPT"),
                    "Newer main run exists.")
        else:
            require(current["status"] == "completed", f"Wait for the {branch} push run to finish.")
            require(current["conclusion"] == "success" or
                    (branch == "main" and current["conclusion"] == "failure"),
                    f"Wait for a successful push build on {branch}.")

        # A failed publication marks the whole main run as failed. Local staging
        # and an owner dispatch can retry it only after the actual build passed.
        jobs = api(repo, f"actions/runs/{current['id']}/jobs?filter=latest&per_page=100")["jobs"]
        builds = [job for job in jobs if job["name"] == "build"]
        require(len(builds) == 1 and builds[0]["head_sha"] == sha
                and builds[0]["conclusion"] == "success", f"Missing passing {branch} build job.")
        if not automatic and current["conclusion"] == "failure":
            failed = [job["name"] for job in jobs if job["conclusion"] != "success"]
            require(failed and all(name.split(" / ", 1)[0] == "publish" for name in failed),
                    "Only the publication job may be retried.")
