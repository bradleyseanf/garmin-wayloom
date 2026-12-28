"""Generate minimum compile-only CI targets from the public watch index.

These omit Garmin's simulator, graphics palette and regional SDK packages.
Use SDK Manager for device tests and the signed shipping builds.
"""
import csv
import json
from pathlib import Path
import re
import sys
import xml.etree.ElementTree as ET

ROOT = Path(__file__).resolve().parent.parent


def read_index(workout=False):
    with (ROOT / "devices.csv").open(encoding="utf-8", newline="") as source:
        rows = list(csv.DictReader(source))
    names = [row["device"] for row in rows]
    if not rows or len(names) != len(set(names)) or len(set(row["part"] for row in rows)) != len(names):
        raise ValueError("Expected a unique target and part number for each profile")
    parts = [part for row in rows for part in [row["part"], *row["regional"].split()]]
    if len(set(parts)) != len(parts) or not all(re.fullmatch(r"006-B\d+-\d\d", part) for part in parts):
        raise ValueError("Missing or duplicate regional part number")
    for row in rows:
        if not re.fullmatch("[a-z0-9]+", row["device"]) or not re.fullmatch(r"006-B\d+-\d\d", row["part"]):
            raise ValueError("Bad watch profile identifier")
        if not re.fullmatch(r"\d+\.\d+\.\d+", row["api"]):
            raise ValueError("Invalid API level")
    fields = [r for r in rows if r.get("workout") == "1"]
    for file in ("manifest.xml", "field.xml"):
        if (ROOT / file).exists():
            app = ET.parse(ROOT / file).getroot()[0]
            products = [elt.attrib["id"] for elt in app.findall("./{*}products/{*}product")]
            eligible = fields if file == "field.xml" else rows
            if not eligible or sorted(products) != sorted(r["device"] for r in eligible):
                raise ValueError("The device index and manifest differ")
            floor = tuple(map(int, app.attrib["minApiLevel"].split(".")))
            if not all(tuple(map(int, row["api"].split("."))) >= floor for row in eligible):
                raise ValueError("A target falls below the manifest API level")
    return fields if workout else rows


def generate(devices):
    for row in read_index():
        ident, product, api = row["device"], row["part"], row["api"]
        width, height, icon = (int(row[k]) for k in ("width", "height", "icon"))
        shape = "rectangle" if width != height or ident.startswith("venusq") else "round"
        types = [{"type": kind, "memoryLimit": int(row[k])*1024}
                 for kind, k in (("watchApp", "app_kb"), ("glance", "glance_kb"), ("datafield", "field_kb"))
                 if int(row[k])]
        data = {
            "deviceId": ident, "displayName": row["name"] + " CI",
            "deviceFamily": f"{shape}-{width}x{height}",
            "deviceGroup": "API level " + api.rsplit(".", 1)[0],
            "displayType": row["display"],
            "resolution": {"width": width, "height": height},
            "launcherIcon": {"width": icon, "height": 33 if ident.startswith("vivoactive3") else icon},
            "bitsPerPixel": int(row["bpp"]), "orientation": 0, "imageFormats": ["png"],
            "enhancedGraphicSupport": True, "alphaBlendingSupport": int(row["bpp"]) >= 16,
            "codePageSize": 4096, "appTypes": types,
            "worldWidePartNumber": product,
            "partNumbers": [{"number": product, "connectIQVersion": api,
                             "languages": [{"code": "eng", "fontSet": "ww"}]}],
        }
        # A minimal RGB palette keeps low-colour builds in the matrix.
        if int(row["bpp"]) == 4:
            data["antiAliasedFontSupport"] = False
            data["palette"] = {"colors": [r+g+b for r in ("00", "FF")
                                          for g in ("00", "FF") for b in ("00", "FF")]}
        target = devices / ident
        target.mkdir(parents=True, exist_ok=False)
        (target / "compiler.json").write_text(json.dumps(data), encoding="utf-8")


if __name__ == "__main__":
    generate(Path(sys.argv[1]))
