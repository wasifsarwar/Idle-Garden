// Exercise the shipped loader's callback, lock, cache and compatibility paths without network access.
const test = require("node:test");
const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");
const vm = require("node:vm");
const zlib = require("node:zlib");
const source = fs.readFileSync(path.join(__dirname,"runtime-loader.js"),"utf8");
const raw = Buffer.from("small game runtime");
function open({search="",locked=false,packedAvailable=true,formats=["gzip"]}={}) {
  const calls = [], window = {};
  vm.runInNewContext(source, {window, location:{search}, URLSearchParams, Response,
    navigator:{locks:{query:async()=>({held:locked?[{name:"sprout-isle-active-v1"}]:[]})}},
    DecompressionStream: class {
      constructor(format) {
        if (!formats.includes(format)) throw new TypeError("Decoder unavailable");
        return new DecompressionStream(format);
      }
    },
    fetch: async (name,options) => {
      calls.push([name,options?.cache]);
      if (name==="index.wasm") return new Response(raw);
      if (!packedAvailable) return new Response(null,{status:404});
      return new Response(zlib.gzipSync(raw));
    }
  });
  return {calls,load:window.sproutLoadRuntime};
}
test("normal entry shares the speculative request and streams the original engine bytes", async()=>{
  const page=open();
  await new Promise(resolve=>setImmediate(resolve));
  const body=page.load();
  assert.equal(page.load(),body);
  const response=await body;
  assert.equal(response.headers.get("Content-Type"),"application/wasm");
  assert.equal(await response.text(),raw.toString());
  assert.deepEqual(page.calls,[["GARDEN_RUNTIME_PREFIX-gz.bin","force-cache"]]);
});
test("links and background tabs postpone the engine until the game acquires its lock", async()=>{
  for (const options of [{search:"?mode=signIn&oobCode=test"},{search:"?link=return"},{locked:true}]) {
    const page=open(options);
    await new Promise(resolve=>setImmediate(resolve));
    assert.equal(page.calls.length,0);
    assert.equal(await (await page.load()).text(),raw.toString());
  }
});
test("missing packed file or decoder falls back to the original runtime", async()=>{
  for (const options of [{packedAvailable:false},{formats:[]}]) {
    const page=open(options);
    assert.equal(await (await page.load()).text(),raw.toString());
    assert.equal(page.calls.at(-1)[0],"index.wasm");
  }
});
