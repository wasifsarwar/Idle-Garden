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
    assert.equal(await page.title(), "Sprout Idle Garden");
    const version = await page.locator('meta[name="application-version"]').getAttribute("content");
    assert.match(version,/^\d+\.\d+\.\d+$/);
    const packLoaded = await page.evaluate(() => performance.getEntriesByType("resource")
      .some(entry => /garden-[a-f0-9]{16}\.pck$/.test(new URL(entry.name).pathname)));
    assert.ok(packLoaded,"loaded the content-specific game pack");
    const screenshot = await page.screenshot();
    const sea = await page.evaluate(async encoded => {
      const response = await fetch("data:image/png;base64," + encoded);
      const bitmap = await createImageBitmap(await response.blob());
      const canvas = new OffscreenCanvas(bitmap.width, bitmap.height);
      const ctx = canvas.getContext("2d");
      ctx.drawImage(bitmap, 0, 0);
      return [...ctx.getImageData(12, 290, 1, 1).data];
    }, screenshot.toString("base64"));
    assert.ok(sea[0] < 215 && sea[2] - sea[0] > 30, "Water should read as aqua: " + sea);
    console.log("Shoreline water RGB", sea.slice(0,3));
    await waitForSave(s=>s.pots.length===1,"starter island");
    await new Promise(resolve=>setTimeout(resolve,3300));
    await page.touchscreen.tap(231,452);
    await waitForSave(s=>s.harvests===1,"first harvest");
    await page.touchscreen.tap(60,723);
    await page.touchscreen.tap(231,452);
    await page.touchscreen.tap(220,419);
    await waitForSave(s=>s.goal_ready,"pot beside path");
    await page.touchscreen.tap(344,669);
    await waitForSave(s=>s.goal_claimed,"path reward");
    await page.touchscreen.tap(161,723);
    await page.touchscreen.tap(265,454);
    await waitForSave(s=>s.ground.length===9,"shore purchase");
    await page.touchscreen.tap(358,723);
    await page.touchscreen.tap(276,450);
    const before = await waitForSave(s=>s.pots.length===2,"second pot");
    await page.close();
    page = await context.newPage();
    await open();
    const after = await waitForSave(s=>s.pots.length===2,"reopened island");
    assert.deepEqual(after.ground,before.ground);
    assert.ok(after.goal_claimed && after.cash>=before.cash);
    async function earn(price, flowers) {
      for (let attempt = 0; attempt < 45; attempt++) {
        if ((await snapshot()).cash >= price) return;
        for (const [x,y] of flowers) await page.touchscreen.tap(x,y);
        await page.waitForTimeout(1000);
      }
      throw new Error("Could not earn " + price + " cents with the visible flowers");
    }
    const daisies = [[220,390],[276,420]];
    await earn(1200,daisies);
    await page.touchscreen.tap(368,716);
    await page.touchscreen.tap(165,389);
    await waitForSave(s=>s.pots.some(p=>p[3]==="pansy"),"plant first pansy");
    await page.close();
    page = await context.newPage();
    await open();
    await waitForSave(s=>s.pots.length===3 && s.pots.some(p=>p[3]==="pansy"),"saved pansy garden");
    await earn(1800,[...daisies,[165,359]]);
    await page.touchscreen.tap(375,718);
    await page.touchscreen.tap(255,314);
    const grove = await waitForSave(s=>s.trees.length===1,"plant first pine");
    await page.close();
    page = await context.newPage();
    await open();
    const restored = await waitForSave(s=>s.trees.length===1 && s.pots.length===3,"reopen the grove");
    assert.deepEqual(restored.trees,grove.trees);
    console.log("Phone playtest passed: daisy, move, reward, land, second bed, pansy, pine and persistence across three reopens.");
  } finally { await browser.close(); }
}
main().catch(err=>{console.error(err);process.exitCode=1;});
