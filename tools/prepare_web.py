"""Prepare versioned game content and a streaming runtime for GitHub Pages."""
import hashlib
import json
import re
import shutil
import subprocess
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
# Pages does not offer per-file response header configuration. Serve compressed bytes
# as binary assets and use the browser's streaming decoder before WebAssembly compile.
wasm = folder / "index.wasm"
runtime = "engine-" + hashlib.sha256(wasm.read_bytes()).hexdigest()[:16]
subprocess.run(["node", "-e", """
const fs = require('node:fs'), z = require('node:zlib');
const [input, prefix] = process.argv.slice(1), wasm = fs.readFileSync(input);
fs.writeFileSync(prefix + '-br.bin', z.brotliCompressSync(wasm,
  {params: {[z.constants.BROTLI_PARAM_QUALITY]: 9}}));
fs.writeFileSync(prefix + '-gz.bin', z.gzipSync(wasm, {level: 9}));
""", str(wasm), str(folder / runtime)], check=True)
loader_path = folder / "index.js"
loader = loader_path.read_text()
native_fetch = "return fetch(file).then(function (response)"
runtime_fetch = "return (raw && file === 'index.wasm' && window.sproutLoadRuntime ? window.sproutLoadRuntime() : fetch(file)).then(function (response)"
if loader.count(native_fetch) == 1:
    loader = loader.replace(native_fetch, runtime_fetch)
elif runtime_fetch not in loader:
    raise ValueError("Unsupported Godot export loader: could not locate the runtime transport")
loader_name = "engine-" + hashlib.sha256(loader.encode()).hexdigest()[:16] + ".js"
(folder / loader_name).write_text(loader)
html, replacements = re.subn(r'<script src="(?:index|engine-[0-9a-f]{16})\.js"></script>',
                             f'<script src="{loader_name}"></script>', html)
if replacements != 1:
    raise ValueError("Could not identify exactly one Godot loader script")
runtime_loader = Path(__file__).with_name("runtime-loader.js").read_text().replace("GARDEN_RUNTIME_PREFIX", runtime)
runtime_tag = '<script id="garden-runtime-loader">' + runtime_loader + '</script>'
if "<!-- GARDEN_RUNTIME_LOADER -->" in html:
    html = html.replace("<!-- GARDEN_RUNTIME_LOADER -->", runtime_tag)
elif '<script id="garden-runtime-loader">' in html:
    html = re.sub(r'<script id="garden-runtime-loader">.*?</script>', lambda _: runtime_tag, html, flags=re.S)
else:
    raise ValueError("No engine preload marker in the exported HTML")
match = re.search(r"^const config = (.+);$", html, re.MULTILINE)
if not match:
    raise ValueError("No Godot configuration in the exported HTML")
config = json.loads(match[1])
config["mainPack"] = name
config["fileSizes"][name] = pack.stat().st_size
html = html[:match.start(1)] + json.dumps(config, separators=(",", ":")) + html[match.end(1):]
entry.write_text(html.replace('content="GARDEN_VERSION"', f'content="{version}"'))
print(f"Prepared Sprout Idle Garden {version} with {name} and {runtime}")
