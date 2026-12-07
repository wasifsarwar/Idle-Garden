// Exercise the hosted game's real UI with two isolated device profiles and disposable accounts.
const assert = require("node:assert/strict");
const {randomUUID} = require("node:crypto");
const {chromium} = require("playwright");
const {initializeApp, deleteApp} = require("firebase/app");
const {getAuth, createUserWithEmailAndPassword, deleteUser, connectAuthEmulator} = require("firebase/auth");
const {getFirestore, connectFirestoreEmulator, doc, getDoc, deleteDoc, setDoc, serverTimestamp, runTransaction} = require("firebase/firestore/lite");
const production = require("../cloud/firebase-config.json");
const url = new URL(process.argv[2] || "http://127.0.0.1:8000/?emulator=1");
const loopback = ["localhost", "127.0.0.1"].includes(url.hostname);
const emulator = loopback && url.searchParams.get("emulator") === "1";
if (loopback && !emulator) throw new Error("Local account tests require ?emulator=1 in the game URL.");
if (url.hostname === "[::1]") throw new Error("Use 127.0.0.1:8000/?emulator=1 for local account tests.");
const config = emulator ? {projectId:"demo-sprout-garden",apiKey:"demo-key",appId:"1:123:web:demo"} : production;
const controls=(process.env.GARDEN_MOBILE_FIXTURE || emulator) ? require("./mobile-fixture.cjs").mobileFixture()
  : {world:{starter:[231,454],bed:[220,419]},screens:{opening:{Save:[381,94]}}};
const {setTimeout: sleep} = require("node:timers/promises");
const {phone, openGame, waitForGame, until, readGarden, gardenControls, dragPot} = require("./browser-harness.cjs");

