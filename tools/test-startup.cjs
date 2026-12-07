const test = require("node:test");
const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");
const vm = require("node:vm");

const shell = fs.readFileSync(path.join(__dirname, "../game/shell.html"), "utf8");
const source = [...shell.matchAll(/<script>([\s\S]*?)<\/script>/g)].at(-1)[1]
  .replace("$GODOT_CONFIG", "{}");
const flush = () => new Promise(resolve => setImmediate(resolve));

function deferred() {
  let resolve, reject;
  const promise = new Promise((yes, no) => { resolve = yes; reject = no; });
  return {promise, resolve, reject};
}

async function openPage({locks, beforePlay} = {}) {
  const started = deferred();
  const frames = [];
  const marks = [];
  const splash = {style: {}};
  const message = {textContent: "Opening your garden…"};
  const progress = {
    hidden: false,
    value: null,
    removeAttribute(name) {
      assert.equal(name, "value");
      this.value = null;
    },
  };
  let focused = false;
  let options;
  const canvas = {focus() { focused = true; }};
  const elements = {canvas, "#splash": splash, "#message": message, "#loading-progress": progress};
  const window = {SproutAccounts: {beforePlay}};
  vm.runInNewContext(source, {
    window,
    document: {querySelector: selector => elements[selector]},
    navigator: {locks},
    performance: {mark: name => marks.push(name)},
    requestAnimationFrame: callback => frames.push(callback),
    Engine: class {
      startGame(overrides) {
        options = overrides;
        return started.promise;
      }
    },
  });
  await flush();
  return {
    window, splash, message, progress, started, frames, marks,
    get options() { return options; },
    get focused() { return focused; },
    async paint() {
      for (const callback of frames.splice(0)) callback();
      await flush();
    },
  };
}

test("file progress changes to preparation instead of a premature 100%", async () => {
  const page = await openPage();
  page.options.onProgress(25, 100);
  assert.equal(page.message.textContent, "Loading game files… 25%");
  assert.equal(page.progress.value, 25);

  page.options.onProgress(100, 100);
  assert.equal(page.message.textContent, "Preparing your garden…");
  assert.equal(page.progress.value, null, "preparation has no measurable percentage");
  assert.equal(page.progress.hidden, false);
  assert.notEqual(page.splash.style.display, "none");

  page.options.onProgress(80, 100);
  assert.equal(page.message.textContent, "Preparing your garden…", "late progress cannot reverse the phase");
});

test("unknown file sizes stay indeterminate, and rounded or excess bytes never show 100%", async () => {
  const page = await openPage();
  page.options.onProgress(10, 0);
  assert.equal(page.message.textContent, "Loading game files…");
  assert.equal(page.progress.value, null);
  page.options.onProgress(999, 1000);
  assert.equal(page.progress.value, 99);
  page.options.onProgress(1001, 1000);
  assert.equal(page.message.textContent, "Preparing your garden…");
  assert.equal(page.progress.value, null);
});

test("cached startup waits for a drawn garden even when the last progress callback is missing", async () => {
  const page = await openPage({
    locks: {request: (name, options, callback) => {
      assert.equal(name, "sprout-isle-active-v1");
      assert.equal(options.ifAvailable, true);
      return callback({});
    }},
  });
  page.options.onProgress(99, 100);
  page.started.resolve();
  await flush();
  assert.equal(page.message.textContent, "Preparing your garden…");
  assert.equal(page.progress.value, null);
  assert.notEqual(page.splash.style.display, "none");
  assert.equal(page.focused, false);

  page.window.SproutLoading.ready();
  await flush();
  assert.notEqual(page.splash.style.display, "none", "give the drawn frame a chance to paint");
  await page.paint();
  assert.equal(page.splash.style.display, "none");
  assert.equal(page.focused, true);
  assert.deepEqual(page.marks, ["sprout-garden-first-frame"]);
});

test("a first-frame signal during startGame is retained without bypassing engine startup", async () => {
  const page = await openPage();
  page.window.SproutLoading.ready();
  await page.paint();
  assert.notEqual(page.splash.style.display, "none");
  page.started.resolve();
  await flush();
  await page.paint();
  assert.equal(page.splash.style.display, "none");
});

test("sign-in handoff and a busy garden tab do not leave a loading bar running", async () => {
  const handoff = deferred();
  const page = await openPage({
    beforePlay: handoff.promise,
    locks: {request: (name, options, callback) => callback(null)},
  });
  assert.equal(page.options, undefined, "wait for the sign-in link before starting Godot");
  handoff.resolve(true);
  await flush();
  assert.equal(page.options, undefined);
  assert.match(page.message.textContent, /^Signed in\. Return to the tab/);
  assert.equal(page.progress.hidden, true);
  assert.equal(page.focused, false);
});

test("startup errors replace progress and never expose an unready garden", async () => {
  for (const duringSignIn of [false, true]) {
    const handoff = deferred();
    const page = await openPage({beforePlay: duringSignIn ? handoff.promise : undefined});
    (duringSignIn ? handoff : page.started).reject(new Error("Connection interrupted."));
    await flush();
    assert.equal(page.message.textContent, "The garden could not open. Connection interrupted.");
    assert.equal(page.progress.hidden, true);
    assert.notEqual(page.splash.style.display, "none");
    assert.equal(page.focused, false);
  }
});
