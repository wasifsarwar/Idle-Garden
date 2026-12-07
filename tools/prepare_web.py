"""Give each exported garden a content-specific URL while keeping the V1 loader compatible."""
import hashlib
import json
import re
import shutil
import sys
from pathlib import Path

folder = Path(sys.argv[1])
settings = (Path(__file__).resolve().parents[1] / "game/project.godot").read_text()
version = re.search(r'^config/version="([^"]+)"$', settings, re.MULTILINE)[1]
pack = folder / "index.pck"
digest = hashlib.sha256(pack.read_bytes()).hexdigest()[:16]
name = f"garden-{digest}.pck"
shutil.copyfile(pack, folder / name)

entry = folder / "index.html"
html = entry.read_text()
match = re.search(r"^const config = (.+);$", html, re.MULTILINE)
if not match:
    raise ValueError("No Godot configuration in the exported HTML")
config = json.loads(match[1])
config["mainPack"] = name
config["fileSizes"][name] = pack.stat().st_size
html = html[:match.start(1)] + json.dumps(config, separators=(",", ":")) + html[match.end(1):]
entry.write_text(html.replace('content="GARDEN_VERSION"', f'content="{version}"'))
print(f"Prepared Sprout Idle Garden {version} with {name}")
