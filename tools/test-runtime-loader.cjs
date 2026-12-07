// Exercise the shipped loader's callback, lock, cache and compatibility paths without network access.
const test = require("node:test");
const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");
const vm = require("node:vm");
const zlib = require("node:zlib");

const source = fs.readFileSync(path.join(__dirname, "runtime-loader.js"), "utf8");
const raw = Buffer.from("small game runtime");
const firstEngine = "engine-aaaaaaaaaaaaaaaa";
const nextEngine = "engine-bbbbbbbbbbbbbbbb";
const origin = "https://example.org";
const project = origin + "/Idle-Garden/";

// Cache Storage returns a fresh response body for every read, including reads in another tab.
function memoryStorage() {
  const caches = new Map();
  const key = request => typeof request === "string" ? request : request.url;
  return {
    async open(name) {
      if (!caches.has(name)) caches.set(name, new Map());
      const files = caches.get(name);
      return {
        async put(request, response) {
          files.set(key(request), {body: await response.arrayBuffer(), headers: response.headers});
        },
        async match(request) {
          const entry = files.get(key(request));
          return entry && new Response(entry.body, {headers: entry.headers});
        },
        async keys() {
          return [...files.keys()].map(url => ({url}));
        },
        async delete(request) {
          return files.delete(key(request));
        },
      };
    },
  };
}

function openDocument({
  search = "",
  locked = false,
  packedAvailable = true,
  formats = ["gzip"],
  caches,
  root = project,
  engine = firstEngine,
  release = "2.2.1",
  wasm = raw,
  packedBytes,
} = {}) {
  const calls = [];
  const marks = [];
  const window = {};
  let finishPersistence;
  const persisted = new Promise(resolve => { finishPersistence = resolve; });
  const globals = {
    window,
    caches,
    location: {search, href: root + search},
    URL,
    URLSearchParams,
    Response,
    document: {querySelector: () => ({content: release})},
    performance: {
      mark(name) {
        marks.push(name);
        if (name === "sprout-runtime-stored") finishPersistence();
      },
    },
    navigator: {
      locks: {query: async () => ({held: locked ? [{name: "sprout-isle-active-v1"}] : []})},
    },
    DecompressionStream: class {
      constructor(format) {
        if (!formats.includes(format)) throw new TypeError("Decoder unavailable");
        return new DecompressionStream(format);
      }
    },
    async fetch(name, options) {
      calls.push([name, options?.cache]);
      if (name === "index.wasm") return new Response(wasm);
      if (!packedAvailable) return new Response(null, {status: 404});
      return new Response(packedBytes || zlib.gzipSync(wasm));
    },
  };
  vm.runInNewContext(source.replace("GARDEN_RUNTIME_PREFIX", engine), globals);
  return {calls, marks, load: window.sproutLoadRuntime, persisted};
}

test("normal entry shares the speculative request and streams the original engine bytes", async () => {
  const page = openDocument();
  await new Promise(resolve => setImmediate(resolve));
  const pending = page.load();
  assert.equal(page.load(), pending);

  const response = await pending;
  assert.equal(response.headers.get("Content-Type"), "application/wasm");
  assert.equal(await response.text(), raw.toString());
  assert.deepEqual(page.calls, [[project + firstEngine + "-gz.bin", "force-cache"]]);
});

test("links and background tabs postpone the engine until the game acquires its lock", async () => {
  for (const options of [{search: "?mode=signIn&oobCode=test"}, {search: "?link=return"}, {locked: true}]) {
    const page = openDocument(options);
    await new Promise(resolve => setImmediate(resolve));
    assert.equal(page.calls.length, 0);
    assert.equal(await (await page.load()).text(), raw.toString());
  }
});

test("missing packed file or decoder falls back to the original runtime", async () => {
  for (const options of [{packedAvailable: false}, {formats: []}]) {
    const page = openDocument(options);
    assert.equal(await (await page.load()).text(), raw.toString());
    assert.equal(page.calls.at(-1)[0], "index.wasm");
  }
});

