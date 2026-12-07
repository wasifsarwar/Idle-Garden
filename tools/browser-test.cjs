// Exercise the exported game through the same touch controls a player uses.
const {chromium} = require("playwright");
const assert = require("node:assert/strict");
const {mobileFixture} = require("./mobile-fixture.cjs");
const {phone, openGame, waitForGame, installGuestGarden, waitForGarden, gardenControls, dragPot} = require("./browser-harness.cjs");
const testPostcard = require("./postcard-test.cjs");

async function checkWebExport(page) {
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
}

async function playStarterIsland(page, fixture) {
  const world = fixture.world;
  const {tap, button, choose} = gardenControls(page, fixture);
  await waitForGarden(page,s=>s.pots.length===1,"starter island");
  await page.waitForTimeout(3500);
  await tap(world.starter);
  const harvested=await waitForGarden(page,s=>s.harvests===1,"first harvest");
  await dragPot(page,world.starter,world.invalid_drop,{cancel:true});
  await dragPot(page,world.starter,world.bed);
  const moved=await waitForGarden(page,s=>s.goal_ready,"dragging the daisy beside a sidewalk");
  assert.deepEqual(moved.pots[0].slice(0,2),[1,1]);
  if (moved.harvests===harvested.harvests) {
    assert.equal(moved.pots[0][2],harvested.pots[0][2],"carrying a pot preserves its next bloom");
  }
  await button("reward","Claim $10");
  await waitForGarden(page,s=>s.goal_claimed,"path reward");
  await choose("ground","Ground","Land");
  await tap(world.shore_first);
  await waitForGarden(page,s=>s.ground.length===9,"first shore purchase");
  await tap(world.shore_next);
  await waitForGarden(page,s=>s.ground.length===10,"second shore with same selected tool");
  await button("active","Done");
  // The pot beside the path now earns the rest of the next bed's price automatically.
  await waitForGarden(page,s=>s.cash>=800,"gardener earnings for the next pot",{timeoutMs:110000});
  await choose("flowers","Flowers","Daisy");
  await tap(world.purchased);
  const before=await waitForGarden(page,s=>s.pots.length===2,"plant second pot");
  await page.reload();
  await waitForGame(page);
  const after=await waitForGarden(page,s=>s.pots.length===2 && s.goal_claimed,"reopened starter island");
  assert.deepEqual(after.ground,before.ground);
  console.log("Passed first harvest, long-press carrying, sticky shoreline purchases and local autosave.");
}

async function editMatureIsland(page, fixture) {
  const world = fixture.world;
  const {tap, button, choose} = gardenControls(page, fixture);
  await choose("edit","Edit","Inspect");
  await tap(world.mature_pansy);
  await page.waitForTimeout(1150);
  await button("inspection","Upgrade");
  await waitForGarden(page,s=>s.upgrades.some(([x,z,l])=>x===0 && z===-2 && l===2),"one upgraded pansy");
  await button("upgraded","Close");
  await choose("ground","Ground","Grass colors");
  await button("colors","Rose grass");
  await tap(world.mature_under_pansy);
  await tap(world.mature_under_pansy);
  await waitForGarden(page,s=>s.finishes.some(([x,z,t])=>x===0 && z===-2 && t==="grass_rose"),"rose grass under the upgraded pansy");
  await choose("ground","Ground","Paving finishes");
  await button("paving","Brick");
  await tap(world.mature_path);
  await tap(world.mature_path);
  await waitForGarden(page,s=>s.finishes.some(([x,z,t])=>x===2 && z===0 && t==="path_brick"),"brick sidewalk");
  await choose("mature_flowers","Flowers","Tulip");
  await tap(world.mature_empty);
  await waitForGarden(page,s=>s.pots.some(p=>p[3]==="tulip"),"plant newly unlocked tulip");
  await choose("mature_flowers","Flowers","Sunflower");
  await tap(world.mature_empty_two);
  await waitForGarden(page,s=>s.pots.some(p=>p[3]==="sunflower"),"plant level-five sunflower");
  await choose("mature_buildings","Buildings","Cottage");
  await tap(world.mature_cottage);
  await waitForGarden(page,s=>s.ground.some(([x,z,k])=>x===-1 && z===2 && k==="cottage"),"build house without free sidewalk");
  await choose("edit","Edit","Gardener");
  await page.waitForTimeout(1150);
  await button("avatar","Feminine");
  await button("avatar","they/them");
  await button("avatar","Save gardener");
  await waitForGarden(page,s=>s.look==="feminine" && s.pronouns==="they/them","independent gardener and pronouns");
  await choose("edit","Edit","Remove");
  await tap(world.mature_pine);
  await page.waitForTimeout(1150);
  await button("removal","Sell for");
  await waitForGarden(page,s=>s.trees.length===0,"sell pine with quoted refund");
  await choose("ground","Ground","Land");
  let total=49;
  for(const edge of ["-4_0","4_0","0_-4","0_4"]) {
    await tap(world["edge_"+edge]);
    total++;
    await waitForGarden(page,s=>s.ground.length===total,"expand beyond 7×7 at "+edge);
  }
}

async function verifyReopenedIsland(page, fixture) {
  const restored=await waitForGarden(page,s=>s.ground.length===53 && s.finishes.length===2,"expanded decorated island after reopening");
  assert.equal(restored.look,"feminine");
  assert.equal(restored.pronouns,"they/them");
  assert.deepEqual(restored.upgrades,[[0,-2,2]]);
  assert.ok(restored.pots.some(p=>p[3]==="tulip") && restored.pots.some(p=>p[3]==="sunflower"));
  console.log("Passed mature migration, both new species, upgrading, finishes, selling, moving across old bounds, cottage, avatar, and reopen.");
  await testPostcard(page,fixture);
}

async function main() {
  const fixture = mobileFixture();
  const url = process.argv[2] || "http://127.0.0.1:8000";
  const browser = await chromium.launch({channel:"chrome", args:["--enable-unsafe-swiftshader"]});
  try {
    const context = await browser.newContext(phone);
    const starter = await context.newPage();
    await openGame(starter, url);
    await checkWebExport(starter);
    await playStarterIsland(starter, fixture);
    await starter.close();

    // Install the old save before Godot opens its write lock.
    const mature = await context.newPage();
    await mature.route("**/__qa_profile__", route => route.fulfill({contentType:"text/html", body:"Fixture setup"}));
    await mature.goto(new URL("__qa_profile__", url).href);
    await installGuestGarden(mature, fixture.legacy);
    await openGame(mature, url);
    await waitForGarden(mature, garden => garden.version>=5 && garden.ground.length===49, "mature V2 island migration");
    await editMatureIsland(mature, fixture);
    await mature.close();

    const reopened = await context.newPage();
    await openGame(reopened, url);
    await verifyReopenedIsland(reopened, fixture);
  } finally {
    await browser.close();
  }
}
main().catch(error => { console.error(error); process.exitCode = 1; });
