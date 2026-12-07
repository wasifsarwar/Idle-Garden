"""Package a Godot web export as one offline-playable HTML file."""
import base64
import gzip
import json
import re
import sys
from pathlib import Path

source = Path(sys.argv[1])
destination = Path(sys.argv[2])
assets = {}
html = (source / "index.html").read_text()
html = re.sub(r'<script id="garden-runtime-loader">.*?</script>', "", html, flags=re.S)
html = re.sub(r'<script src="accounts(?:-[a-f0-9]+)?\.js"></script>', "", html)
config = json.loads(re.search(r"^const config = (.+);$", html, re.MULTILINE)[1])
for name in ("index.wasm", config.get("mainPack", "index.pck")):
    assets[name] = base64.b64encode(gzip.compress((source / name).read_bytes(), mtime=0)).decode()
loader = re.search(r'<script src="(index\.js|engine-[0-9a-f]{16}\.js)"></script>', html)
if not loader:
    raise ValueError("Could not find Godot loader in the exported HTML")
js = (source / loader[1]).read_text().replace("</script", r"<\/script")
bootstrap = """
<script>
const gardenFiles = __FILES__;
const fetchFromNetwork = window.fetch.bind(window);
window.fetch = async function(request, options) {
  const url = new URL(request.url || String(request), document.baseURI);
  const name = url.pathname.split("/").pop();
  if (url.origin !== location.origin || !(name in gardenFiles)) return fetchFromNetwork(request, options);
  const compressed = Uint8Array.from(atob(gardenFiles[name]), c => c.charCodeAt(0));
  const bytes = new Blob([compressed]).stream().pipeThrough(new DecompressionStream("gzip"));
  return new Response(bytes, {headers: {"Content-Type": name.endsWith(".wasm") ? "application/wasm" : "application/octet-stream"}});
};
</script>
""".replace("__FILES__", json.dumps(assets))
marker = loader[0]
assert html.count(marker) == 1
destination.write_text(html.replace(marker, bootstrap + "<script>" + js + "</script>"))
