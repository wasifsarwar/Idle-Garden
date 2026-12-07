// Build the two binary transports GitHub Pages serves for the same Godot engine.
const {createHash} = require("node:crypto");
const fs = require("node:fs");
const path = require("node:path");
const zlib = require("node:zlib");

const exportDir = process.argv[2];
const engine = fs.readFileSync(path.join(exportDir, "index.wasm"));
const digest = createHash("sha256").update(engine).digest("hex").slice(0, 16);
const prefix = "engine-" + digest;
const brotliOptions = {params: {[zlib.constants.BROTLI_PARAM_QUALITY]: 9}};

fs.writeFileSync(path.join(exportDir, prefix + "-br.bin"), zlib.brotliCompressSync(engine, brotliOptions));
fs.writeFileSync(path.join(exportDir, prefix + "-gz.bin"), zlib.gzipSync(engine, {level: 9}));
process.stdout.write(prefix);
