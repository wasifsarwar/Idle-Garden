// Shared browser interactions for the exported Godot game. Each test owns its browser profile.
const assert = require("node:assert/strict");
const {setTimeout: sleep} = require("node:timers/promises");

const phone = {viewport: {width: 420, height: 760}, hasTouch: true, deviceScaleFactor: 1};

async function waitForGame(page) {
  await page.locator("#splash").waitFor({state: "hidden", timeout: 90000});
}

async function openGame(page, url) {
  await page.goto(url);
  await waitForGame(page);
}

async function until(read, accepts, label, timeoutMs = 35000, intervalMs = 450) {
  const deadline = Date.now() + timeoutMs;
  do {
    const value = await read();
    if (accepts(value)) return value;
    await sleep(intervalMs);
  } while (Date.now() < deadline);
  throw new Error("Timed out waiting for " + label);
}

// Playwright serializes this function into the browser. Keep its dependencies local.
// Godot rotates between two IDBFS save slots. A Firebase account has its own subdirectory.
async function saveSlots({uid, guestFixture}) {
  const databases = indexedDB.databases ? await indexedDB.databases() : [{name: "/userfs"}];
  const directory = uid ? "/userfs/sprout-isle/account-" + uid : "/userfs/sprout-isle";
  const decoder = new TextDecoder();
  let latest = null;
  let updated = 0;
  for (const {name} of databases) {
    if (name !== "/userfs") continue;
    const db = await new Promise((resolve, reject) => {
      const request = indexedDB.open(name);
      request.onsuccess = () => resolve(request.result);
      request.onerror = () => reject(request.error);
    });
    try {
      if (!db.objectStoreNames.contains("FILE_DATA")) continue;
      await new Promise((resolve, reject) => {
        const tx = db.transaction("FILE_DATA", guestFixture ? "readwrite" : "readonly");
        tx.oncomplete = resolve;
        tx.onerror = tx.onabort = () => reject(tx.error);
        const store = tx.objectStore("FILE_DATA");
        // A cursor walk also reads every shader-cache entry, one callback per record.
        // Queue both exact keys together so a poll takes one consistent snapshot.
        for (const slot of [0, 1]) {
          const key = `${directory}/sprout-idle-garden-${slot}.json`;
          const request = store.get(key);
          request.onsuccess = () => {
            const row = request.result;
            if (!row) return;
            let envelope;
            try {
              envelope = JSON.parse(decoder.decode(row.contents));
              if (typeof envelope.garden !== "string" || !Number.isSafeInteger(envelope.revision)) envelope = null;
            } catch { /* An interrupted slot write can leave the other slot readable. */ }
            if (guestFixture) {
              // Replace both guest slots while the game is closed. Account rows are never seeded.
              const revision = (envelope?.revision ?? 0) + 1;
              row.contents = new TextEncoder().encode(JSON.stringify({revision, garden: guestFixture}));
              row.timestamp = new Date();
              store.put(row, key);
              updated++;
            } else if (envelope && (!latest || envelope.revision > latest.revision)) {
              try {
                const garden = JSON.parse(envelope.garden);
                latest = {revision: envelope.revision, garden};
              } catch { /* A second slot may contain the last committed garden. */ }
            }
          };
        }
      });
    } finally {
      db.close();
    }
  }
  return guestFixture ? updated : latest?.garden ?? null;
}

function readGarden(page, uid = "") {
  return page.evaluate(saveSlots, {uid, guestFixture: null});
}

async function installGuestGarden(page, garden) {
  const updated = await page.evaluate(saveSlots, {uid: "", guestFixture: JSON.stringify(garden)});
  assert.ok(updated > 0, "Expected an existing guest slot for the island fixture");
}

function waitForGarden(page, accepts, label, {uid = "", timeoutMs = 30000, intervalMs = 450} = {}) {
  return until(() => readGarden(page, uid), garden => garden && accepts(garden), label, timeoutMs, intervalMs);
}

// Godot lays out a newly opened sheet on the next rendered frames. Wait for them instead
// of a fixed delay so a follow-up tap cannot land first on a slow, software-rendered runner.
async function tapAndRender(page, point) {
  await page.touchscreen.tap(...point);
  await page.evaluate(() => new Promise(done => requestAnimationFrame(() => requestAnimationFrame(done))));
}

function gardenControls(page, fixture) {
  const tap = point => tapAndRender(page, point);
  async function button(screen, name) {
    const entries = fixture.screens[screen];
    assert.ok(entries, "Unknown fixture screen: " + screen);
    const label = Object.keys(entries).find(text => text === name || text.startsWith(name + " "));
    assert.ok(label, "Missing " + name + " in " + screen);
    await tap(entries[label]);
  }
  async function choose(screen, category, option) {
    await button("opening", category);
    await button(screen, option);
  }
  return {tap, button, choose};
}

async function dragPot(page, from, to, {cancel = false} = {}) {
  const session = await page.context().newCDPSession(page);
  const touch = (type, point) => session.send("Input.dispatchTouchEvent", {
    type,
    touchPoints: point ? [{x: point[0], y: point[1], id: 0}] : []
  });
  try {
    await touch("touchStart", from);
    await sleep(650); // Exceed the gardener's long-press threshold.
    await touch("touchMove", to);
    await sleep(100);
    await touch(cancel ? "touchCancel" : "touchEnd");
  } finally {
    await session.detach();
  }
}

module.exports = {phone, openGame, waitForGame, until, readGarden, installGuestGarden, waitForGarden, tapAndRender, gardenControls, dragPot};
