"""Prepare a Godot export for GitHub Pages. Run before bundling the account client."""
import hashlib
import json
import re
import shutil
import subprocess
import sys
from pathlib import Path

from web_export import CONFIG, RUNTIME_TAG, engine_tag, read_config

TOOLS = Path(__file__).resolve().parent
NATIVE_FETCH = "return fetch(file).then(function (response)"
PACKED_FETCH = (
    "return (raw && file === 'index.wasm' && window.sproutLoadRuntime ? "
    "window.sproutLoadRuntime() : fetch(file)).then(function (response)"
)


def content_hash(contents):
    return hashlib.sha256(contents).hexdigest()[:16]


def copy_game_pack(directory):
    pack = directory / "index.pck"
    target = directory / f"garden-{content_hash(pack.read_bytes())}.pck"
    shutil.copyfile(pack, target)
    return target


def write_engine_loader(directory):
    """Patch the engine fetch only. Godot continues to fetch all other assets normally."""
    loader = (directory / "index.js").read_text()
    if loader.count(NATIVE_FETCH) == 1:
        loader = loader.replace(NATIVE_FETCH, PACKED_FETCH)
    elif loader.count(PACKED_FETCH) != 1:
        raise ValueError("Unexpected Godot loader: could not identify its engine fetch")
    name = f"engine-{content_hash(loader.encode())}.js"
    (directory / name).write_text(loader)
    return name


def embed_runtime(html, prefix):
    source = (TOOLS / "runtime-loader.js").read_text().replace("GARDEN_RUNTIME_PREFIX", prefix)
    script = f'<script id="garden-runtime-loader">{source}</script>'
    marker = "<!-- GARDEN_RUNTIME_LOADER -->"
    if marker in html:
        return html.replace(marker, script, 1)
    html, count = RUNTIME_TAG.subn(lambda _: script, html)
    if count != 1:
        raise ValueError("Missing engine preload marker in the exported HTML")
    return html


def prepare(directory):
    project = (TOOLS.parent / "game/project.godot").read_text()
    version = re.search(r'^config/version="([^"]+)"$', project, re.MULTILINE)[1]
    pack = copy_game_pack(directory)
    runtime = subprocess.check_output(["node", TOOLS / "pack-runtime.cjs", directory], text=True)
    loader_name = write_engine_loader(directory)

    entry = directory / "index.html"
    html = entry.read_text()
    html = html.replace(engine_tag(html)[0], f'<script src="{loader_name}"></script>', 1)
    html = embed_runtime(html, runtime)
    config = read_config(html)
    config["mainPack"] = pack.name
    config["fileSizes"][pack.name] = pack.stat().st_size
    encoded = json.dumps(config, separators=(",", ":"))
    html = CONFIG.sub(lambda _: f"const config = {encoded};", html, count=1)
    entry.write_text(html.replace('content="GARDEN_VERSION"', f'content="{version}"'))
    print(f"Prepared Sprout Idle Garden {version} with {pack.name} and {runtime}")


if __name__ == "__main__":
    prepare(Path(sys.argv[1]))
