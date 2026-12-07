// Run with firebase emulators:exec --project demo-sprout-garden --only auth,firestore.
const assert=require("node:assert/strict");
const {randomUUID}=require("node:crypto");
const {initializeApp,deleteApp}=require("firebase/app");
const {getAuth,connectAuthEmulator,createUserWithEmailAndPassword}=require("firebase/auth");
const {getFirestore,connectFirestoreEmulator,doc,setDoc,getDoc,serverTimestamp,setLogLevel}=require("firebase/firestore/lite");

async function main() {
  const project="demo-sprout-garden", host="127.0.0.1";
  assert.equal(process.env.FIRESTORE_EMULATOR_HOST,host+":8080","Use the local emulators");
  const {makeGardenCheckpoint,readGardenCheckpoint}=await import("./economy.js");
  const clients=[];
  function client() {
    const app=initializeApp({projectId:project,apiKey:"demo-key",appId:"1:100:web:dev"},randomUUID());clients.push(app);
    const auth=getAuth(app),db=getFirestore(app);
    connectAuthEmulator(auth,"http://"+host+":9099",{disableWarnings:true});
    connectFirestoreEmulator(db,host,8080);
    return {auth,db};
  }
  async function identify(c) {
    const u=await createUserWithEmailAndPassword(c.auth,randomUUID()+"@example.invalid",randomUUID());
    return u.user.uid;
  }
  const fixture=()=>({version:5,time:1000,cash:5000,ground:[[0,0,"home"],[0,1,"path"],[1,1,"grass"],[1,0,"grass"]],
     pots:[[1,1,1003,"daisy"]],trees:[],upgrades:[],goal_claimed:false,goal_ready:false,
     flows:{harvest:0,idle:0,buy:0,upgrade:0,sell:0,reward:0},picks:{daisy:0,pansy:0,tulip:0,sunflower:0},active_seconds:0,away_windows:0});
  const denied=e=>e.code==="permission-denied";
  const checkpoint=(old,data)=>makeGardenCheckpoint(old,JSON.stringify(data),randomUUID(),serverTimestamp());
  setLogLevel("silent");
  try {
    const owner=client(),stranger=client();
    const uid=await identify(owner);await identify(stranger);
    const ref=doc(owner.db,"gardens",uid),foreign=doc(stranger.db,"gardens",uid);
    const data=fixture(),opening=checkpoint(null,data);
    await setDoc(ref,opening);
    console.log("Allowed owner opening checkpoint.");
    let prior=(await getDoc(ref)).data();
    assert.equal(JSON.parse(readGardenCheckpoint(prior)).cash,5000);
    await assert.rejects(getDoc(foreign),denied);
    data.time+=7; data.active_seconds+=7;data.cash+=207;data.flows.idle+=7;data.flows.harvest+=200;data.picks.daisy++;
    let update=checkpoint(prior,data);
    await assert.rejects(setDoc(foreign,update),denied);
    await setDoc(ref,update);
    console.log("Allowed real harvest/idle checkpoint.");
    await assert.rejects(setDoc(ref,update),denied);
    prior=(await getDoc(ref)).data();
    // Use legitimate next revision and timestamp for each isolated validation check.
    const attempt=()=>checkpoint(prior, JSON.parse(readGardenCheckpoint(prior)));
    const replaceCash=(r,cash)=>{r.proof.cash=cash; r.wallet.cash=cash;r.snapshot=JSON.stringify({...JSON.parse(r.snapshot),cash});};
    const unsupported=attempt();replaceCash(unsupported,8000);await assert.rejects(setDoc(ref,unsupported),denied);
    const snapshot=attempt();snapshot.snapshot=JSON.stringify({...JSON.parse(snapshot.snapshot),cash:8000});
    await assert.rejects(setDoc(ref,snapshot),denied);
    const premature=attempt();replaceCash(premature,prior.wallet.cash+1000);premature.wallet.picks.daisy+=5;premature.wallet.flow.harvest+=1000;
    premature.proof.paid+=1000;premature.delta.pay+=1000;premature.proof.picks[0]+=5;premature.delta.picks[0]+=5;
    await assert.rejects(setDoc(ref,premature),denied);
    const future=attempt();future.wallet.at+=100000;future.proof.at+=100000;future.delta.dt+=100000;await assert.rejects(setDoc(ref,future),denied);
    const oversized=attempt();
    oversized.wallet.at+=100;oversized.wallet.active+=100;
    oversized.wallet.flow.buy+=100000000;oversized.wallet.flow.idle+=100000000;
    oversized.proof.at+=100;oversized.delta.dt+=100;oversized.proof.active+=100;oversized.delta.active+=100;
    oversized.proof.spent+=100000000;oversized.proof.idle+=100000000;oversized.delta.spend+=100000000;oversized.delta.idle+=100000000;
    await assert.rejects(setDoc(ref,oversized),denied);
    const oldStyle=attempt();delete oldStyle.wallet;await assert.rejects(setDoc(ref,oldStyle),denied);
    console.log("Rejected foreign access, replay, unsupported balance, premature production, invalid clock, and old client.");
    data.cash-=1200;data.flows.buy+=1200;data.pots.push([1,0,1020,"pansy"]);
    await setDoc(ref,checkpoint(prior,data));
    prior=(await getDoc(ref)).data();
    console.log("Allowed pansy purchase.");
    data.time+=11;data.away_windows++;data.cash+=500;data.flows.harvest+=500;data.picks.pansy++;
    await setDoc(ref,checkpoint(prior,data));
    prior=(await getDoc(ref)).data();
    console.log("Allowed purchased pansy harvest.");
    data.goal_claimed=true;data.goal_ready=true;data.cash+=1000;data.flows.reward+=1000;
    await setDoc(ref,checkpoint(prior,data));
    prior=(await getDoc(ref)).data();assert.equal(JSON.parse(readGardenCheckpoint(prior)).cash,data.cash);
    console.log("Allowed single earned reward.");
    // Stress the maximum case for rule evaluations, with every species, idle and asset
    // values changing together within the same valid transaction.
    const mixedOwner=client(), mixedUid=await identify(mixedOwner), mixedRef=doc(mixedOwner.db,"gardens",mixedUid), mixed=fixture();
    mixed.cash=10000;
    mixed.ground.push([2,0,"grass"],[3,0,"grass"],[4,0,"grass"]);
    mixed.pots.push([2,0,1000,"pansy"],[3,0,1000,"tulip"],[4,0,1000,"sunflower"]);
    await setDoc(mixedRef,checkpoint(null,mixed));
    const beforeMixed=(await getDoc(mixedRef)).data();
    mixed.flows.upgrade+=4100;mixed.cash-=4100;
    mixed.upgrades=[[1,1,2],[2,0,2],[3,0,2],[4,0,2]];
    mixed.time+=20;mixed.away_windows++;
    for(const key of ["daisy","pansy","tulip","sunflower"])mixed.picks[key]=2;
    mixed.flows.harvest=2*(200+500+800+1400);mixed.flows.idle=20*(1+3+5+8)*2;
    mixed.cash+=mixed.flows.harvest+mixed.flows.idle;
    await setDoc(mixedRef,checkpoint(beforeMixed,mixed));
    assert.equal(JSON.parse(readGardenCheckpoint((await getDoc(mixedRef)).data())).cash,mixed.cash);
    console.log("Allowed four simultaneous species harvests, multiple upgrades and changed stock at one checkpoint.");
    // Seed a pre-release fixture through the emulator's local administrator interface.
    // No production endpoint or service credential is involved.
    const legacyClient=client(),legacyUid=await identify(legacyClient);
    const legacyRef=doc(legacyClient.db,"gardens",legacyUid),legacy=fixture();legacy.cash=11815584102;
    const oldRaw=JSON.stringify({cash:legacy.cash,...legacy,version:4});
    const seed=await fetch("http://"+host+":8080/v1/projects/"+project+"/databases/(default)/documents/gardens/"+legacyUid,
      {method:"PATCH",headers:{Authorization:"Bearer owner","Content-Type":"application/json"},
       body:JSON.stringify({fields:{snapshot:{stringValue:oldRaw},revision:{integerValue:"7"},mutation:{stringValue:randomUUID()},updatedAt:{timestampValue:new Date(Date.now()-36000000).toISOString()}}})});
    assert.ok(seed.ok,"local legacy fixture "+seed.status);
    const previous=(await getDoc(legacyRef)).data();
    const migrated=checkpoint(previous,legacy);
    const raised={...migrated,wallet:{...migrated.wallet},proof:{...migrated.proof}};replaceCash(raised,legacy.cash+1);raised.wallet.legacyCash=legacy.cash+1;
    await assert.rejects(setDoc(legacyRef,raised),denied);
    await setDoc(legacyRef,migrated);
    console.log("Allowed byte-identical legacy snapshot with its exact original balance.");
    const pinned=(await getDoc(legacyRef)).data();
    assert.equal(pinned.wallet.cash,legacy.cash);assert.equal(pinned.snapshot,oldRaw);
    assert.equal(pinned.wallet.started.toMillis(),previous.updatedAt.toMillis());
    legacy.time+=36000;legacy.away_windows=1;legacy.flows.idle=28800;legacy.cash+=28800;
    await setDoc(legacyRef,checkpoint(pinned,legacy));
    assert.equal((await getDoc(legacyRef)).data().wallet.cash,11815584102+28800);
    console.log("Firestore emulator passed owner isolation, supported earnings and purchases, old-client denial, replay protection, controlled guest opening and exact legacy migration.");
  } finally {await Promise.all(clients.map(deleteApp));}
}
main().catch(e=>{console.error(e);process.exitCode=1;});
