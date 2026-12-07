"""Read the specific script tags and configuration emitted by our Godot HTML shell."""
import json
import re

ENGINE_TAG = re.compile(r'<script src="(?P<name>index\.js|engine-[0-9a-f]{16}\.js)"></script>')
RUNTIME_TAG = re.compile(r'<script id="garden-runtime-loader">.*?</script>', re.DOTALL)
CONFIG = re.compile(r"^const config = (.+);$", re.MULTILINE)


def engine_tag(html):
    tags = list(ENGINE_TAG.finditer(html))
    if len(tags) != 1:
        raise ValueError(f"Expected one Godot engine script, found {len(tags)}")
    return tags[0]


def read_config(html):
    match = CONFIG.search(html)
    if not match:
        raise ValueError("Missing Godot configuration in the exported HTML")
    return json.loads(match[1])
