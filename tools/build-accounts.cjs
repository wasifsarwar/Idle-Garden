const {buildSync} = require("esbuild");
const fs = require("node:fs");
const crypto = require("node:crypto");
const path = require("node:path");
const out = process.argv[2] || "web";
const result = buildSync({
  entryPoints: ["cloud/accounts.js"], bundle: true, minify: true, write: false,
  format: "iife", target: "es2021",
  nodePaths: (process.env.NODE_PATH || "").split(path.delimiter).filter(Boolean)
});
const bytes = result.outputFiles[0].contents;
const hash = crypto.createHash("sha256").update(bytes).digest("hex").slice(0,16);
const filename = "accounts-" + hash + ".js";
fs.writeFileSync(path.join(out,filename),bytes);
const entry = path.join(out,"index.html");
const html = fs.readFileSync(entry,"utf8");
if (!html.includes('src="accounts.js"')) throw new Error("Missing account integration in web shell");
fs.writeFileSync(entry,html.replace('src="accounts.js"','src="' + filename + '"'));
