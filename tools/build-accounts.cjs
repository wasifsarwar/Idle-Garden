const {buildSync} = require("esbuild");
const {createHash} = require("node:crypto");
const fs = require("node:fs");
const path = require("node:path");

const directory = process.argv[2] || "web";
const result = buildSync({
  entryPoints: ["cloud/accounts.js"],
  bundle: true,
  minify: true,
  write: false,
  format: "iife",
  target: "es2021",
  nodePaths: (process.env.NODE_PATH || "").split(path.delimiter).filter(Boolean)
});
const bundle = result.outputFiles[0].contents;
const digest = createHash("sha256").update(bundle).digest("hex").slice(0, 16);
const filename = "accounts-" + digest + ".js";
const entry = path.join(directory, "index.html");
const html = fs.readFileSync(entry, "utf8");
const accountScript = /<script src="accounts(?:-[0-9a-f]{16})?\.js"><\/script>/g;
if ((html.match(accountScript) || []).length !== 1) {
  throw new Error("Expected one account integration script in the web shell");
}
fs.writeFileSync(path.join(directory, filename), bundle);
fs.writeFileSync(entry, html.replace(accountScript, '<script src="' + filename + '"></script>'));
