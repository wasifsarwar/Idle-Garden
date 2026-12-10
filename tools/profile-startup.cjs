// Measure both web exports on the same network and renderer using isolated guest profiles.
const assert = require("node:assert/strict");
const fs = require("node:fs");
const http = require("node:http");
const path = require("node:path");
const zlib = require("node:zlib");
const {chromium} = require("playwright");

const [baseline, candidate, output] = process.argv.slice(2);
if (!output) throw new Error("Usage: node profile-startup.cjs V2.1_EXPORT CANDIDATE_EXPORT REPORT.json");

const roots = {baseline: path.resolve(baseline), candidate: path.resolve(candidate)};
const mimeTypes = {
  ".wasm": "application/wasm",
  ".js": "text/javascript",
  ".html": "text/html",
  ".png": "image/png",
  ".bin": "application/octet-stream",
  ".pck": "application/octet-stream",
};
const latencyMs = 70;
const downloadMbps = 20;
const visitTypes = ["cold", "returning"];
// Reverse the order of each consecutive baseline/candidate pair.
const runOrder = ["baseline", "candidate", "candidate", "baseline", "baseline", "candidate"];

function loadExportFiles() {
  const files = new Map();
  for (const [version, directory] of Object.entries(roots)) {
    for (const name of fs.readdirSync(directory)) {
      const extension = path.extname(name);
      const type = mimeTypes[extension];
      if (!type || (extension === ".html" && name !== "index.html")) continue;

      let data = fs.readFileSync(path.join(directory, name));
      const headers = {
        "content-type": type,
        "cache-control": name === "index.html" ? "no-cache" : "public, max-age=600",
      };
      // Give the baseline a gzip-compressed engine, even on hosts that serve WASM raw.
      if (extension !== ".bin" && extension !== ".png") {
        data = zlib.gzipSync(data, {level: 9});
        headers["content-encoding"] = "gzip";
      }
      headers["content-length"] = data.length;
      files.set(`/${version}/${name}`, {data, headers});
    }
  }
  return files;
}

const files = loadExportFiles();
const server = http.createServer((request, response) => {
  let pathname = new URL(request.url, "http://localhost").pathname;
  if (pathname === "/blank") {
    response.writeHead(200, {"content-type": "text/html"});
    response.end("<title>Next sample</title>");
    return;
  }
  if (pathname.endsWith("/")) pathname += "index.html";

  const asset = files.get(pathname);
  if (!asset) {
    response.writeHead(404);
    response.end();
    return;
  }
  response.writeHead(200, asset.headers);
  response.end(asset.data);
});

// Runs inside each new browser document. Start timing from navigation and finish after
// the real splash disappears and the browser has had a chance to paint the canvas.
function observeFirstGardenPaint() {
  window.gardenLoadingPhases = [];
  window.gardenPrematureCompletion = false;
  const observer = new MutationObserver(() => {
    const splash = document.getElementById("splash");
    if (!splash) return;
    if (splash.style.display !== "none") {
      const message = document.getElementById("message")?.textContent;
      if (!message) return;
      const phase = message.replace(/ \d+%$/, "");
      if (window.gardenLoadingPhases.at(-1) !== phase) window.gardenLoadingPhases.push(phase);
      if (/\b100%/.test(message) || document.getElementById("loading-progress")?.value === 100) {
        window.gardenPrematureCompletion = true;
      }
      return;
    }
    window.gardenSplashHiddenMs = performance.now();
    observer.disconnect();
    requestAnimationFrame(() => {
      requestAnimationFrame(() => {
        window.gardenReadyMs = performance.now();
      });
    });
  });
  observer.observe(document, {attributes: true, childList: true, subtree: true});
}

// Runs in the measured page after the first garden paint.
function readStartupMetrics() {
  const assets = performance.getEntriesByType("resource").filter(entry =>
    new URL(entry.name).origin === location.origin
  );
  const runtimeFilename = /(?:index\.wasm|engine-[0-9a-f]{16}-(?:br|gz)\.bin)$/;
  const runtimes = assets.filter(entry => runtimeFilename.test(entry.name)).map(entry => ({
    name: new URL(entry.name).pathname.split("/").pop(),
    transferBytes: entry.transferSize,
    encodedBytes: entry.encodedBodySize,
    startMs: Math.round(entry.startTime),
  }));
  const marks = performance.getEntriesByType("mark")
    .filter(entry => entry.name.startsWith("sprout-runtime-"))
    .map(entry => entry.name);

  return {
    readyMs: Math.round(window.gardenReadyMs),
    splashHiddenMs: window.gardenSplashHiddenMs,
    firstFrameMs: performance.getEntriesByName("sprout-garden-first-frame")[0]?.startTime ?? null,
    loadingPhases: window.gardenLoadingPhases,
    prematureCompletion: window.gardenPrematureCompletion,
    assetTransferBytes: assets.reduce((sum, asset) => sum + asset.transferSize, 0),
    marks,
    runtimes,
  };
}

