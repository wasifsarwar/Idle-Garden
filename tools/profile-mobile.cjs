// Compare the same board and pointer actions on a mobile-sized browser. These are lab timings.
const assert = require("node:assert/strict");
const fs = require("node:fs");
const {chromium,webkit} = require("playwright");
const [engine, directory, baseUrl] = process.argv.slice(2);
const pause = ms => new Promise(resolve=>setTimeout(resolve,ms));

async function slots(page,replacement) {
  return page.evaluate(async raw=>{
    // The test profile owns this isolated origin's local guest storage.
    const names = typeof indexedDB.databases === "function" ? (await indexedDB.databases()).map(d=>d.name) : ["/userfs"];
    for(const name of names) {
      const db=await new Promise((ok,fail)=>{const r=indexedDB.open(name);r.onsuccess=()=>ok(r.result);r.onerror=()=>fail(r.error);});
      if(!db.objectStoreNames.contains("FILE_DATA")) {db.close(); continue;}
      let latest;
      await new Promise((ok,fail)=>{
        const tx=db.transaction("FILE_DATA",raw?"readwrite":"readonly");
        tx.oncomplete=ok;tx.onerror=()=>fail(tx.error);tx.onabort=()=>fail(tx.error);
        const req=tx.objectStore("FILE_DATA").openCursor();
        req.onsuccess=()=>{
          const c=req.result;
          if(!c) return;
          if(/\/sprout-idle-garden-[01]\.json$/.test(c.key) && !String(c.key).includes("account-")) {
            const row=c.value;
            const envelope=JSON.parse(new TextDecoder().decode(row.contents));
            if(!latest || latest.revision<envelope.revision) latest=envelope;
            if(raw) {
              envelope.garden=JSON.stringify(raw);
              row.contents=new TextEncoder().encode(JSON.stringify(envelope));
              row.timestamp=new Date();
              c.update(row);
            }
          }
          c.continue();
        };
      });
      db.close();
      if(latest) return JSON.parse(latest.garden);
    }
    return null;
  },replacement);
}
async function checkSave(page,ok,what) {
  let last;
  for(let i=0;i<55;i++) {
    last=await slots(page);
    if(last && ok(last)) return last;
    await pause(250);
  }
  throw Error("Mobile profile could not confirm "+what+"; pots="+JSON.stringify(last?.pots));
}
async function boot(page,url) {
  await page.goto(url);
  await page.locator("#splash").waitFor({state:"hidden",timeout:90000});
}
async function measure(browser,version,size,fixture) {
  const context=await browser.newContext({viewport:{width:420,height:760},hasTouch:true,deviceScaleFactor:1});
  try {
    const url=baseUrl+"/"+version+"/";
    const page=await context.newPage();
    await boot(page,url);
    await checkSave(page,()=>true,"guest slot");
    await page.goto(baseUrl+"/fixture.html"); // Release the Godot write lock before seeding.
    const raw=fixture.save;
    raw.time=Math.floor(Date.now()/1000);
    raw.pots.forEach(p=>p[2]=raw.time+300);
    assert.ok(await slots(page,raw));
    await boot(page,url);
    await checkSave(page,g=>g.ground.length===raw.ground.length,"fixture");
    await page.evaluate(()=>{
      window.gardenPerf={frames:[],input:[]};
      let last=performance.now();
      function tick(t) {
        if(t>last) window.gardenPerf.frames.push(t-last);
        last=t;requestAnimationFrame(tick);
      }
      requestAnimationFrame(tick);
      for(const event of ["pointerup","touchend","mouseup"]) document.addEventListener(event,()=>{
        const t=performance.now();
        requestAnimationFrame(()=>requestAnimationFrame(()=>window.gardenPerf.input.push(performance.now()-t)));
      },{capture:true});
    });
    const result={engine,version,size};
    const tap=async point=>{await page.touchscreen.tap(...point);await pause(110);};
    const sample=async(key,action)=>{
      await page.evaluate(()=>{window.gardenPerf.frames=[];window.gardenPerf.input=[];});
      await action();
      await pause(550);
      const measures=await page.evaluate(()=>window.gardenPerf);
      const sorted=measures.frames.sort((a,b)=>a-b);
      assert.ok(sorted.length>=2,"Missing animation frames for "+key);
      const percentile=(list,share)=>+list[Math.floor((list.length-1)*share)].toFixed(1);
      result[key]={frames:sorted.length,medianFrameMs:percentile(sorted,.5),p95FrameMs:percentile(sorted,.95),
        inputToTwoFramesMs:measures.input.length?percentile(measures.input.sort((a,b)=>a-b),.5):null};
    };
    await sample("drag",async()=>{
      await page.mouse.move(...fixture.from);await page.mouse.down();await pause(850);
      await page.mouse.move(...fixture.to,{steps:10});await page.mouse.up();
    });
    await checkSave(page,g=>g.pots.some(p=>p[0]===1 && p[1]===1),"pot drop");
    for(const p of fixture.pot) await tap(p);
    await sample("plant",()=>tap(fixture.plant));
    await checkSave(page,g=>g.pots.some(p=>p[0]===0 && p[1]===1),"plant purchase");
    for(const p of fixture.land) await tap(p);
    await sample("land",()=>tap(fixture.shore));
    await checkSave(page,g=>g.ground.some(p=>p[0]===2 && p[1]===1),"shore purchase");
    return result;
  } finally {await context.close();}
}
// The candidate is served from the runner while the browser sees the project's
// authorized hostname for Firebase Authentication. Every profile here is disposable.
async function verifyAccountRecovery(browser) {
  const appUrl="https://wasifsarwar.github.io/Idle-Garden/";
  const context=await browser.newContext({viewport:{width:420,height:760},hasTouch:true,deviceScaleFactor:1});
  try {
    await context.route(appUrl+"**",async route=>{
      const requested=new URL(route.request().url());
      const asset=requested.pathname.slice(new URL(appUrl).pathname.length);
      const local=new URL("/candidate/"+asset,baseUrl);
      local.search=requested.search;
      const response=await route.fetch({url:local.href});
      await route.fulfill({response});
    });
    // Simulate a browser's popup-blocked return value for the first tap.
    // The next tap goes through the browser's actual window.open implementation.
    await context.addInitScript(({appUrl})=>{
      if(window.top!==window || !location.href.startsWith(appUrl)) return;
      window.gardenPopupTest={blocked:true,attempts:0,trusted:0};
      const nativeOpen=window.open.bind(window);
      window.open=(...args)=>{
        window.gardenPopupTest.attempts++;
        return window.gardenPopupTest.blocked ? null : nativeOpen(...args);
      };
      document.addEventListener("click",event=>{
        if(event.isTrusted && event.target.closest?.("#account-google")) window.gardenPopupTest.trusted++;
      },true);
    },{appUrl});
    const page=await context.newPage();
    await boot(page,appUrl);
    await checkSave(page,()=>true,"initial local garden for sign-in test");
    const fixture=JSON.parse(fs.readFileSync(directory+"/controls.json","utf8"));
    await page.touchscreen.tap(...fixture.screens.opening.Save);
    await page.locator("#account-dialog[open]").waitFor();
    const google=page.getByRole("button",{name:"Continue with Google"});
    await google.tap();
    await page.getByRole("status").filter({hasText:"Allow the sign-in popup"}).waitFor({timeout:45000});
    assert.equal(await page.getByRole("button",{name:"Email me a sign-in link"}).isEnabled(),true);
    await page.evaluate(()=>{window.gardenPopupTest.blocked=false;});
    const [popup]=await Promise.all([page.waitForEvent("popup",{timeout:45000}),google.tap()]);
    await popup.close();
    await page.locator("#account-status").filter({hasText:/canceled|window closed/i}).waitFor({timeout:45000});
    const probe=await page.evaluate(()=>window.gardenPopupTest);
    assert.equal(probe.trusted,2,"both Google attempts were triggered by a player tap");
    assert.ok(probe.attempts>=2,"both requests reached the browser popup boundary");
    await page.locator("#account-close").tap();
    await page.touchscreen.tap(...fixture.world.starter);
    await checkSave(page,g=>g.harvests===1,"guest can still harvest after canceling Google");
    console.log(engine+" account UI: blocked Google popup recovered to the email option, actual popup canceled and guest harvest saved.");
  } finally {await context.close();}
}
(async()=>{
  const browser=engine==="webkit"?await webkit.launch():await chromium.launch({channel:"chrome",args:["--enable-unsafe-swiftshader"]});
  try {
    const results=[];
    for(const version of ["baseline","candidate"]) {
      const fixture=JSON.parse(fs.readFileSync(directory+"/"+version+".json","utf8"));
      for(const size of ["starter","populated"]) {
        const row=await measure(browser,version,size,fixture[size]);
        results.push(row); console.log("Mobile profile",JSON.stringify(row));
      }
    }
    fs.writeFileSync(directory+"/profile-"+engine+".json",JSON.stringify(results,null,2));
    await verifyAccountRecovery(browser);
  } finally {await browser.close();}
})().catch(e=>{console.error(e);process.exitCode=1;});