test("a second document boots from identical packed bytes without fetching the engine", async () => {
  const caches = memoryStorage();
  const cold = openDocument({caches});
  assert.equal(await (await cold.load()).text(), raw.toString());
  await cold.persisted;

  const returning = openDocument({caches});
  assert.equal(await (await returning.load()).text(), raw.toString());
  assert.deepEqual(returning.calls, []);
  assert.deepEqual(returning.marks, ["sprout-runtime-cache-hit"]);
});

test("private storage or a failed cache write still permits play and preserves older versions", async () => {
  const full = memoryStorage();
  const old = openDocument({caches: full, release: "2.1.9"});
  await (await old.load()).arrayBuffer();
  await old.persisted;

  const quotaExceeded = {
    async open(name) {
      return {...await full.open(name), async put() { throw Error("quota full"); }};
    },
  };
  const denied = {async open() { throw Error("storage denied"); }};
  for (const caches of [quotaExceeded, denied]) {
    const page = openDocument({caches, engine: nextEngine});
    assert.equal(await (await page.load()).text(), raw.toString());
    assert.equal(page.calls.length, 1);
  }

  const original = openDocument({caches: full});
  assert.equal(await (await original.load()).text(), raw.toString());
  assert.equal(original.calls.length, 0);
});

test("rotation removes prior engines only in this garden and retains newer and unrelated entries", async () => {
  const caches = memoryStorage();
  const otherRoot = origin + "/other/";
  const old = openDocument({caches, release: "2.2.9"});
  const sibling = openDocument({caches, root: otherRoot, release: "2.2.9"});
  await Promise.all([old.load(), sibling.load(), old.persisted, sibling.persisted]);

  const cache = await caches.open("sprout-idle-garden:runtime:" + project);
  const unrelated = project + "unrelated";
  const newer = project + "engine-cccccccccccccccc-br.bin";
  for (const url of [unrelated, newer]) {
    await cache.put(url, new Response("keep", {headers: {"X-Sprout-Release": "2.3.0"}}));
  }

  const update = openDocument({caches, engine: nextEngine, release: "2.2.10"});
  await update.load();
  await update.persisted;
  await new Promise(resolve => setImmediate(resolve)); // Rotation follows successful persistence.

  assert.equal(await cache.match(project + firstEngine + "-gz.bin"), undefined);
  assert.ok(await cache.match(project + nextEngine + "-gz.bin"));
  assert.ok(await cache.match(newer));
  assert.ok(await cache.match(unrelated));
  const other = openDocument({caches, root: otherRoot});
  await other.load();
  assert.equal(other.calls.length, 0);
});

if (process.env.GARDEN_RUNTIME_EXPORT) {
  test("the entire exported engine survives a cold and cached boot", async () => {
    const directory = process.env.GARDEN_RUNTIME_EXPORT;
    const original = fs.readFileSync(path.join(directory, "index.wasm"));
    const name = fs.readdirSync(directory).find(file => /^engine-[0-9a-f]{16}-gz\.bin$/.test(file));
    assert.ok(name, "Run prepare_web.py before checking the export");

    const engine = name.slice(0, -"-gz.bin".length);
    const packedBytes = fs.readFileSync(path.join(directory, name));
    const caches = memoryStorage();
    for (const returning of [false, true]) {
      const page = openDocument({engine, packedBytes, caches});
      const bytes = Buffer.from(await (await page.load()).arrayBuffer());
      assert.ok(bytes.equals(original), "Decoded bytes must match the exported WebAssembly");
      assert.equal(page.calls.length, returning ? 0 : 1);
      if (!returning) await page.persisted;
    }
    console.log("Full runtime", JSON.stringify({
      wasmBytes: original.length,
      coldPackedBytes: packedBytes.length,
      returningEngineTransferBytes: 0,
    }));
  });
}
