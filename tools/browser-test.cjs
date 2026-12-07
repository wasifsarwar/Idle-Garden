// Run against a locally served export. This test uses the same touch controls as a player.
const { chromium } = require("playwright");
const assert = require("node:assert/strict");

async function main() {
  const browser = await chromium.launch({ channel: "chrome", args: ["--enable-unsafe-swiftshader"] });
  try {
    const context = await browser.newContext({viewport:{width:420,height:760},hasTouch:true,deviceScaleFactor:1});
    let page = await context.newPage();
    const url = process.argv[2] || "http://127.0.0.1:8000";
    async function open() {
      await page.goto(url);
      await page.locator("#splash").waitFor({state:"hidden",timeout:90000});
    }
    // Godot persists its user:// directory as Emscripten IDBFS file entries.
    async function snapshot() {
      return page.evaluate(async () => {
        const databases = await indexedDB.databases();
        for (const {name} of databases) {
          const db = await new Promise((resolve,reject) => {
            const req = indexedDB.open(name); req.onsuccess = () => resolve(req.result); req.onerror = () => reject(req.error);
          });
          if (!db.objectStoreNames.contains("FILE_DATA")) { db.close(); continue; }
          const rows = await new Promise((resolve,reject) => {
            const req = db.transaction("FILE_DATA").objectStore("FILE_DATA").getAll();
            req.onsuccess = () => resolve(req.result); req.onerror = () => reject(req.error);
          });
          db.close();
          const saves = rows.filter(row => row.contents).flatMap(row => {
            try { const data = JSON.parse(new TextDecoder().decode(row.contents)); return data.garden ? [data] : []; }
            catch { return []; }
          });
          if (saves.length) return JSON.parse(saves.sort((a,b)=>b.revision-a.revision)[0].garden);
        }
        return null;
      });
    }
    async function waitForSave(predicate, label) {
      for (let attempt=0; attempt<40; attempt++) {
        const data = await snapshot();
        if (data && predicate(data)) return data;
        await new Promise(resolve=>setTimeout(resolve,450));
      }
      throw new Error("Save did not reach " + label + ". Last save: " + JSON.stringify(await snapshot()));
    }
    await open();
    await waitForSave(s=>s.pots.length===1,"starter island");
    await new Promise(resolve=>setTimeout(resolve,3300));
    await page.touchscreen.tap(233,448);
    await waitForSave(s=>s.harvests===1,"first harvest");
    await page.touchscreen.tap(60,723);
    await page.touchscreen.tap(233,448);
    await page.touchscreen.tap(221,420);
    await waitForSave(s=>s.goal_ready,"pot beside path");
    await page.touchscreen.tap(344,669);
    await waitForSave(s=>s.goal_claimed,"path reward");
    await page.touchscreen.tap(161,723);
    await page.touchscreen.tap(272,458);
    await waitForSave(s=>s.ground.length===9,"shore purchase");
    await page.touchscreen.tap(358,723);
    await page.touchscreen.tap(283,451);
    const before = await waitForSave(s=>s.pots.length===2,"second pot");
    await page.close();
    page = await context.newPage();
    await open();
    const after = await waitForSave(s=>s.pots.length===2,"reopened island");
    assert.deepEqual(after.ground,before.ground);
    assert.ok(after.goal_claimed && after.cash>=before.cash);
    console.log("Phone-layout browser playtest passed, including closing and reopening the tab.");
  } finally { await browser.close(); }
}
main().catch(err=>{console.error(err);process.exitCode=1;});