function createAccountFixture() {
  const app=initializeApp(config,randomUUID());
  const auth=getAuth(app), db=getFirestore(app);
  if(emulator) {
    connectAuthEmulator(auth,"http://127.0.0.1:9099",{disableWarnings:true});
    connectFirestoreEmulator(db,"127.0.0.1",8080);
  }
  return {app,auth,db,email:"garden-qa-"+randomUUID()+"@example.invalid",password:randomUUID()+randomUUID()};
}
async function device(browser) {
  const ctx=await browser.newContext(phone);
  const page=await ctx.newPage();
  page.on("pageerror",e=>console.error("Browser error:",e.message));
  await openGame(page,url.href);
  await until(()=>readGarden(page),g=>!!g,"starter garden");
  return {ctx,page};
}
async function menu(page) {
  await page.touchscreen.tap(...controls.screens.opening.Save);
  await page.locator("#account-dialog[open]").waitFor({timeout:12000});
}
async function memberReady(page,account) {
  await page.locator("#account-dialog[open] #account-member").waitFor({timeout:25000});
  await page.locator("#account-out:enabled").waitFor({timeout:25000});
  await until(()=>readGarden(page,account.auth.currentUser.uid),g=>!!g,"account garden on this device");
}
async function legacyLogin(page,account) {
  await page.locator("#account-legacy summary").click();
  await page.getByLabel("Account email",{exact:true}).fill(account.email);
  await page.getByLabel("Current password",{exact:true}).fill(account.password);
  await page.getByRole("button",{name:"Open my existing garden"}).click();
  await memberReady(page,account);
}
async function googleLogin(page,account,{link = false} = {}) {
  const [popup]=await Promise.all([page.waitForEvent("popup"),page.locator(link?"#account-link-google":"#account-google").click()]);
  if (!emulator) {
    await popup.waitForURL(/^https:\/\/accounts\.google\.com\//,{timeout:30000,waitUntil:"commit"});
    await popup.close();
    return;
  }
  await popup.waitForURL("**/emulator/auth/handler?**",{waitUntil:"domcontentloaded"});
  const add=popup.locator("#add-account-button").getByRole("button",{name:"Add new account"});
  await add.waitFor();

  const existing=popup.locator(".js-reuse-account").filter({hasText:account.email});
  if(await existing.count()) await existing.first().click();
  else {
    await add.click();
    await popup.locator("#email-input").fill(account.email);
    await popup.locator("#display-name-input").fill("Garden tester");
    await popup.locator("#sign-in").click();
  }
  await memberReady(page,account);
  await page.locator("#account-link-google").waitFor({state:"hidden",timeout:15000});
}
const emulatorMail="http://127.0.0.1:9099/emulator/v1/projects/demo-sprout-garden/oobCodes";
async function askForEmailLink(page,owner) {
  assert(emulator,"QA only requests actual sign-in mail in the local emulator");
  const inbox=async()=>(await (await fetch(emulatorMail)).json()).oobCodes || [];
  const before=new Set((await inbox()).map(code=>code.oobCode));
  await page.getByLabel("Email",{exact:true}).fill(owner.email);
  await page.locator("#account-send").click();
  await page.locator("#account-status").filter({hasText: "Check your inbox for your garden sign-in link."}).waitFor();
  const result=await until(inbox,rows=>rows.some(m=>m.email===owner.email && !before.has(m.oobCode)),"emulated sign-in email");
  return result.find(m=>m.email===owner.email && !before.has(m.oobCode)).oobLink;
}
async function harvest(page,uid,minimum) {
  // The starter flower ripens after three seconds initially, then every seven.
  await until(()=>readGarden(page,uid),g=>g && Math.floor(Date.now()/1000)>=g.pots[0][2],"starter flower is ripe");
  await page.touchscreen.tap(...controls.world.starter);
  return until(()=>readGarden(page,uid),g=>g?.harvests>=minimum,"ripe starter flower harvest");
}
async function matureProviderMigration(browser,account) {
  assert(emulator,"Legacy fixture seeding is restricted to the local emulator");
  const fixture=controls;
  const uid=account.auth.currentUser.uid, ref=doc(account.db,"gardens",uid);
  const stamp=Math.floor(Date.now()/1000);
  const awaySeconds=7200;
  const legacy={cash:fixture.legacy.cash,...fixture.legacy,time:stamp-awaySeconds};
  legacy.pots=legacy.pots.map(([x,y,,kind])=>[x,y,stamp+3600,kind]);
  const endpoint="http://127.0.0.1:8080/v1/projects/demo-sprout-garden/databases/(default)/documents/gardens/"+uid;
  const seeded=await fetch(endpoint,{method:"PATCH",headers:{Authorization:"Bearer owner","content-type":"application/json"},
    body:JSON.stringify({fields:{revision:{integerValue:"8"},snapshot:{stringValue:JSON.stringify(legacy)},
      mutation:{stringValue:randomUUID()},updatedAt:{timestampValue:new Date(1000*legacy.time).toISOString()}}})});
  assert.equal(seeded.status,200,"Seed pre-wallet v2 garden in local Firestore emulator");
  const deviceA=await device(browser), page=deviceA.page;
  const {tap, button, choose} = gardenControls(page, fixture);
  await menu(page);
  await legacyLogin(page,account);
  const migrated=await until(async()=>(await getDoc(ref)).data(),d=>d?.wallet?.legacyCash===legacy.cash,"migrating verified $300 cloud balance");
  assert.equal(migrated.wallet.origin,legacy.time,"wallet pinned to the V2 garden clock before play");
  const idleRate=legacy.pots.reduce((n,r)=>n+(r[3]==="pansy"?3:1),2*legacy.trees.length);
  const settled=await until(async()=>(await getDoc(ref)).data(),d=>d.wallet?.flow.idle>=idleRate*awaySeconds,
    "one legitimate away payout after migration");
  assert.equal(settled.wallet.cash,legacy.cash+settled.wallet.flow.idle);
  assert.equal(settled.wallet.away,1);
  await googleLogin(page,account,{link:true});
  await page.locator("#account-close").click();
  await choose("edit","Edit","Move");
  await tap(fixture.world.mature_home);
  await tap(fixture.world.mature_empty);
  await until(()=>readGarden(page,uid),g=>g?.ground.some(([x,y,k])=>x===1 && y===2 && k==="home"),"moving the original house");
  await choose("edit","Edit","Inspect");
  await tap(fixture.world.mature_pansy);
  await sleep(1150);
  await button("inspection","Upgrade");
  await until(()=>readGarden(page,uid),g=>g?.upgrades.some(([x,y,l])=>x===0 && y===-2 && l===2),"migrated pansy upgraded");
  await button("upgraded","Close");
  await choose("ground","Ground","Grass colors");
  await button("colors","Rose grass");
  await tap(fixture.world.mature_under_pansy);
  await tap(fixture.world.mature_under_pansy);
  await until(()=>readGarden(page,uid),g=>g?.finishes.some(([x,y,t])=>x===0 && y===-2 && t==="grass_rose"),"migrated pansy tile repainted");
  await choose("mature_flowers","Flowers","Seed packets");
  await button("Seed packets","Lavender");
  await tap(fixture.world.mature_empty_two);
  await until(()=>readGarden(page,uid),g=>g?.seeds?.some(([x,y,seed])=>x===2 && y===2 && seed==="lavender"),"planted lavender");
  await choose("mature_buildings","Buildings","Decor");
  await button("Decor","Cedar bench");
  await tap(fixture.world.mature_cottage);
  await tap(fixture.world.mature_cottage);
  await until(()=>readGarden(page,uid),g=>g?.decor?.some(([x,y,item])=>x===-1 && y===2 && item==="bench"),"placed the cedar bench");
  await choose("ground","Ground","Land");
  await tap(fixture.world["edge_-4_0"]);
  const complete=g=>g?.cash>10000 && g?.ground?.length===50 && g.ground.some(([x,y,t])=>x===1 && y===2 && t==="home")
    && g.ground.some(([x,y])=>x===-4 && y===0) && g.finishes.some(([x,y,t])=>x===0 && y===-2 && t==="grass_rose")
    && g.upgrades.some(([x,y,l])=>x===0 && y===-2 && l===2)
    && g.seeds?.some(([x,y,seed])=>x===2 && y===2 && seed==="lavender")
    && g.decor?.some(([x,y,item])=>x===-1 && y===2 && item==="bench");
  const checkpoint=await until(async()=>JSON.parse((await getDoc(ref)).data().snapshot),complete,"expanded and decorated account synced");
  console.log("The updated cloud garden preserved two hours of away earnings, its lavender and its bench.");
  await deviceA.ctx.close();
  async function restored(page) {
    const data=await until(()=>readGarden(page,uid),complete,"restoring the same mature layout and high balance");
    for(const key of ["ground","finishes","upgrades","trees","seeds","decor"]) assert.deepEqual(data[key],checkpoint[key]);
    assert.deepEqual(data.pots.map(([x,y,,kind])=>[x,y,kind]),checkpoint.pots.map(([x,y,,kind])=>[x,y,kind]));
  }
  const googleDevice=await device(browser); await menu(googleDevice.page);
  await googleLogin(googleDevice.page,account); await restored(googleDevice.page);
  await googleDevice.page.locator("#account-out").click();
  await googleDevice.page.locator("#account-form").waitFor();
  const link=await askForEmailLink(googleDevice.page,account); await googleDevice.ctx.close();
  const mailDevice=await browser.newContext(phone);
  const mailTab=await mailDevice.newPage(); await mailTab.goto(link);
  await mailTab.locator("#account-confirm-email").fill(account.email);
  await mailTab.locator("#account-confirm button").click();
  await waitForGame(mailTab);
  await restored(mailTab);
  await mailDevice.close();
  console.log("Mature V2 cloud island and $300 opening migrated. Both providers restored its moved house, upgraded pansy, painted lawn, expanded shore and uncapped legacy balance.");
}
async function waitForEmailHandoff(callback) {
  try {
    await callback.locator("#message").filter({hasText: "Signed in. Return to the tab"}).waitFor({timeout: 25000});
  } catch (error) {
    // The URL query contains a one-time credential. Only report the route and UI state.
    const state = await callback.evaluate(async () => {
      const locks = await navigator.locks?.query();
      return {
        route: location.origin + location.pathname,
        splash: document.querySelector("#message")?.textContent,
        confirmOpen: Boolean(document.querySelector("#account-dialog[open] #account-confirm:not([hidden])")),
        notice: document.querySelector("#account-status")?.textContent,
        gardenLocked: locks?.held.some(lock => lock.name === "sprout-isle-active-v1")
      };
    });
    throw new Error("Email sign-in did not return to the active garden: " + JSON.stringify(state), {cause: error});
  }
}

// Complete one email link in the active browser, reject its replay, then sign in on a new device.
async function signInWithEmailLinks(browser, owner, second) {
  const uid = owner.auth.currentUser.uid;
  const link=await askForEmailLink(second.page,owner);
  // Open the actual emulator action handler. The original tab still holds the single-tab game lock.
  const callback=await second.ctx.newPage();
  await callback.goto(link);
  await waitForEmailHandoff(callback);
  await second.page.locator("#account-member").waitFor({timeout:18000});
  await until(() => readGarden(second.page, uid), garden => garden?.harvests >= 2, "active tab restored the email-link account");
  await callback.close();
  console.log("Same-device email link returned to the active game tab.");
  const fresh=await browser.newContext();
  const replay=await fresh.newPage();
  await replay.goto(link);
  await replay.locator("#account-confirm-email").fill(owner.email);
  await replay.locator("#account-confirm button").click();
  await until(()=>replay.locator("#account-status").innerText(),s=>s.includes("expired"),"reused link rejected");
  await fresh.close();
  const requestor=await device(browser);
  await menu(requestor.page);
  const otherLink=await askForEmailLink(requestor.page,owner);
  await requestor.ctx.close();
  const freshDevice=await browser.newContext(phone);
  const mobile=await freshDevice.newPage();
  await mobile.goto(otherLink);
  await mobile.locator("#account-confirm-email").fill(owner.email);
  await mobile.locator("#account-confirm button").click();
  await waitForGame(mobile);
  await until(()=>readGarden(mobile,uid),g=>g?.harvests>=2,"email link restored same UID on a new device");
  console.log("Google and email-link sign-in opened the original account, across devices and a second tab; replay was rejected.");
  await second.ctx.close();
  return mobile;
}

async function verifyOfflineConflict(mobile, owner, ref) {
  const uid = owner.auth.currentUser.uid;
  // One phone moves an object offline while a signed-in session edits its own avatar.
  await mobile.context().setOffline(true);
  await dragPot(mobile,controls.world.starter,controls.world.bed);
  await until(()=>readGarden(mobile,uid),g=>g?.goal_ready,"offline pot move saved on-device");
  const {makeGardenCheckpoint}=await import("../cloud/economy.js");
  const editAvatar=changes=>runTransaction(owner.db,async tx=>{
    const old=(await tx.get(ref)).data(), snapshot={...JSON.parse(old.snapshot),...changes};
    tx.set(ref,makeGardenCheckpoint(old,JSON.stringify(snapshot),randomUUID(),serverTimestamp()));
  });
  await editAvatar({look:"feminine"});
  await menu(mobile);
  await mobile.context().setOffline(false);
  await mobile.locator("#account-conflict").waitFor({timeout:90000});
  // The other session saves again while the player reads the prompt, so the choice meets a newer revision.
  await editAvatar({pronouns:"she/her"});
  assert.equal(JSON.parse((await getDoc(ref)).data().snapshot).goal_ready,false);
  await mobile.locator("#account-local").click();
  try {
    await until(async()=>JSON.parse((await getDoc(ref)).data().snapshot),g=>g.goal_ready,"explicit device layout synced");
  } catch (error) {
    const cloud = (await getDoc(ref)).data();
    const state = {
      notice: await mobile.locator("#account-status").innerText().catch(() => null),
      conflictOpen: await mobile.locator("#account-conflict").isVisible().catch(() => null),
      cloudRevision: cloud.revision,
      cloudMutation: cloud.mutation,
      device: await readGarden(mobile, uid).then(g => g && {goal_ready: g.goal_ready, time: g.time, cash: g.cash}).catch(() => null)
    };
    throw new Error("Keeping the device layout did not reach the cloud: " + JSON.stringify(state), {cause: error});
  }
  console.log("Offline edits remained on the phone until the player resolved the cross-device conflict, and the choice survived a newer cloud save.");
}

async function playAccountSessions(browser, owner, other) {
  const {user}=await createUserWithEmailAndPassword(owner.auth,owner.email,owner.password);
  const ref=doc(owner.db,"gardens",user.uid);
  const first=await device(browser);
  await harvest(first.page,"",1);
  await menu(first.page);
  await legacyLogin(first.page,owner);
  const checkpoint=await until(async()=>(await getDoc(ref)).data(),d=>d && JSON.parse(d.snapshot).harvests===1,"first automatic Firestore checkpoint");
  assert(Number.isSafeInteger(checkpoint.revision) && checkpoint.revision>=1,"Guest garden has an acknowledged cloud revision");
  assert.equal((await until(()=>readGarden(first.page,user.uid),g=>g?.harvests===1,"first account garden")).harvests,1);
  console.log("The new account opened with its guest layout and saved it in Firestore.");
  const stranger=(await createUserWithEmailAndPassword(other.auth,other.email,other.password)).user;
  assert.notEqual(stranger.uid, user.uid, "Owner and stranger have distinct accounts");
  assert.equal(other.auth.currentUser?.uid, stranger.uid);
  assert.equal((await getDoc(doc(other.db,"gardens",stranger.uid))).exists(),false);
  const foreign=doc(other.db,"gardens",user.uid);
  await assert.rejects(getDoc(foreign),e=>e.code==="permission-denied");
  await assert.rejects(setDoc(foreign,{...checkpoint,revision:checkpoint.revision+1,mutation:randomUUID(),updatedAt:serverTimestamp()}),e=>e.code==="permission-denied");
  console.log("Account isolation passed. Firestore denied the stranger both read and write access.");
  if(emulator) {
    await googleLogin(first.page,owner,{link:true});
    await user.reload();
    assert(user.providerData.some(p=>p.providerId==="google.com"));
    console.log("Google linked to the existing password account without changing its UID.");
  }
  await first.ctx.close();
  const second=await device(browser);
  assert.equal((await readGarden(second.page)).harvests,0);
  await menu(second.page);
  // A real provider launches on production. The emulator exercises selection/consent with an independent profile.
  await googleLogin(second.page,owner);
  if(!emulator) await legacyLogin(second.page,owner);
  await until(()=>readGarden(second.page,user.uid),g=>g?.harvests===1,"same UID garden on a second device");
  console.log("Fresh device restored the linked garden.");
  await second.page.locator("#account-close").click();
  await harvest(second.page,user.uid,2);
  await until(async()=>(await getDoc(ref)).data(),d=>d && JSON.parse(d.snapshot).harvests>=2,"automatic account checkpoint",95000);
  await second.page.reload();
  await waitForGame(second.page);
  await menu(second.page);
  await second.page.locator("#account-member").waitFor();
  await until(()=>second.page.locator("#account-status").innerText(),s=>s.includes(owner.email) && !/Opening|Connecting/.test(s),"persistent session");
  await second.page.locator("#account-out").click();
  await second.page.locator("#account-form").waitFor();
  await until(()=>readGarden(second.page),g=>g && g.harvests===0,"original guest after sign-out");
  if (!emulator) {
    const third=await device(browser);
    await menu(third.page);
    await legacyLogin(third.page,owner);
    await until(()=>readGarden(third.page,user.uid),g=>g?.harvests>=2,"fresh production browser restored automatic save");
    console.log("Hosted Google provider opened, and the legacy migration flow restored the saved account on a fresh browser.");
  }
  console.log("Private saves, guest isolation, persistent sessions and cross-device automatic persistence passed.");
  return second;
}

async function prepareEmailDevice(browser, owner) {
  // Recreate the signed-out phone independently, using the same player controls
  // and the owner's normal Firestore permissions. The full run reuses its session.
  const deviceProfile = await device(browser);
  const page = deviceProfile.page;
  await harvest(page, "", 1);
  await harvest(page, "", 2);
  await menu(page);
  await legacyLogin(page, owner);
  const ref = doc(owner.db, "gardens", owner.auth.currentUser.uid);
  await until(async () => (await getDoc(ref)).data(),
    record => record && JSON.parse(record.snapshot).harvests >= 2, "seeded guest progress synced");
  await googleLogin(page, owner, {link: true});
  await page.locator("#account-out").click();
  await page.locator("#account-form").waitFor();
  return deviceProfile;
}

async function checkEmailAndOfflineSave(browser, owner, deviceProfile) {
  const mobile = await signInWithEmailLinks(browser, owner, deviceProfile);
  try {
    await verifyOfflineConflict(mobile, owner, doc(owner.db, "gardens", owner.auth.currentUser.uid));
  } finally {
    await mobile.context().close();
  }
}

async function removeFixture(account, ownsGarden) {
  try {
    const user = account.auth.currentUser;
    if (user) {
      if (ownsGarden) await deleteDoc(doc(account.db, "gardens", user.uid));
      await deleteUser(user);
    }
  } finally {
    await deleteApp(account.app);
  }
}

async function withAccountFixtures(browser, {testIsolation = false}, play) {
  const owner = createAccountFixture();
  const stranger = testIsolation ? createAccountFixture() : null;
  try {
    await play(owner, stranger);
  } finally {
    try {
      // Stop open tabs and their autosaves before deleting the disposable records.
      await Promise.all(browser.contexts().map(context => context.close()));
    } finally {
      const cleanup = [removeFixture(owner, true)];
      if (stranger) cleanup.push(removeFixture(stranger, emulator));
      const results = await Promise.allSettled(cleanup);
      for (const result of results) if (result.status === "rejected") throw result.reason;
    }
  }
}

async function main() {
  const scenario = process.argv[3] || "all";
  assert.ok(["all", "sessions", "email", "migration"].includes(scenario), "Unknown account scenario: " + scenario);
  if (!emulator) assert.ok(["all", "sessions"].includes(scenario), "Email and migration fixtures require the emulator");
  const browser = await chromium.launch({channel: "chrome", args: ["--enable-unsafe-swiftshader"]});
  try {
    if (scenario === "all" || scenario === "sessions") {
      await withAccountFixtures(browser, {testIsolation: true}, async (owner, stranger) => {
        const second = await playAccountSessions(browser, owner, stranger);
        if (emulator && scenario === "all") await checkEmailAndOfflineSave(browser, owner, second);
      });
    }
    if (scenario === "email") {
      await withAccountFixtures(browser, {}, async owner => {
        await createUserWithEmailAndPassword(owner.auth, owner.email, owner.password);
        const second = await prepareEmailDevice(browser, owner);
        await checkEmailAndOfflineSave(browser, owner, second);
      });
    }
    if (emulator && (scenario === "all" || scenario === "migration")) {
      await withAccountFixtures(browser, {}, async legacy => {
        await createUserWithEmailAndPassword(legacy.auth, legacy.email, legacy.password);
        await matureProviderMigration(browser, legacy);
      });
    }
  } finally {
    await browser.close();
  }
}
main().catch(e=>{console.error(e.stack || e.message);process.exitCode=1;});
