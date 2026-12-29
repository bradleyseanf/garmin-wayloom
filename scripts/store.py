"""Rebuild release-matched IQ files locally for manual upload. No network calls."""
import hashlib
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile

import release


def export():
    release.local_key()
    root = release.ROOT
    if release.run("git", "status", "--porcelain"):
        raise SystemExit("Commit release files first.")
    if sys.platform != "darwin":
        raise SystemExit("Use the signing Mac with the official device profiles.")
    if (root / "bin").is_symlink() or (root / "bin/store").is_symlink():
        raise SystemExit("Unexpected store output path.")
    os.umask(0o077)
    folder = root / "bin/store"
    folder.mkdir(parents=True, exist_ok=True)
    # Keep the local user name out of debug paths included in the store package.
    with tempfile.TemporaryDirectory(prefix="ConnectIQ-", dir="/private/tmp") as tmp, \
            tempfile.TemporaryDirectory(dir=folder) as deliver:
        build = Path(tmp)
        subprocess.run(["git", "checkout-index", "-a", "--prefix", tmp + "/"], cwd=root, check=True)
        subprocess.run([sys.executable, "-B", "scripts/release.py", "prepare"], cwd=build, check=True)
        if (build / "release/SHA256SUMS").read_bytes() != release.LOCK.read_bytes():
            raise SystemExit("Rebuilt programs differ from the signed release. Check the key, SDK and profiles.")
        hashes = []
        for app in release.PRODUCTS:
            package = build / "bin" / (app + ".iq")
            body = subprocess.check_output(["tar", "-xOf", package], timeout=120)
            if not body or any(marker in body for marker in (b"/Users/", b"/home/", b"PRIVATE KEY")):
                raise SystemExit("Unexpected private information in the package.")
            output = Path(deliver) / package.name
            shutil.copyfile(package, output)
            hashes.append(hashlib.sha256(output.read_bytes()).hexdigest() + "  " + output.name + "\n")
        (Path(deliver) / "SHA256SUMS").write_text("".join(hashes), encoding="ascii")
        target = folder / release.TAG
        if target.exists():
            raise SystemExit(f"Keep the existing {target}. Move it before rebuilding.")
        os.rename(deliver, target)
        print("Verified local files for manual Connect IQ upload:", target)


if __name__ == "__main__":
    export()
