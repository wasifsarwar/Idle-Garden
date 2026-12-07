// Run against a locally served export. This test uses the same touch controls as a player.
const { chromium } = require("playwright");
const assert = require("node:assert/strict");
const {mobileFixture}=require("./mobile-fixture.cjs");

async function main() {
  const fixture=mobileFixture();
  const world=fixture.world;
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
    async function waitForSave(predicate, label, timeout=30000) {
      const deadline=Date.now()+timeout;
      while (Date.now()<deadline) {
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
    async function tap(point) {
      await page.touchscreen.tap(...point);
      // Godot lays out a newly opened sheet on the next rendered frames.
      await page.evaluate(()=>new Promise(done=>requestAnimationFrame(()=>requestAnimationFrame(done))));
    }
    async function button(screen,name) {
      const items=fixture.screens[screen];
      const key=Object.keys(items).find(label=>label===name || label.startsWith(name+" "));
      assert.ok(key, "Missing " + name + " in " + screen);
      await tap(items[key]);
    }
    async function choose(screen,category,option) {
      await button("opening",category);
      await button(screen,option);
    }
    async function holdAndDrop(from,to,cancel=false) {
      const cdp=await context.newCDPSession(page);
      const touch=(type,point)=>cdp.send("Input.dispatchTouchEvent",{
        type,touchPoints:point ? [{x:point[0],y:point[1],id:0}] : []
      });
      try {
        await touch("touchStart",from);
        await page.waitForTimeout(650);
        await touch("touchMove",to);
        await page.waitForTimeout(100);
        await touch(cancel?"touchCancel":"touchEnd");
      } finally {await cdp.detach();}
    }
    // Install the old player's island in this disposable browser profile
    // while the game is closed, then exercise the normal on-launch migration.
    async function openMatureGarden() {
      await page.close();
      page = await context.newPage();
      await page.route("**/__qa_profile__",r=>r.fulfill({contentType:"text/html",body:"Fixture setup"}));
      await page.goto(new URL("__qa_profile__",url).href);
      const installed=await page.evaluate(async data=>{
        for(const {name} of await indexedDB.databases()) {
          const idb=await new Promise((ok,no)=>{const r=indexedDB.open(name);r.onsuccess=()=>ok(r.result);r.onerror=()=>no(r.error);});
          if(!idb.objectStoreNames.contains("FILE_DATA")) {idb.close();continue;}
          let count=0;
          await new Promise((ok,no)=>{
            const tx=idb.transaction("FILE_DATA","readwrite"), rows=tx.objectStore("FILE_DATA"), cur=rows.openCursor();
            cur.onsuccess=()=>{
              const record=cur.result;
              if(!record) return;
              if(/\/sprout-idle-garden-[01]\.json$/.test(String(record.key)) && !String(record.key).includes("/account-")) {
                const row=record.value;
                row.contents=new TextEncoder().encode(JSON.stringify({revision:100+count,garden:JSON.stringify(data)}));
                row.timestamp=new Date();
                record.update(row);
                count++;
              }
              record.continue();
            };
            tx.oncomplete=ok;tx.onerror=()=>no(tx.error);
          });
          idb.close();
          if(count) return count;
        }
        return 0;
      },fixture.legacy);
      assert.ok(installed,"installed the V2 island fixture");
      await open();
      await waitForSave(s=>s.version>=5 && s.ground.length===49,"mature V2 island migration");
    }
    await waitForSave(s=>s.pots.length===1,"starter island");
    await page.waitForTimeout(3500);
    await tap(world.starter);
    const harvested=await waitForSave(s=>s.harvests===1,"first harvest");
    await holdAndDrop(world.starter,world.invalid_drop,true);
    await holdAndDrop(world.starter,world.bed);
    const moved=await waitForSave(s=>s.goal_ready,"dragging the daisy beside a sidewalk");
    assert.deepEqual(moved.pots[0].slice(0,2),[1,1]);
    if (moved.harvests===harvested.harvests) {
      assert.equal(moved.pots[0][2],harvested.pots[0][2],"carrying a pot preserves its next bloom");
    }
    await button("reward","Claim $10");
    await waitForSave(s=>s.goal_claimed,"path reward");
    await choose("ground","Ground","Land");
    await tap(world.shore_first);
    await waitForSave(s=>s.ground.length===9,"first shore purchase");
    await tap(world.shore_next);
    await waitForSave(s=>s.ground.length===10,"second shore with same selected tool");
    await button("active","Done");
    // The pot beside the path now earns the rest of the next bed's price automatically.
    await waitForSave(s=>s.cash>=800,"gardener earnings for the next pot",110000);
    await choose("flowers","Flowers","Daisy");
    await tap(world.purchased);
    const before=await waitForSave(s=>s.pots.length===2,"plant second pot");
    await page.reload();
    await page.locator("#splash").waitFor({state:"hidden",timeout:90000});
    const after=await waitForSave(s=>s.pots.length===2 && s.goal_claimed,"reopened starter island");
    assert.deepEqual(after.ground,before.ground);
    console.log("Passed first harvest, long-press carrying, sticky shoreline purchases and local autosave.");

    await openMatureGarden();
    await choose("edit","Edit","Inspect");
    await tap(world.mature_pansy);
    await page.waitForTimeout(1150);
    await button("inspection","Upgrade");
    await waitForSave(s=>s.upgrades.some(([x,z,l])=>x===0 && z===-2 && l===2),"one upgraded pansy");
    await button("upgraded","Close");
    await choose("ground","Ground","Grass colors");
    await button("colors","Rose grass");
    await tap(world.mature_under_pansy);
    await tap(world.mature_under_pansy);
    await waitForSave(s=>s.finishes.some(([x,z,t])=>x===0 && z===-2 && t==="grass_rose"),"rose grass under the upgraded pansy");
    await choose("ground","Ground","Paving finishes");
    await button("paving","Brick");
    await tap(world.mature_path);
    await tap(world.mature_path);
    await waitForSave(s=>s.finishes.some(([x,z,t])=>x===2 && z===0 && t==="path_brick"),"brick sidewalk");
    await choose("mature_flowers","Flowers","Tulip");
    await tap(world.mature_empty);
    await waitForSave(s=>s.pots.some(p=>p[3]==="tulip"),"plant newly unlocked tulip");
    await choose("mature_flowers","Flowers","Sunflower");
    await tap(world.mature_empty_two);
    await waitForSave(s=>s.pots.some(p=>p[3]==="sunflower"),"plant level-five sunflower");
    await choose("mature_buildings","Buildings","Cottage");
    await tap(world.mature_cottage);
    await waitForSave(s=>s.ground.some(([x,z,k])=>x===-1 && z===2 && k==="cottage"),"build house without free sidewalk");
    await choose("edit","Edit","Gardener");
    await page.waitForTimeout(1150);
    await button("avatar","Feminine");
    await button("avatar","they/them");
    await button("avatar","Save gardener");
    await waitForSave(s=>s.look==="feminine" && s.pronouns==="they/them","independent gardener and pronouns");
    await choose("edit","Edit","Remove");
    await tap(world.mature_pine);
    await page.waitForTimeout(1150);
    await button("removal","Sell for");
    await waitForSave(s=>s.trees.length===0,"sell pine with quoted refund");
    await choose("ground","Ground","Land");
    let total=49;
    for(const edge of ["-4_0","4_0","0_-4","0_4"]) {
      await tap(world["edge_"+edge]);
      total++;
      await waitForSave(s=>s.ground.length===total,"expand beyond 7×7 at "+edge);
    }
    await page.close();
    page=await context.newPage();
    await open();
    const restored=await waitForSave(s=>s.ground.length===53 && s.finishes.length===2,"expanded decorated island after reopening");
    assert.equal(restored.look,"feminine");
    assert.equal(restored.pronouns,"they/them");
    assert.deepEqual(restored.upgrades,[[0,-2,2]]);
    assert.ok(restored.pots.some(p=>p[3]==="tulip") && restored.pots.some(p=>p[3]==="sunflower"));
    console.log("Passed mature migration, both new species, upgrading, finishes, selling, moving across old bounds, cottage, avatar, and reopen.");
    await require("./postcard-test.cjs")(page,choose,tap,fixture);
  } finally { await browser.close(); }
}
main().catch(err=>{console.error(err);process.exitCode=1;});
