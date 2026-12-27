"""Run without credentials or a network connection."""
import os
import unittest
from unittest.mock import patch

import release_gate as gate


class ReleaseChecks(unittest.TestCase):
    def setUp(self):
        self.repo = "owner/example"
        self.sha = "a" * 40
        self.env = {"GITHUB_REPOSITORY": self.repo, "GITHUB_REF": "refs/heads/main",
                    "GITHUB_ACTOR": "owner", "GITHUB_TRIGGERING_ACTOR": "owner", "GITHUB_SHA": self.sha,
                    "GITHUB_EVENT_NAME": "push", "GITHUB_RUN_ID": "501", "GITHUB_RUN_ATTEMPT": "2"}
        self.heads = {"dev": self.sha, "main": self.sha}
        self.runs = {
            "dev": dict(id=500, head_branch="dev", event="push", head_sha=self.sha,
                        run_attempt=1, status="completed", conclusion="success"),
            "main": dict(id=501, head_branch="main", event="push", head_sha=self.sha,
                         run_attempt=2, status="in_progress", conclusion=None),
        }
        self.jobs = {branch: [dict(name="build", head_sha=self.sha, conclusion="success")]
                     for branch in self.heads}

    def reply(self, repo, path):
        self.assertEqual(repo, self.repo)
        for branch, run in self.runs.items():
            if path == f"git/ref/heads/{branch}":
                return {"object": {"sha": self.heads[branch]}}
            if path == f"actions/workflows/test.yml/runs?branch={branch}&head_sha={self.sha}&event=push&per_page=1":
                return {"workflow_runs": [run]}
            if path == f"actions/runs/{run['id']}/jobs?filter=latest&per_page=100":
                return {"jobs": self.jobs[branch]}
        raise AssertionError("Unexpected call " + path)

    def check(self, local=False, dev_only=False):
        with patch.dict(os.environ, {} if local else self.env, clear=True), \
                patch.object(gate, "api", self.reply), patch.object(gate, "run", return_value=self.sha):
            sha = self.sha if local else gate.authorize(self.repo)
            gate.verify_builds(self.repo, "test", sha, dev_only)

    def test_current_push_with_completed_build(self):
        self.check()

    def test_other_actors_events_and_refs(self):
        for name, value in (("GITHUB_REPOSITORY", "fork/example"), ("GITHUB_ACTOR", "someone"),
                            ("GITHUB_TRIGGERING_ACTOR", "someone"), ("GITHUB_REF", "refs/heads/dev"),
                            ("GITHUB_EVENT_NAME", "pull_request"), ("GITHUB_RUN_ATTEMPT", "1"),
                            ("GITHUB_RUN_ID", "500"), ("GITHUB_SHA", "b" * 40)):
            with self.subTest(name=name), patch.dict(self.env, {name: value}), self.assertRaises(SystemExit):
                self.check()

    def test_changed_head_or_unrelated_run(self):
        for branch in self.heads:
            with self.subTest(branch=branch), patch.dict(self.heads, {branch: "b" * 40}), self.assertRaises(SystemExit):
                self.check()
            for field, value in (("head_sha", "b" * 40), ("head_branch", "feature"), ("event", "pull_request")):
                with self.subTest(branch=branch, field=field), patch.dict(self.runs[branch], {field: value}), \
                        self.assertRaises(SystemExit):
                    self.check()

    def test_missing_or_unsuccessful_build(self):
        for branch in self.jobs:
            for jobs in ([], self.jobs[branch] * 2, [dict(name="build", head_sha="b" * 40, conclusion="success")],
                         *([dict(name="build", head_sha=self.sha, conclusion=c)] for c in ("skipped", "failure", None))):
                with self.subTest(branch=branch, jobs=jobs), patch.dict(self.jobs, {branch: jobs}), \
                        self.assertRaises(SystemExit):
                    self.check()

    def test_staging_before_promotion_still_requires_successful_dev(self):
        self.heads["main"] = "b" * 40
        self.check(local=True, dev_only=True)
        self.runs["dev"]["conclusion"] = "failure"
        with self.assertRaises(SystemExit):
            self.check(local=True, dev_only=True)

    def test_dispatch_and_staging_require_completed_main(self):
        self.env["GITHUB_EVENT_NAME"] = "workflow_dispatch"
        for local in (True, False):
            for status, conclusion in (("in_progress", None), ("completed", "cancelled"), ("completed", "timed_out")):
                with self.subTest(local=local, status=status, conclusion=conclusion), \
                        patch.dict(self.runs["main"], status=status, conclusion=conclusion), self.assertRaises(SystemExit):
                    self.check(local=local)
            with patch.dict(self.runs["main"], status="completed", conclusion="success"):
                self.check(local=local)

    def test_failed_publication_can_be_staged_and_retried(self):
        self.env.update(GITHUB_EVENT_NAME="workflow_dispatch", GITHUB_RUN_ID="502", GITHUB_RUN_ATTEMPT="1")
        self.runs["main"].update(status="completed", conclusion="failure")
        for name in ("publish / verify", "publish / publish"):
            with self.subTest(name=name):
                self.jobs["main"] = [self.jobs["main"][0], dict(name=name, conclusion="failure")]
                self.check(local=True)
                self.check()

    def test_retry_rejects_other_failures(self):
        self.env["GITHUB_EVENT_NAME"] = "workflow_dispatch"
        self.runs["main"].update(status="completed", conclusion="failure")
        with self.assertRaises(SystemExit):
            self.check()
        self.jobs["main"].append(dict(name="publish / verify", conclusion="failure"))
        for branch in self.jobs:
            with patch.dict(self.jobs[branch][0], conclusion="failure"), self.assertRaises(SystemExit):
                self.check()
        self.jobs["main"].append(dict(name="test", conclusion="failure"))
        with self.assertRaises(SystemExit):
            self.check()


if __name__ == "__main__":
    unittest.main()
