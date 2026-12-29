"""Regression tests for the trusted handoff. No signing or publication calls."""
import io
import json
from pathlib import Path
import subprocess
import tempfile
import unittest
from unittest.mock import patch
import zipfile

import connect_iq as ci
import store_gate as gate
import store_mac as mac


class DeliveryTest(unittest.TestCase):
    def setUp(self):
        self.repo = "garmin-wayloom"
        self.apps = ci.PROJECTS[self.repo][1]
        self.state = {a: "1.4.1" for a in self.apps}
        self.plan = {"version": "1.4.2", "notes": {a: "A map update for runners." for a in self.apps}}
        self.ref = "a" * 40
        user = dict(id=ci.OWNER_ID, login=ci.OWNER)
        project = dict(id=ci.PROJECTS[self.repo][0])
        self.run = dict(id=123, run_attempt=2, repository=project, head_repository=project,
                        actor=user, triggering_actor=user, head_sha=self.ref, status="completed",
                        conclusion="success", event="push", head_branch="dev", path=".github/workflows/venu.yml")

    def test_all_plans(self):
        for repo, (_, apps) in ci.PROJECTS.items():
            plan = {"version":"1.10.0", "notes":{a:"Improved watch controls." for a in apps}}
            self.assertEqual(ci.parse(json.dumps(plan), repo), plan)
            self.assertEqual(set(json.loads(ci.request(repo, self.ref, plan))["apps"]), set(apps))

    def test_numeric_order_and_bad_versions(self):
        self.assertGreater(ci.version("1.10.0"), ci.version("1.9.9"))
        for x in (None, False, "01.2.3", "1.2", "1.2.3x", "1.0.1\n", "../file", "v1.0.5"):
            with self.assertRaises(ValueError):
                ci.version(x)

    def test_notes(self):
        for notes in ({"Wayloom": "Missing field"}, {"Other": "New version."},
                      {a:"" for a in self.apps}, {a:"https://example.org" for a in self.apps},
                      {a:"One line\nAnother line" for a in self.apps}):
            with self.assertRaises(ValueError):
                ci.parse(json.dumps({**self.plan, "notes":notes}), self.repo)
        with self.assertRaises(ValueError):
            ci.parse('{"version":"1.0.1","version":"1.2.3","notes":{}}', self.repo)

    def test_partial_recovery(self):
        self.assertEqual(gate.pending(self.repo, self.state, "1.4.1"), [])
        self.assertEqual(gate.pending(self.repo, self.state, "1.4.2"), list(self.apps))
        after = gate.advance(self.state, "Wayloom", "1.4.1", "1.4.2")
        self.assertEqual(gate.pending(self.repo, after, "1.4.2"), ["WayloomWorkout"])
        with self.assertRaises(ValueError):
            gate.pending(self.repo, after, "1.4.1")
        with self.assertRaises(ValueError):
            gate.advance(after, "Wayloom", "1.4.1", "1.4.2")

    def test_reject_pr_foreign_retry_and_wrong_commit(self):
        gate.trusted_run(self.run, self.repo, "dev", self.ref)
        for key, wrong in (("event","pull_request"), ("event","workflow_dispatch"),
                           ("triggering_actor",dict(id=123,login="x")), ("head_sha","b"*40),
                           ("actor",dict(id=ci.OWNER_ID,login="changed")), ("conclusion","failure"),
                           ("head_repository",dict(id=99)), ("head_branch","main"), ("path","fake.yml")):
            with self.assertRaises(ValueError):
                gate.trusted_run({**self.run,key:wrong}, self.repo, "dev", self.ref)

    def test_plan_archive(self):
        body = ci.request(self.repo, self.ref, self.plan)
        for name, payload, good in [("connect-iq.json",body,True), ("../store.py",body,False),
                                    ("connect-iq.json", body.upper(),False)]:
            buf = io.BytesIO()
            with zipfile.ZipFile(buf, "w") as z:
                z.writestr(name, payload)
            data = buf.getvalue()
            item = {"size_in_bytes": len(data), "name":"connect-iq-123-2-"+ci.digest(body),
                    "digest":"sha256:"+ci.digest(data), "expired":False}
            def verify(meta):
                gate.ticket(self.run, meta, data, self.repo, self.ref, self.plan)
            if good:
                verify(item)
            else:
                with self.assertRaises(ValueError):
                    verify(item)
            for change in (dict(expired=True), dict(name="another"), dict(digest="missing")):
                with self.assertRaises(ValueError):
                    verify({**item, **change})

    def test_manifests(self):
        for app in ci.LISTINGS:
            kind = "datafield" if app == "WayloomWorkout" else "watch-app"
            data = f'<root><app type="{kind}" id="{ci.LISTINGS[app][1]}" version="1.2.3"/></root>'.encode()
            self.assertEqual(ci.info(ci.render(data,app,"1.2.4"),app),"1.2.4")
            with self.assertRaises(ValueError):
                ci.render(data, app, "1.2.2")
            with self.assertRaises(ValueError):
                ci.render(data, "Wayloom" if app != "Wayloom" else "Roomtap", "1.2.4")

    def test_checkout_safety(self):
        gate.validate_tree(b"100644 blob abc\tsource/Main.mc\x00")
        for raw in (b"120000 blob a\tlink", b"160000 commit abc\tmodule", b"100644 blob a\t.gitattributes",
                    b"100644 blob a\t../other", b"100644 blob a\tbin/out", b"100644 blob a\tA\0" b"100644 blob b\ta"):
            with self.assertRaises(ValueError):
                gate.validate_tree(raw)

    def test_release_inventory(self):
        lock = {"SHA256SUMS":"a"*64}
        asset = dict(name="SHA256SUMS", digest="sha256:"+"a"*64, uploader={"id":ci.OWNER_ID},state="uploaded")
        release = dict(author={"id":ci.OWNER_ID}, target_commitish=self.ref, tag_name="v1.4.2", draft=False,
                       prerelease=False, assets=[asset])
        gate.verify_assets(release, "1.4.2", self.ref, lock, False)
        for change in (dict(assets=[]),dict(assets=[asset,asset]),dict(assets=[{**asset,"digest":"bad"}]),
                       dict(target_commitish="x"),dict(draft=True),dict(prerelease=True)):
            with self.assertRaises(ValueError):
                gate.verify_assets({**release,**change}, "1.4.2", self.ref, lock, False)

    def test_no_signing_for_current_version(self):
        with tempfile.TemporaryDirectory() as d:
            p = Path(d)/"state.json"
            mac.save(p, self.state)
            with patch.object(mac,"LEDGER",p), patch.object(mac,"sha",return_value=self.ref), \
                 patch.object(mac,"latest_plan",return_value={**self.plan,"version":"1.4.1"}), \
                 patch.object(mac,"build") as build, patch.object(mac,"publish") as publish:
                self.assertEqual(mac.execute(self.repo,"advance",{"floor":{self.repo:"1.4.1"}}),[])
                build.assert_not_called()
                publish.assert_not_called()

    def test_existing_tree(self):
        repo = next(k for k,(_,apps) in ci.PROJECTS.items()
                    if ci.LISTINGS[apps[0]][1].encode() in (ci.ROOT/"manifest.xml").read_bytes())
        self.assertEqual(len(gate.controls(ci.ROOT, repo)), 64)
        self.assertEqual(len(gate.file_lock(ci.ROOT,repo)), 1+3*len(ci.PROJECTS[repo][1]))
        gate.validate_tree(subprocess.check_output(["git","ls-tree","-rz","HEAD"],cwd=ci.ROOT))


if __name__ == "__main__":
    unittest.main()
