"""Exercise release qualification, signing inputs and artifact validation without Garmin secrets."""
import hashlib
import importlib.util
import json
from pathlib import Path
import subprocess
import tempfile
import unittest
from unittest.mock import patch
import zipfile

import store_ci as ci

QUEUE = Path(__file__).resolve().parents[1] / "docs/signing/signer_queue.py"
spec = importlib.util.spec_from_file_location("signer_queue", QUEUE)
queue = importlib.util.module_from_spec(spec)
spec.loader.exec_module(queue)


def manifest(version="1.0.0", ident="a", kind="watch-app", program=""):
    products = f'<products><product partNumber="006-B1000-00" filename="{program}" sig="{"x"*64}"/></products>' if program else ""
    return f'<manifest><application id="{ident}" type="{kind}" entry="App" version="{version}">{products}</application></manifest>'.encode()


class StoreChecks(unittest.TestCase):
    def test_release_intent(self):
        self.assertTrue(ci.versions([manifest("1.0.1")], [manifest()]))
        self.assertFalse(ci.versions([manifest()], [manifest()]))
        for version, ident, kind in (("0.9.0", "a", "watch-app"), ("1.0.1", "b", "watch-app"),
                                      ("1.0.1", "a", "datafield"), ("latest", "a", "watch-app")):
            with self.subTest(version=version, ident=ident), self.assertRaises(ValueError):
                ci.versions([manifest(version, ident, kind)], [manifest()])

    def test_two_listings_advance_together(self):
        old = [manifest(), manifest(ident="b", kind="datafield")]
        new = [manifest("1.0.1"), manifest("1.0.1", "b", "datafield")]
        self.assertTrue(ci.versions(new, old))
        with self.assertRaises(ValueError):
            ci.versions([new[0], old[1]], old)

    def test_profile_not_generated_or_missing_regions(self):
        row = {"device": "sample", "part": "006-B1000-00", "regional": "006-B2000-00"}
        data = {"deviceId": "sample", "displayName": "Sample",
                "worldWidePartNumber": row["part"],
                "partNumbers": [{"number": row["part"]}, {"number": row["regional"]}]}
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            folder = root / "sample"
            folder.mkdir()
            file = folder / "compiler.json"
            file.write_text(json.dumps(data))
            ci.profile_check(root, [row])
            for modified in ({**data, "displayName": "Sample CI"},
                             {**data, "partNumbers": data["partNumbers"][:1]}):
                file.write_text(json.dumps(modified))
                with self.assertRaises(ValueError):
                    ci.profile_check(root, [row])
            file.unlink()
            with self.assertRaises(ValueError):
                ci.profile_check(root, [row])

    def test_original_key_fingerprint(self):
        with tempfile.TemporaryDirectory() as tmp:
            key = Path(tmp) / "dummy.der"
            subprocess.run(["openssl", "genpkey", "-algorithm", "RSA", "-pkeyopt",
                            "rsa_keygen_bits:4096", "-outform", "DER", "-out", str(key)],
                           check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            key.chmod(0o600)
            public = subprocess.check_output(["openssl", "pkey", "-inform", "DER", "-in", str(key),
                                              "-pubout", "-outform", "DER"])
            digest = hashlib.sha256(public).hexdigest()
            self.assertEqual(ci.key_fingerprint(key, digest), digest)
            ci.verify_public_key(public, key)
            with self.assertRaises(ValueError):
                ci.verify_public_key(b"not a public key", key)
            with self.assertRaises(ValueError):
                ci.key_fingerprint(key, "0" * 64)
            key.chmod(0o644)
            with self.assertRaises(ValueError):
                ci.key_fingerprint(key, digest)

    def test_private_compiler_uses_no_public_scripts(self):
        source = Path("/work/source")
        key = Path("/private/one.der")
        with patch.object(ci.subprocess, "run") as call, patch.object(Path, "is_dir", return_value=False):
            ci.isolated_compile(source, Path("/vendor/sdk/bin"), key, Path("/vendor/Devices"),
                                Path("/work/out"), ["-f", "monkey.jungle", "-y", "/key.der"])
        cmd = call.call_args.args[0]
        self.assertEqual(cmd[0], "bwrap")
        self.assertIn("--unshare-all", cmd)
        self.assertIn("--clearenv", cmd)
        self.assertEqual(cmd[cmd.index("/key.der") - 1], str(key))
        self.assertIn("/sdk/bin/monkeyc", cmd)
        self.assertNotIn("scripts/build.sh", cmd)
        self.assertNotIn("scripts/store_ci.py", cmd)
        self.assertNotIn("/private", cmd)  # no host key directory mount
        self.assertTrue(call.call_args.kwargs["check"])

    def test_jungle_rejects_external_paths(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp).resolve()
            (root / "source").mkdir()
            (root / "resources").mkdir()
            jungle = root / "monkey.jungle"
            valid = "project.manifest = manifest.xml\nbase.sourcePath = source\nbase.resourcePath = resources\n"
            jungle.write_text(valid)
            ci.validate_jungle(root, jungle.name, "manifest.xml", {"sample"})
            for value in ("base.sourcePath = ../private", "sample.resourcePath = /key.der",
                          "sample.projectHook = script"):
                jungle.write_text(valid + value)
                with self.assertRaises(ValueError):
                    ci.validate_jungle(root, jungle.name, "manifest.xml", {"sample"})

    def test_package_scope(self):
        with tempfile.TemporaryDirectory() as tmp:
            folder = Path(tmp)
            package = folder / "Demo.iq"
            program = "006-B1000-00/Demo.prg"
            row = {"device": "sample", "part": "006-B1000-00", "regional": ""}
            generated = manifest(program=program)
            valid = {"manifest.xml": generated, "manifest.sig2": b"sig", "dev_key.pub": b"pub", program: b"compiled"}
            def write(entries):
                with zipfile.ZipFile(package, "w") as output:
                    for name, body in entries.items():
                        output.writestr(name, body)
            write(valid)
            self.assertEqual(ci.check_package(package, manifest(), [row], folder, b"dummy-key"), 1)
            for bad in ({**valid, program: b"contains dummy-key"},
                        {**valid, "../outside": b"path"},
                        {**valid, "manifest.xml": manifest("1.0.1", program=program)},
                        {k: v for k, v in valid.items() if k != program}):
                write(bad)
                with self.assertRaises(ValueError):
                    ci.check_package(package, manifest(), [row], folder, b"dummy-key")
            write(valid)
            with self.assertRaises(ValueError):
                ci.check_package(package, manifest(), [{**row, "regional": "006-B2000-00"}], folder, b"dummy-key")


class QueueChecks(unittest.TestCase):
    def setUp(self):
        self.repo = "bradleyseanf/garmin-wayloom"
        self.sha = "a" * 40
        self.run = {"head_sha": self.sha, "head_branch": "main", "event": "push",
                    "status": "completed", "head_repository": {"full_name": self.repo},
                    "path": ".github/workflows/venu.yml", "actor": {"login": queue.OWNER},
                    "triggering_actor": {"login": queue.OWNER}, "id": 1, "conclusion": "success"}

    def test_manual_dispatch_requires_full_reviewed_sha(self):
        with patch.dict(queue.os.environ, {"GITHUB_EVENT_NAME": "workflow_dispatch",
                                         "REQUESTED_APP": "wayloom", "REQUESTED_SHA": self.sha}, clear=True):
            self.assertEqual(queue.requested_apps(), ("wayloom",))
            with patch.dict(queue.os.environ, {"REQUESTED_SHA": "main"}), self.assertRaises(ValueError):
                queue.requested_apps()

    def test_owner_main_only(self):
        self.assertTrue(queue.valid_run(self.run, self.repo, self.sha, "main", "venu", owner=True))
        for change in ({"head_sha": "b"*40}, {"head_branch": "dev"}, {"event": "pull_request"},
                       {"head_repository": {"full_name": "fork/repo"}}, {"actor": {"login": "other"}},
                       {"triggering_actor": {"login": "other"}}, {"status": "in_progress"}):
            self.assertFalse(queue.valid_run({**self.run, **change}, self.repo, self.sha, "main", "venu", owner=True))

    def test_only_passing_build_or_unrelated_publish_failure(self):
        green = {"name": "build", "head_sha": self.sha, "conclusion": "success"}
        for conclusion, other, expected in (
            ("success", [], True),
            ("failure", [{"name": "publish / verify", "conclusion": "failure"}], True),
            ("failure", [{"name": "other", "conclusion": "failure"}], False),
            ("failure", [], False),
        ):
            def fake_api(repo, path):
                branch = "dev" if "branch=dev" in path else "main"
                run = {**self.run, "head_branch": branch, "id": 1 if branch == "dev" else 2,
                       "conclusion": "success" if branch == "dev" else conclusion}
                if "workflows" in path:
                    return {"workflow_runs": [run]}
                return {"jobs": [green] if "/1/" in path else [green, *other]}
            with self.subTest(conclusion=conclusion, other=other), patch.object(queue, "api", fake_api):
                self.assertEqual(queue.builds(self.repo, self.sha), expected)
        self.assertFalse(queue.one_green([green, green], "build", self.sha))
        self.assertFalse(queue.one_green([{**green, "conclusion": "failure"}], "build", self.sha))


if __name__ == "__main__":
    unittest.main()
