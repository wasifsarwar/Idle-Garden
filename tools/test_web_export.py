"""Exercise both published and offline packaging with a small Godot-shaped export."""
import base64
import gzip
import hashlib
import json
import re
import tempfile
import unittest
from pathlib import Path

from prepare_web import prepare
from standalone import standalone
from web_export import engine_tag, read_config


class ExportTest(unittest.TestCase):
    def test_hosted_and_offline_exports_use_the_same_game(self):
        with tempfile.TemporaryDirectory() as scratch:
            directory = Path(scratch)
            pack = b"garden test data"
            engine = b"\x00asm test runtime"
            (directory / "index.pck").write_bytes(pack)
            (directory / "index.wasm").write_bytes(engine)
            (directory / "index.js").write_text("return fetch(file).then(function (response) {return response;})")
            entry = directory / "index.html"
            entry.write_text(
                '<meta content="GARDEN_VERSION">\n<!-- GARDEN_RUNTIME_LOADER -->\n'
                '<script src="accounts.js"></script>\n<script src="index.js"></script>\n'
                '<script>\nconst config = {"fileSizes":{}};\n</script>'
            )
            prepare(directory)
            html = entry.read_text()
            prepare(directory)
            self.assertEqual(entry.read_text(), html)
            self.assertNotIn("GARDEN_VERSION", html)

            pack_name = read_config(html)["mainPack"]
            self.assertEqual(pack_name, "garden-" + hashlib.sha256(pack).hexdigest()[:16] + ".pck")
            self.assertEqual((directory / pack_name).read_bytes(), pack)
            loader = (directory / engine_tag(html)["name"]).read_text()
            self.assertIn("window.sproutLoadRuntime()", loader)

            offline = directory / "offline.html"
            standalone(directory, offline)
            document = offline.read_text()
            self.assertNotIn('src="accounts.js"', document)
            self.assertNotIn('id="garden-runtime-loader"', document)
            encoded = json.loads(re.search(r"^const gardenFiles = (.+);$", document, re.MULTILINE)[1])
            assets = {name: gzip.decompress(base64.b64decode(data)) for name, data in encoded.items()}
            self.assertEqual(assets, {"index.wasm": engine, pack_name: pack})
            self.assertIn(loader, document)


if __name__ == "__main__":
    unittest.main()
