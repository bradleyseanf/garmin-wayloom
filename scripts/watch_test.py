"""Offline checks for the release catalog, profile paths and deterministic ZIPs."""
import io
import unittest
import zipfile

import profiles
import release
from watch_bundle import archive


class DownloadChecks(unittest.TestCase):
    def test_profiles_include_the_expected_manifests_and_layouts(self):
        # read_index also checks unique parts, profile paths and API levels.
        rows = profiles.read_index()
        self.assertGreater(len(rows), 2)
        for file in profiles.ROOT.glob("*.jungle"):
            targets = profiles.read_index(file.name == "field.jungle")
            lines = [s for s in file.read_text().splitlines() if ".resourcePath =" in s
                     and not s.startswith("base.")]
            self.assertEqual(len(lines), len(targets))
            self.assertEqual({s.split(".", 1)[0] for s in lines}, {r["device"] for r in targets})
            for line in lines:
                for subdir in line.split(";")[1:]:
                    self.assertTrue((profiles.ROOT / subdir / "resources.xml").is_file(), subdir)

    def test_archive_does_not_include_local_metadata(self):
        entries = {"fr965/APP.PRG": b"sample", "Start here.txt": b"Instructions"}
        payload = archive(entries)
        self.assertEqual(payload, archive(dict(reversed(list(entries.items())))))
        with zipfile.ZipFile(io.BytesIO(payload)) as z:
            self.assertEqual(z.namelist(), sorted(entries))
            self.assertIsNone(z.testzip())
            for info in z.infolist():
                self.assertEqual(info.date_time, (1980, 1, 1, 0, 0, 0))
                self.assertEqual(info.extra, b"")
                self.assertEqual(z.read(info), entries[info.filename])

    def test_downloads_require_a_complete_program_set(self):
        downloads = {name: b"sample" for name in release.FILES}
        self.assertEqual(len(release.sums(downloads).splitlines()), len(release.FILES))
        for product in release.PRODUCTS:
            for suffix in ("-Watches.zip", "-41mm.prg", "-45mm.prg"):
                self.assertIn(product + suffix, downloads)
        for invalid in ({}, {**downloads, "debug.xml": b"no"},
                        {**downloads, release.FILES[0]: b""}):
            with self.assertRaises(SystemExit):
                release.sums(invalid)


if __name__ == "__main__":
    unittest.main()
