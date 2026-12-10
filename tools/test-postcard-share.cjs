// Exercise the shipped postcard bridge without Godot, a native share sheet, or network access.
const test = require("node:test");
const assert = require("node:assert/strict");
const {Blob, File} = require("node:buffer");
const fs = require("node:fs");
const path = require("node:path");
const vm = require("node:vm");

const shell = fs.readFileSync(path.join(__dirname, "../game/shell.html"), "utf8");
const source = shell.match(/<script>([\s\S]*?)<\/script>/)[1];
const png = Buffer.from("iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=", "base64");
const filename = "sprout-idle-garden-2026-12-07.png";

function deferred() {
  let resolve, reject;
  const promise = new Promise((done, fail) => { resolve = done; reject = fail; });
  return {promise, resolve, reject};
}

function openPostcard(navigator = {}, FileConstructor = File) {
  const nodes = {};
  const urls = new Map();
  const revoked = [];
  let serial = 0;
  for (const id of ["canvas", "postcard-dialog", "postcard-print", "postcard-download",
    "postcard-close", "postcard-share", "postcard-help", "postcard-status"]) {
    const listeners = {};
    const classes = new Set(id === "postcard-download" ? ["primary"] : []);
    nodes[id] = {
      hidden: false, disabled: false, open: false, textContent: "", focused: false,
      classList: {
        contains: name => classes.has(name),
        toggle(name, on) { if (on) classes.add(name); else classes.delete(name); },
      },
      removeAttribute(name) { delete this[name]; },
      addEventListener(name, callback) { listeners[name] = callback; },
      emit(name) { listeners[name]?.(); },
      showModal() { this.open = true; },
      close() { this.open = false; this.emit("close"); },
      focus() { this.focused = true; },
    };
  }
  nodes["postcard-help"].textContent = shell.match(/<p id="postcard-help">([^<]+)<\/p>/)[1];
  const window = {};
  vm.runInNewContext(source, {
    window, navigator, Blob, File: FileConstructor, Uint8Array, atob,
    document: {getElementById: id => nodes[id]},
    URL: {
      createObjectURL(blob) {
        const url = "blob:postcard-" + ++serial;
        urls.set(url, blob);
        return url;
      },
      revokeObjectURL(url) { revoked.push(url); urls.delete(url); },
    },
  });
  return {
    preview: (bytes = png, name = filename) => window.SproutPostcard.preview(bytes.toString("base64"), name),
    dialog: nodes["postcard-dialog"], image: nodes["postcard-print"],
    download: nodes["postcard-download"], share: nodes["postcard-share"],
    help: nodes["postcard-help"], status: nodes["postcard-status"],
    canvas: nodes.canvas, close: () => nodes["postcard-close"].onclick(),
    urls, revoked,
  };
}

test("supported file sharing uses the ready PNG directly on activation, without reentrancy", async () => {
  const pending = deferred();
  const checked = [];
  const shared = [];
  const page = openPostcard({
    canShare({files}) { checked.push(files[0]); return true; },
    share(data) { shared.push(data); return pending.promise; },
  });
  page.preview();
  assert.equal(page.dialog.open, true);
  assert.equal(page.share.hidden, false);
  assert.equal(page.download.classList.contains("primary"), false);
  assert.match(page.help.textContent, /Save Image or Save to Photos if offered/);
  assert.match(page.help.textContent, /touch and hold/);
  assert.equal(shared.length, 0, "preparing the preview must not open the share sheet");
  assert.equal(checked[0].name, filename);
  assert.equal(checked[0].type, "image/png");
  assert.deepEqual(Buffer.from(await checked[0].arrayBuffer()), png);

  const click = page.share.onclick();
  assert.equal(shared.length, 1, "navigator.share must run before the first await in the click handler");
  assert.equal(shared[0].files.length, 1);
  assert.equal(shared[0].files[0], checked[0], "share the already prepared file, not a URL");
  assert.equal(page.share.disabled, true);
  await page.share.onclick();
  assert.equal(shared.length, 1, "a second activation cannot open another native share");
  pending.resolve();
  await click;
  assert.equal(page.share.disabled, false);
  assert.match(page.status.textContent, /ready to save or share again/);
  assert.equal(page.dialog.open, true, "keep the image and download fallback after sharing");
  assert.equal(page.urls.has(page.download.href), true);
});

