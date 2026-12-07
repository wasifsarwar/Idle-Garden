// Compare shipping web exports under the same network and renderer. Use isolated guest profiles.
const assert = require("node:assert/strict");
const fs = require("node:fs");
const http = require("node:http");
const path = require("node:path");
const zlib = require("node:zlib");
const {chromium} = require("playwright");

const [baseline, candidate, output] = process.argv.slice(2);
if (!output) throw new Error("Usage: node profile-startup.cjs V2.1_EXPORT CANDIDATE_EXPORT REPORT.json");
const roots = {baseline: path.resolve(baseline), candidate: path.resolve(candidate)};
const types = {".wasm":"application/wasm",".js":"text/javascript",".html":"text/html",
  ".png":"image/png",".bin":"application/octet-stream",".pck":"application/octet-stream"};
const files = new Map();
for (const [version, directory] of Object.entries(roots)) {
  for (const name of fs.readdirSync(directory)) {
    const type = types[path.extname(name)];
    if (!type || name !== "index.html" && name.endsWith(".html")) continue;
    let data = fs.readFileSync(path.join(directory, name));
    const headers = {"content-type": type, "cache-control": name === "index.html" ? "no-cache" : "public, max-age=600"};
    // Give the baseline a gzip-compressed engine, even on hosts that serve WASM raw.
    if (!name.endsWith(".bin") && !name.endsWith(".png")) {
      data = zlib.gzipSync(data, {level: 9});
      headers["content-encoding"] = "gzip";
    }
    headers["content-length"] = data.length;
    files.set("/" + version + "/" + name, {data, headers});
  }
}
const server = http.createServer((req,res) => {
  let pathname = new URL(req.url,"http://localhost").pathname;
  if (pathname === "/blank") {res.writeHead(200, {"content-type":"text/html"});res.end("<title>Next sample</title>");return;}
  if (pathname.endsWith("/")) pathname += "index.html";
  const asset = files.get(pathname);
  if (!asset) {res.writeHead(404);res.end();return;}
  res.writeHead(200,asset.headers);
  res.end(asset.data);
});

async function profile(browser, origin, version) {
  const context = await browser.newContext({viewport:{width:420,height:760},hasTouch:true,deviceScaleFactor:1});
  try {
    // Both versions are timed after their real splash disappears and the browser can paint the canvas.
    await context.addInitScript(() => {
      const observer = new MutationObserver(() => {
        const splash = document.getElementById("splash");
        if (splash?.style.display !== "none") return;
        observer.disconnect();
        requestAnimationFrame(() => requestAnimationFrame(() => {window.gardenReadyMs = performance.now();}));
      });
      observer.observe(document, {attributes:true,childList:true,subtree:true});
    });
    const page = await context.newPage();
    const cdp = await context.newCDPSession(page);
    await cdp.send("Network.enable");
    await cdp.send("Network.emulateNetworkConditions", {offline:false,latency:70,
      downloadThroughput:20_000_000/8,uploadThroughput:5_000_000/8});
    const samples = [];
    for (const visit of ["cold","returning"]) {
      await page.goto(origin + "/" + version + "/?visit=" + visit, {waitUntil:"commit"});
      await page.waitForFunction(() => window.gardenReadyMs > 0, null, {timeout:120000});
      const metrics = await page.evaluate(() => {
        const assets = performance.getEntriesByType("resource").filter(e => new URL(e.name).origin === location.origin);
        const runtimes = assets.filter(e => /(?:index\.wasm|engine-[0-9a-f]{16}-(?:br|gz)\.bin)$/.test(e.name));
        return {readyMs:Math.round(window.gardenReadyMs),assetTransferBytes:assets.reduce((n,e)=>n+e.transferSize,0),
          runtimes:runtimes.map(e=>({name:new URL(e.name).pathname.split("/").pop(),
            transferBytes:e.transferSize,encodedBytes:e.encodedBodySize,startMs:Math.round(e.startTime)}))};
      });
      assert.equal(metrics.runtimes.length,1,"Expected exactly one game engine request in "+version+" "+visit);
      if (version === "candidate") assert.match(metrics.runtimes[0].name,/-(?:br|gz)\.bin$/);
      // Include actual returning transfer size. Browsers may evict large entries under memory pressure.
      samples.push({version,visit,...metrics});
      await page.goto(origin+"/blank");
    }
    return samples;
  } finally {await context.close();}
}
async function main() {
  await new Promise((resolve,reject) => {server.once("error",reject);server.listen(0,"127.0.0.1",resolve);});
  let browser;
  try {
    browser = await chromium.launch({channel:"chrome",args:["--enable-unsafe-swiftshader"]});
    const origin = "http://127.0.0.1:"+server.address().port;
    const samples = [];
    for (const version of ["baseline","candidate","candidate","baseline","baseline","candidate"])
      samples.push(...await profile(browser,origin,version));
    const medians = [];
    for (const version of ["baseline","candidate"]) for (const visit of ["cold","returning"]) {
      const rows = samples.filter(r=>r.version===version && r.visit===visit);
      const median = f => rows.map(f).sort((a,b)=>a-b)[1];
      const stats = {version,visit,readyMs:median(r=>r.readyMs),assetTransferBytes:median(r=>r.assetTransferBytes),
        runtimeTransferBytes:median(r=>r.runtimes[0].transferBytes)};
      medians.push(stats);
      console.log("Startup median",JSON.stringify(stats));
    }
    fs.writeFileSync(output,JSON.stringify({browser:browser.version(),downloadMbps:20,latencyMs:70,samples,medians},null,2));
  } finally {
    if (browser) await browser.close();
    await new Promise(resolve=>server.close(resolve));
  }
}
main().catch(error=>{console.error(error);process.exitCode=1;});
