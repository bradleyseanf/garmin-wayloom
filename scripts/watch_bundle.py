"""Export signed programs from a local SDK package. Never ship IQ debug files."""
import hashlib
import io
from pathlib import Path
import re
import subprocess
import tempfile
import xml.etree.ElementTree as ET
import zipfile

from profiles import ROOT, read_index
from release_gate import require


def archive(entries):
    data = io.BytesIO()
    with zipfile.ZipFile(data, "w", compression=zipfile.ZIP_STORED) as out:
        for name, body in sorted(entries.items()):
            # Fixed metadata keeps the committed checksum independent of build time.
            info = zipfile.ZipInfo(name, (1980, 1, 1, 0, 0, 0))
            info.create_system = 3
            info.external_attr = 0o100644 << 16
            out.writestr(info, body)
    return data.getvalue()


def export(app, folder):
    rows = read_index(workout=app == "WayloomWorkout")
    source = ROOT / ("field.xml" if app == "WayloomWorkout" else "manifest.xml")
    raw = ET.parse(source).getroot()[0]
    require(re.fullmatch(r"[A-Za-z]+", app), "Invalid app name.")
    package = folder / (app + ".iq")
    require(package.is_file() and not package.is_symlink(), "Build a fresh store package first.")

    def read(*args):
        return subprocess.check_output(["tar", *args], timeout=120)

    listing = read("-tf", package).decode("utf-8").splitlines()
    require(len(listing) == len(set(listing)) and {"manifest.xml", "manifest.sig2", "dev_key.pub"} <= set(listing),
            "Incomplete SDK package.")
    generated = ET.fromstring(read("-xOf", package, "manifest.xml"))[0]
    require(all(raw.get(k) == generated.get(k) for k in ("id", "type", "entry", "version")),
            "Built the wrong store package.")
    products = {p.get("partNumber"): p for p in generated.findall("./{*}products/{*}product")}
    members = []
    parts = [part for row in rows for part in [row["part"], *row["regional"].split()]]
    require(set(products) == set(parts), "The SDK package and region list differ.")
    for part in parts:
        path = part + "/" + app + ".prg"
        entry = products.get(part)
        require(entry is not None and path in listing and entry.get("filename") == path
                and len(entry.get("sig", "")) > 32, "Missing signed program for " + part)
        members.append(path)
    mode = read("-tvf", package, *members).decode().splitlines()
    require(len(mode) == len(members) and all(item.startswith("-") for item in mode),
            "Expected only regular files.")

    filename = "WAYRUN.PRG" if app == "WayloomWorkout" else app.upper() + ".PRG"
    title = "Wayloom Workout" if app == "WayloomWorkout" else app
    entries = {}
    regional = []
    with tempfile.TemporaryDirectory(dir=folder) as tmp:
        read("-xf", package, "-C", tmp, *members)
        def program(part):
            binary = Path(tmp) / part / (app + ".prg")
            require(binary.is_file() and not binary.is_symlink() and 0 < binary.stat().st_size <= 2_000_000,
                    "Watch program missing or invalid.")
            data = binary.read_bytes()
            require(str(Path.home()).encode() not in data and b"PRIVATE KEY" not in data, "Private content in watch program.")
            return data

        for row in rows:
            data = program(row["part"])
            for part in row["regional"].split():
                other = program(part)
                if data != other:
                    path = "regions/" + part + "/" + filename
                    entries[path] = other
                    regional.append(f"{row['name']} ({part})\t{path}\n")
            if row["device"] in ("venu441mm", "venu445mm"):
                direct = folder / (app + "-" + row["device"][5:] + ".prg")
                require(direct.read_bytes() == data, "Direct download differs from the store build.")
            entries[row["device"] + "/" + filename] = data
    listing = "".join(f"{row['name']}\t{row['device']}/{filename}\n"
                      for row in sorted(rows, key=lambda x: x["name"].casefold()))
    variants = ""
    if regional:
        variants = ("\nRegional editions\n\n"
                    "For these models, look for PartNumber in GARMIN/GarminDevice.xml.\n"
                    "Keep the file private. If the number matches a row below, use that\n"
                    "file instead of the standard one.\n\n" + "".join(sorted(regional)))
    guide = f"""{title} {raw.get("version")}

Look up your watch below. Open the matching folder and copy only {filename}
to GARMIN/APPS on your watch over USB. Eject the watch before unplugging.
Use the exact model and case size. If yours is missing, skip this install.

https://bradleyseanf.github.io/fieldpin-ios/

Watch model\tFile
{listing}{variants}"""
    entries["Start here.txt"] = guide.encode("utf-8")
    for path in [ROOT / "LICENSE", *sorted((ROOT / "licenses").glob("*.txt"))]:
        require(not path.is_symlink() and path.is_file(), "Missing license.")
        entries["licenses/" + path.name] = path.read_bytes()
    entries["SHA256SUMS"] = "".join(f"{hashlib.sha256(body).hexdigest()}  {path}\n"
                                     for path, body in sorted(entries.items())).encode()
    return archive(entries)
