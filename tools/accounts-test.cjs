// Exercise the hosted game's real UI with two isolated device profiles and disposable accounts.
const assert = require("node:assert/strict");
const {randomUUID} = require("node:crypto");
const {chromium} = require("playwright");
const {initializeApp, deleteApp} = require("firebase/app");
const {getAuth, createUserWithEmailAndPassword, deleteUser, connectAuthEmulator} = require("firebase/auth");
const {getFirestore, connectFirestoreEmulator, doc, getDoc, deleteDoc, setDoc, serverTimestamp, runTransaction} = require("firebase/firestore/lite");
const production = require("../cloud/firebase-config.json");
const url = new URL(process.argv[2] || "http://127.0.0.1:8000");
const emulator = ["localhost","127.0.0.1"].includes(url.hostname) && url.searchParams.get("emulator") === "1";
const config = emulator ? {projectId:"demo-sprout-garden",apiKey:"demo-key",appId:"1:123:web:demo"} : production;
const controls=(process.env.GARDEN_MOBILE_FIXTURE || emulator) ? require("./mobile-fixture.cjs").mobileFixture()
  : {world:{starter:[231,454],bed:[220,419]},screens:{opening:{Save:[381,94]}}};
const sleep = ms => new Promise(resolve=>setTimeout(resolve,ms));
async function until(read, accepts, label, maxMs=35000) {
  const end=Date.now()+maxMs;
  while(Date.now()<end) {
    const value=await read();
    if(accepts(value)) return value;
    await sleep(450);
  }
  throw new Error("Timed out waiting for " + label);
}
function fixture() {
  const app=initializeApp(config,randomUUID());
  const auth=getAuth(app), db=getFirestore(app);
  if(emulator) {
    connectAuthEmulator(auth,"http://127.0.0.1:9099",{disableWarnings:true});
    connectFirestoreEmulator(db,"127.0.0.1",8080);
  }
  return {app,auth,db,email:"garden-qa-"+randomUUID()+"@example.invalid",password:randomUUID()+randomUUID()};
}
async function disk(page,uid="") {
  return page.evaluate(async uid=>{
    for(const {name} of await indexedDB.databases()) {
      const idb=await new Promise((ok,fail)=>{const r=indexedDB.open(name); r.onsuccess=()=>ok(r.result);r.onerror=()=>fail(r.error);});
      if(!idb.objectStoreNames.contains("FILE_DATA")) {idb.close();continue;}
      const store=idb.transaction("FILE_DATA").objectStore("FILE_DATA");
      const files=await new Promise((ok,fail)=>{
        const files=[], r=store.openCursor(); r.onerror=()=>fail(r.error);
        r.onsuccess=()=>{
          const cursor=r.result;
          if(!cursor) return ok(files);
          const key=String(cursor.key);
          if(/sprout-idle-garden-[01]\.json$/.test(key) && (uid ? key.includes("/account-"+uid+"/") : !key.includes("/account-"))) {
            const row=JSON.parse(new TextDecoder().decode(cursor.value.contents));
            files.push(row);
          }
          cursor.continue();
        };
      });
      idb.close();
      if(files.length) return JSON.parse(files.sort((a,b)=>b.revision-a.revision)[0].garden);
    }
    return null;
  },uid);
}
async function device(browser) {
  const ctx=await browser.newContext({viewport:{width:420,height:760},hasTouch:true,deviceScaleFactor:1});
  const page=await ctx.newPage();
  page.on("pageerror",e=>console.error("Browser error:",e.message));
  await page.goto(url.href);
  await page.locator("#splash").waitFor({state:"hidden",timeout:90000});
  await until(()=>disk(page),g=>!!g,"starter garden");
  return {ctx,page};
}
async function menu(page) {
  await page.touchscreen.tap(...controls.screens.opening.Save);
  await page.locator("#account-dialog[open]").waitFor({timeout:12000});
}
async function memberReady(page,account) {
  await page.locator("#account-dialog[open] #account-member").waitFor({timeout:25000});
  await page.locator("#account-out:enabled").waitFor({timeout:25000});
  await until(()=>disk(page,account.auth.currentUser.uid),g=>!!g,"account garden on this device");
}
async function legacyLogin(page,account) {
  await page.locator("#account-legacy summary").click();
  await page.getByLabel("Account email",{exact:true}).fill(account.email);
  await page.getByLabel("Current password",{exact:true}).fill(account.password);
  await page.getByRole("button",{name:"Open my existing garden"}).click();
  await memberReady(page,account);
}
async function googleLogin(page,account,link=false) {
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
  const result=await until(inbox,rows=>rows.some(m=>m.email===owner.email && !before.has(m.oobCode)),"emulated sign-in email");
  return result.find(m=>m.email===owner.email && !before.has(m.oobCode)).oobLink;
}
async function harvest(page,uid,minimum) {
  // The starter flower ripens after three seconds initially, then every seven.
  await until(()=>disk(page,uid),g=>g && Math.floor(Date.now()/1000)>=g.pots[0][2],"starter flower is ripe");
  await page.touchscreen.tap(...controls.world.starter);
  return until(()=>disk(page,uid),g=>g?.harvests>=minimum,"ripe starter flower harvest");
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
  const tap=async point=>{
    await page.touchscreen.tap(...point);
    await page.evaluate(()=>new Promise(done=>requestAnimationFrame(()=>requestAnimationFrame(done))));
  };
  const button=async(screen,label)=>{
    const list=fixture.screens[screen];
    const name=Object.keys(list).find(k=>k===label || k.startsWith(label+" "));
    assert(name,"Missing fixture button "+label); await tap(list[name]);
  };
  const choose=async(screen,category,option)=>{await button("opening",category);await button(screen,option);};
  await menu(page);
  await legacyLogin(page,account);
  const migrated=await until(async()=>(await getDoc(ref)).data(),d=>d.wallet && d.wallet.legacyCash===legacy.cash,"migrating verified $300 cloud balance");
  assert.equal(migrated.wallet.origin,legacy.time,"wallet pinned to the V2 garden clock before play");
  const idleRate=legacy.pots.reduce((n,r)=>n+(r[3]==="pansy"?3:1),2*legacy.trees.length);
  const settled=await until(async()=>(await getDoc(ref)).data(),d=>d.wallet?.flow.idle>=idleRate*awaySeconds,
    "one legitimate away payout after migration");
  assert.equal(settled.wallet.cash,legacy.cash+settled.wallet.flow.idle);
  assert.equal(settled.wallet.away,1);
  await googleLogin(page,account,true);
  await page.locator("#account-close").click();
  await choose("edit","Edit","Move");
  await tap(fixture.world.mature_home);
  await tap(fixture.world.mature_empty);
  await until(()=>disk(page,uid),g=>g?.ground.some(([x,y,k])=>x===1 && y===2 && k==="home"),"moving the original house");
  await choose("edit","Edit","Inspect");
  await tap(fixture.world.mature_pansy);
  await sleep(1150);
  await button("inspection","Upgrade");
  await until(()=>disk(page,uid),g=>g?.upgrades.some(([x,y,l])=>x===0 && y===-2 && l===2),"migrated pansy upgraded");
  await button("upgraded","Close");
  await choose("ground","Ground","Grass colors");
  await button("colors","Rose grass");
  await tap(fixture.world.mature_under_pansy);
  await tap(fixture.world.mature_under_pansy);
  await until(()=>disk(page,uid),g=>g?.finishes.some(([x,y,t])=>x===0 && y===-2 && t==="grass_rose"),"migrated pansy tile repainted");
  await choose("mature_flowers","Flowers","Seed packets");
  await button("Seed packets","Lavender");
  await tap(fixture.world.mature_empty_two);
  await until(()=>disk(page,uid),g=>g?.seeds?.some(([x,y,seed])=>x===2 && y===2 && seed==="lavender"),"planted lavender");
  await choose("mature_buildings","Buildings","Decor");
  await button("Decor","Cedar bench");
  await tap(fixture.world.mature_cottage);
  await tap(fixture.world.mature_cottage);
  await until(()=>disk(page,uid),g=>g?.decor?.some(([x,y,item])=>x===-1 && y===2 && item==="bench"),"placed the cedar bench");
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
    const data=await until(()=>disk(page,uid),complete,"restoring the same mature layout and high balance");
    for(const key of ["ground","finishes","upgrades","trees","seeds","decor"]) assert.deepEqual(data[key],checkpoint[key]);
    assert.deepEqual(data.pots.map(([x,y,,kind])=>[x,y,kind]),checkpoint.pots.map(([x,y,,kind])=>[x,y,kind]));
  }
  const googleDevice=await device(browser); await menu(googleDevice.page);
  await googleLogin(googleDevice.page,account); await restored(googleDevice.page);
  await googleDevice.page.locator("#account-out").click();
  await googleDevice.page.locator("#account-form").waitFor();
  const link=await askForEmailLink(googleDevice.page,account); await googleDevice.ctx.close();
  const mailDevice=await browser.newContext({viewport:{width:420,height:760},hasTouch:true});
  const mailTab=await mailDevice.newPage(); await mailTab.goto(link);
  await mailTab.locator("#account-confirm-email").fill(account.email);
  await mailTab.locator("#account-confirm button").click();
  await mailTab.locator("#splash").waitFor({state:"hidden",timeout:90000});
  await restored(mailTab);
  await mailDevice.close();
  console.log("Mature V2 cloud island and $300 opening migrated. Both providers restored its moved house, upgraded pansy, painted lawn, expanded shore and uncapped legacy balance.");
}
async function main() {
  const browser=await chromium.launch({channel:"chrome",args:["--enable-unsafe-swiftshader"]});
  const owner=fixture(),other=fixture();
  try {
    const {user}=await createUserWithEmailAndPassword(owner.auth,owner.email,owner.password);
    const ref=doc(owner.db,"gardens",user.uid);
    const first=await device(browser);
    await harvest(first.page,"",1);
    await menu(first.page);
    await legacyLogin(first.page,owner);
    const checkpoint=await until(async()=>(await getDoc(ref)).data(),d=>d && JSON.parse(d.snapshot).harvests===1,"first automatic Firestore checkpoint");
    assert(Number.isSafeInteger(checkpoint.revision) && checkpoint.revision>=1,"Guest garden has an acknowledged cloud revision");
    assert.equal((await until(()=>disk(first.page,user.uid),g=>g?.harvests===1,"first account garden")).harvests,1);
    console.log("The new account opened with its guest layout and saved it in Firestore.");
    const stranger=(await createUserWithEmailAndPassword(other.auth,other.email,other.password)).user;
    assert.equal((await getDoc(doc(other.db,"gardens",stranger.uid))).exists(),false);
    const foreign=doc(other.db,"gardens",user.uid);
    await assert.rejects(getDoc(foreign),e=>e.code==="permission-denied");
    await assert.rejects(setDoc(foreign,{...checkpoint,revision:checkpoint.revision+1,mutation:randomUUID(),updatedAt:serverTimestamp()}),e=>e.code==="permission-denied");
    if(emulator) {
      await googleLogin(first.page,owner,true);
      await user.reload();
      assert(user.providerData.some(p=>p.providerId==="google.com"));
      console.log("Google linked to the existing password account without changing its UID.");
    }
    await first.ctx.close();
    const second=await device(browser);
    assert.equal((await disk(second.page)).harvests,0);
    await menu(second.page);
    // A real provider launches on production. The emulator exercises selection/consent with an independent profile.
    await googleLogin(second.page,owner);
    if(!emulator) await legacyLogin(second.page,owner);
    await until(()=>disk(second.page,user.uid),g=>g?.harvests===1,"same UID garden on a second device");
    console.log("Fresh device restored the linked garden.");
    await second.page.locator("#account-close").click();
    await harvest(second.page,user.uid,2);
    await until(async()=>(await getDoc(ref)).data(),d=>d && JSON.parse(d.snapshot).harvests>=2,"automatic account checkpoint",95000);
    await second.page.reload();
    await second.page.locator("#splash").waitFor({state:"hidden",timeout:90000});
    await menu(second.page);
    await second.page.locator("#account-member").waitFor();
    await until(()=>second.page.locator("#account-status").innerText(),s=>s.includes(owner.email) && !/Opening|Connecting/.test(s),"persistent session");
    await second.page.locator("#account-out").click();
    await second.page.locator("#account-form").waitFor();
    await until(()=>disk(second.page),g=>g && g.harvests===0,"original guest after sign-out");
    if(emulator) {
      const link=await askForEmailLink(second.page,owner);
      // Open the actual emulator action handler. The original tab still holds the single-tab game lock.
      const callback=await second.ctx.newPage();
      await callback.goto(link);
      await callback.getByText("Signed in. Return to the tab",{exact:false}).waitFor({timeout:25000});
      await second.page.locator("#account-member").waitFor({timeout:18000});
      assert((await disk(second.page,user.uid)).harvests>=2);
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
      const freshDevice=await browser.newContext({viewport:{width:420,height:760},hasTouch:true});
      const mobile=await freshDevice.newPage();
      await mobile.goto(otherLink);
      await mobile.locator("#account-confirm-email").fill(owner.email);
      await mobile.locator("#account-confirm button").click();
      await mobile.locator("#splash").waitFor({state:"hidden",timeout:90000});
      await until(()=>disk(mobile,user.uid),g=>g?.harvests>=2,"email link restored same UID on a new device");
      console.log("Google and email-link sign-in opened the original account, across devices and a second tab; replay was rejected.");
      await second.ctx.close();
      // One phone moves an object offline while a signed-in session edits its own avatar.
      await freshDevice.setOffline(true);
      // Exercise the same physical touch sequence as a phone, including Godot's long-press threshold.
      const touchSession=await freshDevice.newCDPSession(mobile);
      const touch=(type,point)=>touchSession.send("Input.dispatchTouchEvent",{
        type,touchPoints:point ? [{x:point[0],y:point[1],id:0}] : []
      });
      try {
        await touch("touchStart",controls.world.starter);
        await sleep(650);
        await touch("touchMove",controls.world.bed);
        await sleep(100);
        await touch("touchEnd");
      } finally {await touchSession.detach();}
      await until(()=>disk(mobile,user.uid),g=>g?.goal_ready,"offline pot move saved on-device");
      const {makeGardenCheckpoint}=await import("../cloud/economy.js");
      await runTransaction(owner.db,async tx=>{
        const old=(await tx.get(ref)).data(), snapshot=JSON.parse(old.snapshot);
        snapshot.look="feminine";
        tx.set(ref,makeGardenCheckpoint(old,JSON.stringify(snapshot),randomUUID(),serverTimestamp()));
      });
      await menu(mobile);
      await freshDevice.setOffline(false);
      await mobile.locator("#account-conflict").waitFor({timeout:90000});
      assert.equal(JSON.parse((await getDoc(ref)).data().snapshot).goal_ready,false);
      await mobile.locator("#account-local").click();
      await until(async()=>JSON.parse((await getDoc(ref)).data().snapshot),g=>g.goal_ready,"explicit device layout synced");
      console.log("Offline edits remained on the phone until the player resolved the cross-device conflict.");
      await freshDevice.close();
      await matureProviderMigration(browser,other);
    } else {
      const third=await device(browser);
      await menu(third.page);
      await legacyLogin(third.page,owner);
      await until(()=>disk(third.page,user.uid),g=>g?.harvests>=2,"fresh production browser restored automatic save");
      console.log("Hosted Google provider opened, and the legacy migration flow restored the saved account on a fresh browser.");
    }
    console.log("Private saves, guest isolation, persistent sessions and cross-device automatic persistence passed.");
  } finally {
    await browser.close();
    for(const item of [owner,other]) {
      const user=item.auth.currentUser;
      try {
        if(user) {
          if(item===owner || emulator) await deleteDoc(doc(item.db,"gardens",user.uid));
          await deleteUser(user);
        }
      } finally {await deleteApp(item.app);}
    }
  }
}
main().catch(e=>{console.error(e.stack || e.message);process.exitCode=1;});
