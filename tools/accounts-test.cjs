// Exercise the hosted game's real UI with two isolated device profiles and disposable accounts.
const assert = require("node:assert/strict");
const {randomUUID} = require("node:crypto");
const {chromium} = require("playwright");
const {initializeApp, deleteApp} = require("firebase/app");
const {getAuth, signInWithEmailAndPassword, createUserWithEmailAndPassword, deleteUser, connectAuthEmulator} = require("firebase/auth");
const {getFirestore, connectFirestoreEmulator, doc, getDoc, deleteDoc, setDoc, serverTimestamp, runTransaction} = require("firebase/firestore/lite");
const production = require("../cloud/firebase-config.json");
const url = new URL(process.argv[2] || "http://127.0.0.1:8000");
const emulator = ["localhost","127.0.0.1"].includes(url.hostname) && url.searchParams.get("emulator") === "1";
const config = emulator ? {projectId:"demo-sprout-garden",apiKey:"demo-key",appId:"1:123:web:demo"} : production;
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
  await page.touchscreen.tap(377,87);
  await page.locator("#account-dialog[open]").waitFor({timeout:12000});
}
async function submit(page,account,action) {
  await page.getByLabel("Email",{exact:true}).fill(account.email);
  await page.getByLabel("Password",{exact:true}).fill(account.password);
  await page.getByRole("button",{name:action,exact:true}).click();
  try {await page.locator("#account-member").waitFor({timeout:25000});}
  catch(e){throw new Error(action+" failed. "+await page.locator("#account-status").innerText());}
}
async function main() {
  const browser=await chromium.launch({channel:"chrome",args:["--enable-unsafe-swiftshader"]});
  const owner=fixture(),other=fixture();
  let attemptedCreate=false;
  try {
    const first=await device(browser);
    await sleep(3600);
    await first.page.touchscreen.tap(231,452);
    await until(()=>disk(first.page),g=>g?.harvests===1,"guest harvest");
    await menu(first.page);
    attemptedCreate=true;
    await submit(first.page,owner,"Create account");
    const {user}=await signInWithEmailAndPassword(owner.auth,owner.email,owner.password);
    const ref=doc(owner.db,"gardens",user.uid);
    const checkpoint=await until(async()=>(await getDoc(ref)).data(),d=>d && JSON.parse(d.snapshot).harvests===1,"first automatic Firestore checkpoint");
    assert.equal(checkpoint.revision,1);
    console.log("The guest harvest was automatically saved to its new account.");
    // A second authenticated player can read their own path, while the first player's document stays private.
    const stranger=(await createUserWithEmailAndPassword(other.auth,other.email,other.password)).user;
    assert.equal((await getDoc(doc(other.db,"gardens",stranger.uid))).exists(),false);
    const foreign=doc(other.db,"gardens",user.uid);
    await assert.rejects(getDoc(foreign),e=>e.code==="permission-denied");
    await assert.rejects(setDoc(foreign,{...checkpoint,revision:checkpoint.revision+1,mutation:randomUUID(),updatedAt:serverTimestamp()}),e=>e.code==="permission-denied");
    console.log("Firebase rejected cross-account reads and writes.");
    await first.ctx.close();
    const second=await device(browser);
    assert.equal((await disk(second.page)).harvests,0);
    await menu(second.page);
    await submit(second.page,owner,"Sign in");
    await until(()=>disk(second.page,user.uid),g=>g?.harvests===1,"restored garden on second device");
    await second.page.locator("#account-close").click();
    await second.page.touchscreen.tap(60,723);
    await second.page.touchscreen.tap(231,452);
    await second.page.touchscreen.tap(220,419);
    await until(()=>disk(second.page,user.uid),g=>g?.goal_ready,"new move on second device");
    // No manual sync. Wait through the real one-minute checkpoint on the hosted game.
    await until(async()=>(await getDoc(ref)).data(),d=>d && JSON.parse(d.snapshot).goal_ready,"automatic save after a move",90000);
    await menu(second.page);
    await second.page.locator("#account-out").click();
    await second.page.locator("#account-form").waitFor({timeout:15000});
    await until(()=>disk(second.page),g=>g && g.harvests===0 && !g.goal_ready,"original guest on sign-out");
    // Reopen the app in a third fresh profile and verify the changed layout inside the running game.
    const third=await device(browser);
    await menu(third.page);
    await submit(third.page,owner,"Sign in");
    await until(()=>disk(third.page,user.uid),g=>g?.goal_ready && g.harvests>=1,"updated layout on a fresh device");
    console.log("Passed real account sign-in, automatic checkpoint, cross-device restore and guest isolation.");
    await third.page.reload();
    await third.page.locator("#splash").waitFor({state:"hidden",timeout:90000});
    await menu(third.page);
    await third.page.locator("#account-member").waitFor();
    await until(()=>third.page.locator("#account-status").innerText(),s=>s.includes(owner.email) && !/Opening|Connecting/.test(s),"remembered account after reload");
    await third.page.locator("#account-close").click();
    await third.ctx.setOffline(true);
    await third.page.touchscreen.tap(344,669);
    await until(()=>disk(third.page,user.uid),g=>g?.goal_claimed,"offline reward saved to the device");
    // A separate signed-in session commits progress during the outage.
    await runTransaction(owner.db,async tx=>{
      const old=(await tx.get(ref)).data(), garden=JSON.parse(old.snapshot);
      assert.equal(garden.goal_claimed,false);
      garden.cash+=500;
      tx.set(ref,{snapshot:JSON.stringify(garden),revision:old.revision+1,mutation:randomUUID(),updatedAt:serverTimestamp()});
    });
    await menu(third.page);
    await third.ctx.setOffline(false);
    await third.page.locator("#account-conflict").waitFor({timeout:90000});
    assert.equal(JSON.parse((await getDoc(ref)).data().snapshot).goal_claimed,false);
    await third.page.locator("#account-local").click();
    await until(async()=>JSON.parse((await getDoc(ref)).data().snapshot),g=>g.goal_claimed,"explicitly chosen offline garden syncs");
    console.log("Offline progress survived reconnect. The other device's save was only replaced after an explicit choice.");
  } finally {
    await browser.close();
    if(attemptedCreate && !owner.auth.currentUser) {
      try {await signInWithEmailAndPassword(owner.auth,owner.email,owner.password);}
      catch(e) {if(!["auth/invalid-credential","auth/user-not-found","auth/operation-not-allowed","auth/configuration-not-found"].includes(e.code)) throw e;}
    }
    for(const item of [owner,other]) {
      const user=item.auth.currentUser;
      try {
        if(user) {
          if(item===owner) await deleteDoc(doc(item.db,"gardens",user.uid));
          await deleteUser(user);
        }
      } finally {await deleteApp(item.app);}
    }
  }
}
main().catch(e=>{console.error(e.message);process.exitCode=1;});