async function verifyStartup(page, version, visit, metrics) {
  if (version === "candidate") {
    assert.ok(metrics.loadingPhases.includes("Preparing your garden…"), "Show the work after file loading");
    assert.equal(metrics.prematureCompletion, false, "Never show 100% while the garden is still opening");
    assert.ok(metrics.firstFrameMs > 0 && metrics.splashHiddenMs >= metrics.firstFrameMs,
      "Keep the loading screen until Godot has drawn the garden");
  }
  if (visit === "cold") {
    assert.equal(metrics.runtimes.length, 1, "Cold startup must request the engine exactly once");
    if (version === "candidate") {
      assert.match(metrics.runtimes[0].name, /-(?:br|gz)\.bin$/);
      assert.ok(metrics.marks.includes("sprout-runtime-fetched"));
      // Persistence runs alongside compilation. Its completion is outside readyMs.
      await page.waitForFunction(
        () => performance.getEntriesByName("sprout-runtime-stored").length > 0,
        null,
        {timeout: 20000}
      );
    }
  } else if (version === "candidate") {
    assert.ok(metrics.marks.includes("sprout-runtime-cache-hit"), "The second document must read Cache Storage");
    assert.equal(metrics.runtimes.length, 0, "No runtime request should be issued on a cache hit");
  } else {
    assert.ok(metrics.runtimes.length <= 1, "Baseline returning visit requested the engine twice");
  }
}

async function measureVisitPair(browser, origin, version) {
  const context = await browser.newContext({
    viewport: {width: 420, height: 760},
    hasTouch: true,
    deviceScaleFactor: 1,
  });
  try {
    await context.addInitScript(observeFirstGardenPaint);
    const page = await context.newPage();
    const cdp = await context.newCDPSession(page);
    await cdp.send("Network.enable");
    await cdp.send("Network.emulateNetworkConditions", {
      offline: false,
      latency: latencyMs,
      downloadThroughput: downloadMbps * 1_000_000 / 8,
      uploadThroughput: 5_000_000 / 8,
    });

    const samples = [];
    for (const visit of visitTypes) {
      await page.goto(`${origin}/${version}/?visit=${visit}`, {waitUntil: "commit"});
      await page.waitForFunction(() => window.gardenReadyMs > 0, null, {timeout: 120000});
      const metrics = await page.evaluate(readStartupMetrics);
      await verifyStartup(page, version, visit, metrics);
      samples.push({version, visit, ...metrics});
      await page.goto(origin + "/blank"); // Release the game's tab lock between navigations.
    }
    return samples;
  } finally {
    await context.close();
  }
}

function summarizeSamples(samples) {
  const medians = [];
  for (const version of Object.keys(roots)) {
    for (const visit of visitTypes) {
      const group = samples.filter(sample => sample.version === version && sample.visit === visit);
      // Each group contains exactly three samples from the balanced run order.
      const median = measure => group.map(measure).sort((a, b) => a - b)[1];
      const stats = {
        version,
        visit,
        readyMs: median(sample => sample.readyMs),
        assetTransferBytes: median(sample => sample.assetTransferBytes),
        runtimeTransferBytes: median(sample =>
          sample.runtimes.reduce((sum, runtime) => sum + runtime.transferBytes, 0)
        ),
      };
      medians.push(stats);
      console.log("Startup median", JSON.stringify(stats));
    }
  }
  return medians;
}

async function main() {
  await new Promise((resolve, reject) => {
    server.once("error", reject);
    server.listen(0, "127.0.0.1", resolve);
  });
  let browser;
  try {
    browser = await chromium.launch({channel: "chrome", args: ["--enable-unsafe-swiftshader"]});
    const origin = "http://127.0.0.1:" + server.address().port;
    const samples = [];
    for (const version of runOrder) {
      samples.push(...await measureVisitPair(browser, origin, version));
    }
    const report = {browser: browser.version(), downloadMbps, latencyMs, samples, medians: summarizeSamples(samples)};
    fs.writeFileSync(output, JSON.stringify(report, null, 2));
  } finally {
    if (browser) await browser.close();
    await new Promise(resolve => server.close(resolve));
  }
}

main().catch(error => {
  console.error(error);
  process.exitCode = 1;
});
