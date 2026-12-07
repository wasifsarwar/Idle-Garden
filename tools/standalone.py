"""Package a Godot web export as one offline-playable HTML file."""
import base64
import gzip
import json
import re
import sys
from pathlib import Path

from web_export import RUNTIME_TAG, engine_tag, read_config


def gzip_asset(asset):
    return base64.b64encode(gzip.compress(asset.read_bytes(), mtime=0)).decode("ascii")


def standalone(source, destination):
    html = (source / "index.html").read_text()
    html = RUNTIME_TAG.sub("", html)
    html = re.sub(r'<script src="accounts(?:-[a-f0-9]+)?\.js"></script>', "", html)
    names = ("index.wasm", read_config(html).get("mainPack", "index.pck"))
    assets = {name: gzip_asset(source / name) for name in names}
    bootstrap = Path(__file__).with_name("standalone-loader.js").read_text()
    bootstrap = bootstrap.replace("__GARDEN_EMBEDDED_FILES__", json.dumps(assets))

    tag = engine_tag(html)
    loader = (source / tag["name"]).read_text().replace("</script", r"<\/script")
    scripts = f"<script>{bootstrap}</script>\n<script>{loader}</script>"
    destination.write_text(html.replace(tag[0], scripts, 1))


if __name__ == "__main__":
    standalone(Path(sys.argv[1]), Path(sys.argv[2]))
