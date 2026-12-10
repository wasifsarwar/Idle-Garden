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
  await waitForGarden(page, g => Math.floor(Date.now() / 1000) >= g.pots[0][2], "starter daisy is ripe");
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

async function plantFlowerbeds(page, fixture) {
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
}

async function landscapeIsland(page, fixture) {
  const world = fixture.world;
  const {tap, button, choose} = gardenControls(page, fixture);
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
  const unsold=await waitForGarden(page,s=>s.trees.length===0,"sell pine with quoted refund");
  // Real touches select two daisies, then the selection bar and sheets sell exactly those pots.
  // The recorded sheet shows both still growing, which keeps its buttons where the fixture measured them.
  const growing=unsold.pots.filter(([x,z,bloom])=>x===3 && Math.abs(z)===1 && bloom>Date.now()/1000+60);
  assert.equal(growing.length,2,"both daisies to sell are still growing");
  await choose("edit","Edit","Select pots");
  await tap(world.select_0);
  await tap(world.select_1);
  await page.waitForTimeout(1150);
  await button("selection","Actions");
  await page.waitForTimeout(1150);
  await button("batch","Sell 2");
  await page.waitForTimeout(1150);
  await button("batch_sale","Sell 2 for $8");
  const sold=await waitForGarden(page,s=>s.pots.length===unsold.pots.length-2,"sell two selected pots together");
  assert.deepEqual(
    unsold.pots.map(([x,z])=>x+","+z).filter(cell=>cell!=="3,1" && cell!=="3,-1").sort(),
    sold.pots.map(([x,z])=>x+","+z).sort(),
    "the sale removes only the selected pots"
  );
  await button("select_empty","Done");
  await choose("ground","Ground","Land");
  let total=49;
  for(const edge of ["-4_0","0_-4","0_4"]) {
    await tap(world["edge_"+edge]);
    total++;
    await waitForGarden(page,s=>s.ground.length===total,"expand beyond 7×7 at "+edge);
  }
  const tile=(x,z,kind)=>s=>s.ground.some(([gx,gz,k])=>gx===x && gz===z && k===kind);
  await choose("ground","Ground","Bridge");
  await tap(world.bridge_first);
  await waitForGarden(page,tile(4,0,"bridge"),"bridge from the end of the sidewalk");
  await tap(world.bridge_next);
  await waitForGarden(page,tile(5,0,"bridge"),"second bridge with the same selected tool");
  await choose("ground","Ground","Land");
  await tap(world.islet_land);
  await waitForGarden(page,tile(6,0,"grass"),"islet land beyond the bridges");
  await choose("mature_flowers","Flowers","Daisy");
  await tap(world.islet_pot);
  const islet=s=>s.pots.find(([x,z])=>x===6 && z===0);
  const ripe=islet(await waitForGarden(page,islet,"daisy on the islet"))[2];
  await waitForGarden(page,s=>islet(s)?.[2]>ripe,"gardener crosses the bridge to harvest the islet daisy",{timeoutMs:60000});
}

function verifyFlowerbeds(garden) {
  assert.deepEqual(garden.upgrades, [[0, -2, 2]]);
  assert.ok(garden.finishes.some(([x, y, finish]) => x === 0 && y === -2 && finish === "grass_rose"));
  assert.ok(garden.finishes.some(([x, y, finish]) => x === 2 && y === 0 && finish === "path_brick"));
  for (const species of ["tulip", "sunflower"]) {
    assert.ok(garden.pots.some(pot => pot[3] === species), "Restored " + species);
  }
}

async function runScenario(browser, name, fixture, url) {
  const context = await browser.newContext(phone);
  try {
    const page = await context.newPage();
    await openGame(page, url);
    if (name === "starter") {
      await checkWebExport(page);
      await playStarterIsland(page, fixture);
      return;
    }

    // Let the game create its save slots, then close it before installing the starting garden.
    await waitForGarden(page, garden => garden.pots.length === 1, "initial guest slot");
    await page.route("**/__qa_profile__", route => route.fulfill({contentType: "text/html", body: "Fixture setup"}));
    await page.goto(new URL("__qa_profile__", url).href);
    const planting = name === "flowerbeds";
    await installGuestGarden(page, planting ? fixture.legacy : fixture.planted);
    await openGame(page, url);
    await waitForGarden(page, g => g.version >= 5 && g.ground.length === 49, "populated island");
    if (planting) await plantFlowerbeds(page, fixture);
    else await landscapeIsland(page, fixture);

    await page.close();
    const reopened = await context.newPage();
    await openGame(reopened, url);
    const size = planting ? 49 : 55;
    const saved = await waitForGarden(reopened, g => g.ground.length === size && g.finishes.length === 2, "reopened island");
    verifyFlowerbeds(saved);
    if (!planting) {
      assert.equal(saved.look, "feminine");
      assert.equal(saved.pronouns, "they/them");
      assert.ok(saved.ground.some(([x, y, kind]) => x === -1 && y === 2 && kind === "cottage"));
      assert.equal(saved.trees.length, 0);
      for (const bridge of [4, 5]) {
        assert.ok(saved.ground.some(([x, y, kind]) => x === bridge && y === 0 && kind === "bridge"), "Restored the bridge at " + bridge + ",0");
      }
      assert.ok(saved.pots.some(([x, y]) => x === 6 && y === 0), "Restored the islet daisy");
      await testPostcard(reopened, fixture);
    }
    console.log("Passed", name, "and preserved the island after reopening.");
  } finally {
    await context.close();
  }
}

async function main() {
  const url = process.argv[2] || "http://127.0.0.1:8000";
  const scenarios = ["starter", "flowerbeds", "landscaping"];
  const selected = process.argv[3] ? [process.argv[3]] : scenarios;
  for (const name of selected) assert.ok(scenarios.includes(name), "Unknown garden scenario: " + name);
  const fixture = mobileFixture();
  const browser = await chromium.launch({channel: "chrome", args: ["--enable-unsafe-swiftshader"]});
  try {
    for (const name of selected) await runScenario(browser, name, fixture, url);
  } finally {
    await browser.close();
  }
}
main().catch(error => { console.error(error); process.exitCode = 1; });
