// Build the two binary transports GitHub Pages serves for the same Godot engine.
const {createHash} = require("node:crypto");
const fs = require("node:fs");
const path = require("node:path");
const zlib = require("node:zlib");
const {promisify} = require("node:util");

const exportDir = process.argv[2];
const engine = fs.readFileSync(path.join(exportDir, "index.wasm"));
const digest = createHash("sha256").update(engine).digest("hex").slice(0, 16);
const prefix = "engine-" + digest;
const brotliOptions = {params: {[zlib.constants.BROTLI_PARAM_QUALITY]: 9}};

// The native encoders can run on separate libuv workers against the same input buffer.
async function packRuntime() {
  const [brotli, gzip] = await Promise.all([
    promisify(zlib.brotliCompress)(engine, brotliOptions),
    promisify(zlib.gzip)(engine, {level: 9})
  ]);
  fs.writeFileSync(path.join(exportDir, prefix + "-br.bin"), brotli);
  fs.writeFileSync(path.join(exportDir, prefix + "-gz.bin"), gzip);
  process.stdout.write(prefix);
}
packRuntime().catch(error => { console.error(error); process.exitCode = 1; });