test("unsupported or rejected file sharing retains the ordinary PNG and long-press fallback", async t => {
  const shouldNotShare = () => { throw Error("Native sharing should not be called"); };
  const cases = [
    ["no share API", {}],
    ["no file capability API", {share: shouldNotShare}],
    ["no share method", {canShare: () => true}],
    ["file sharing rejected", {share: shouldNotShare, canShare: () => false}],
    ["capability check throws", {share: shouldNotShare, canShare: () => { throw Error("Policy blocked"); }}],
    ["File unavailable", {share: shouldNotShare, canShare: () => true}, null],
  ];
  for (const [name, navigator, constructor] of cases) {
    await t.test(name, async () => {
      const page = openPostcard(navigator, constructor);
      page.preview();
      assert.equal(page.share.hidden, true);
      assert.equal(page.download.classList.contains("primary"), true);
      assert.equal(page.download.download, filename);
      assert.equal(page.download.href, page.image.src);
      const blob = page.urls.get(page.download.href);
      assert.equal(blob.type, "image/png");
      assert.deepEqual(Buffer.from(await blob.arrayBuffer()), png);
      assert.match(page.help.textContent, /Touch and hold/);
      assert.match(page.help.textContent, /Download PNG saves a file/);
      assert.doesNotMatch(page.help.textContent, /share sheet/);
      await page.share.onclick();
      if (name === "capability check throws") assert.match(page.status.textContent, /Image sharing isn't available here/);
      else assert.equal(page.status.textContent, "");
    });
  }
});

test("canceling the share sheet leaves the postcard ready for an explicit retry", async () => {
  let calls = 0;
  const page = openPostcard({
    canShare: () => true,
    async share() { if (++calls === 1) throw new DOMException("Canceled", "AbortError"); },
  });
  page.preview();
  const url = page.image.src;
  await page.share.onclick();
  assert.equal(calls, 1, "cancellation must not trigger an automatic retry");
  assert.match(page.status.textContent, /canceled/i);
  assert.equal(page.share.disabled, false);
  assert.equal(page.dialog.open, true);
  assert.equal(page.download.href, url);
  assert.equal(page.urls.has(url), true);
  await page.share.onclick();
  assert.equal(calls, 2);
  assert.doesNotMatch(page.status.textContent, /canceled/i);
});

test("real asynchronous and synchronous share errors offer recovery without discarding the PNG", async t => {
  for (const synchronous of [false, true]) {
    await t.test(synchronous ? "synchronous failure" : "rejected promise", async () => {
      const error = new DOMException("Sharing not allowed", "NotAllowedError");
      const page = openPostcard({
        canShare: () => true,
        share() { if (synchronous) throw error; return Promise.reject(error); },
      });
      page.preview();
      await page.share.onclick();
      assert.match(page.status.textContent, /Couldn't share/);
      assert.match(page.status.textContent, /Try again.*touch and hold.*Download PNG/);
      assert.equal(page.share.disabled, false);
      assert.equal(page.share.hidden, false);
      assert.equal(page.urls.has(page.download.href), true);
      assert.equal(page.dialog.open, true);
    });
  }
});

test("replacing previews revokes the old URL and refreshes the shared file and capability", async () => {
  let supported = true;
  let shared;
  const page = openPostcard({canShare: () => supported, async share(data) { shared = data.files[0]; }});
  page.preview();
  const firstUrl = page.image.src;
  const nextPng = Buffer.concat([png, Buffer.from("next postcard")]);
  page.preview(nextPng, "next.png");
  assert.deepEqual(page.revoked, [firstUrl]);
  assert.equal(page.urls.has(firstUrl), false);
  assert.notEqual(page.image.src, firstUrl);
  await page.share.onclick();
  assert.equal(shared.name, "next.png");
  assert.deepEqual(Buffer.from(await shared.arrayBuffer()), nextPng);
  supported = false;
  page.preview();
  assert.equal(page.share.hidden, true);
  assert.equal(page.download.classList.contains("primary"), true);
  assert.equal(page.status.textContent, "");
  assert.doesNotMatch(page.help.textContent, /share sheet/);
  assert.equal(page.urls.size, 1);
});

test("closing clears the image, file and URL, then returns focus to the game", async () => {
  let calls = 0;
  const page = openPostcard({canShare: () => true, async share() { calls++; }});
  page.preview();
  const url = page.image.src;
  page.close();
  assert.equal(page.dialog.open, false);
  assert.equal(page.canvas.focused, true);
  assert.equal(page.image.src, undefined);
  assert.equal(page.download.href, undefined);
  assert.equal(page.download.download, undefined);
  assert.equal(page.share.hidden, true);
  assert.equal(page.urls.size, 0);
  assert.deepEqual(page.revoked, [url]);
  await page.share.onclick();
  assert.equal(calls, 0);
  page.dialog.emit("close");
  assert.deepEqual(page.revoked, [url], "an already-cleared URL must not be revoked twice");
});

test("pending shares cannot overwrite a new preview or allow overlapping native sheets", async t => {
  for (const outcome of ["resolve", "reject"]) {
    await t.test(outcome, async () => {
      const pending = deferred();
      let calls = 0;
      const page = openPostcard({
        canShare: () => true,
        share() { calls++; return calls === 1 ? pending.promise : Promise.resolve(); },
      });
      page.preview();
      const click = page.share.onclick();
      if (outcome === "reject") page.close();
      page.preview(png, "next.png");
      assert.equal(page.share.disabled, true);
      await page.share.onclick();
      assert.equal(calls, 1);
      if (outcome === "reject") pending.reject(new Error("Previous share failed"));
      else pending.resolve();
      await click;
      assert.equal(page.status.textContent, "", "a stale share result must not alter the new postcard");
      assert.equal(page.share.disabled, false);
      assert.equal(page.download.download, "next.png");
      assert.equal(page.urls.size, 1);
      await page.share.onclick();
      assert.equal(calls, 2);
    });
  }
});

test("a queued close event does not clear a newly reopened postcard", () => {
  const page = openPostcard();
  page.preview();
  page.dialog.open = false;
  page.preview(png, "reopened.png");
  page.dialog.emit("close");
  assert.equal(page.dialog.open, true);
  assert.equal(page.download.download, "reopened.png");
  assert.equal(page.urls.has(page.image.src), true);
  assert.equal(page.canvas.focused, false);
});
