"""Write tiny compile-only CI targets from the public device specifications.

No SDK Manager login or copied Garmin device packages. Local device tests and
shipping builds still use the official SDK Manager profiles.
"""
from pathlib import Path
import json
import sys

devices = Path(sys.argv[1])
for size, width, icon, product in [(41, 390, 54, "006-B4644-00"), (45, 454, 65, "006-B4643-00")]:
    ident = f"venu4{size}mm"
    target = devices / ident
    target.mkdir(parents=True, exist_ok=False)
    data = {
        "deviceId": ident,
        "displayName": f"Venu 4 {size}mm CI",
        "deviceFamily": f"round-{width}x{width}",
        "deviceGroup": "API level 6.0",
        "displayType": "amoled",
        "resolution": {"width": width, "height": width},
        "launcherIcon": {"width": icon, "height": icon},
        "bitsPerPixel": 16,
        "orientation": 0,
        "imageFormats": ["png"],
        "enhancedGraphicSupport": True,
        "alphaBlendingSupport": True,
        "codePageSize": 4096,
        "appTypes": [{"type": "watchApp", "memoryLimit": 786432}, {"type": "glance", "memoryLimit": 65536}, {"type": "datafield", "memoryLimit": 262144}],
        "worldWidePartNumber": product,
        "partNumbers": [{
            "number": product, "connectIQVersion": "6.0.3",
            "languages": [{"code": "eng", "fontSet": "ww"}],
        }],
    }
    (target / "compiler.json").write_text(json.dumps(data), encoding="utf8")
