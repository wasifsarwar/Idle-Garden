import { initializeApp } from "firebase/app";
import { getAuth, connectAuthEmulator, createUserWithEmailAndPassword, signInWithEmailAndPassword,
  sendPasswordResetEmail, signOut, onAuthStateChanged } from "firebase/auth";
import { getFirestore, connectFirestoreEmulator, doc, getDoc, runTransaction, serverTimestamp } from "firebase/firestore/lite";
import publicConfig from "./firebase-config.json";

const element = id => document.getElementById("account-" + id);
const dialog = element("dialog");
const form = element("form");
const status = element("status");
const localTest = ["localhost","127.0.0.1"].includes(location.hostname) &&
  new URLSearchParams(location.search).get("emulator") === "1";
const checkpointMs = localTest ? 800 : 60000;
const config = localTest ? {apiKey:"demo-key",projectId:"demo-sprout-garden",appId:"1:123:web:demo"} : publicConfig;
const app = initializeApp(config);
const auth = getAuth(app);
const db = getFirestore(app);
if (localTest) {
  connectAuthEmulator(auth,"http://127.0.0.1:9099",{disableWarnings:true});
  connectFirestoreEmulator(db,"127.0.0.1",8080);
}

let game, applied = false, guest = "", switchedSave = "", switching = false;
let current, epoch = 0, table, remoteConflict, syncing = false, timer, note = "", fatal = "";
let authKnown = false, bindingReady = false, transitioning = false;
const cacheKey = uid => "sprout-idle-garden:" + config.projectId + ":cloud:" + uid;
function persist() {
  if (!current || !table) return;
  try { localStorage.setItem(cacheKey(current.uid),JSON.stringify(table)); }
  catch { note = "Browser storage is full. Keep the game open until cloud sync completes."; }
}
function read(uid) {
  try {
    const row = JSON.parse(localStorage.getItem(cacheKey(uid)));
    if (row && Number.isSafeInteger(row.rev) && row.rev >= 0 &&
      typeof row.raw === "string" && row.raw.length <= 24000) return row;
  } catch { /* The Godot save remains available on this device. */ }
  return null;
}
function render() {
  form.hidden = !!auth.currentUser || !authKnown;
  element("member").hidden = !auth.currentUser;
  element("conflict").hidden = !remoteConflict;
  element("sync").disabled = syncing || transitioning || !!remoteConflict;
  element("out").disabled = transitioning || syncing;
  const email = auth.currentUser?.email || "";
  let msg = "Your garden saves automatically on this device. Sign in to play it on another device.";
  if (email) {
    if (remoteConflict) msg = "Both devices have progress. Choose which garden to continue.";
    else if (fatal) msg = fatal;
    else if (transitioning) msg = "Opening your account garden…";
    else if (syncing) msg = "Saving your garden to the cloud…";
    else if (table?.dirty) msg = "Saved on this device. Cloud sync is queued.";
    else if (table?.rev) msg = "Your garden is saved to the cloud.";
    else msg = "Connecting to your cloud garden…";
    msg = email + " · " + msg;
  }
  status.textContent = note || msg;
}
function apply(uid, raw) {
  applied = false; switchedSave = ""; switching = true;
  try { game("profile",uid,raw || ""); }
  finally { switching = false; }
  if (!applied) throw new Error("The garden could not be opened. Your saved copy is safe.");
  return switchedSave || raw;
}
function schedule(delay = checkpointMs) {
  if (timer || !table?.dirty || remoteConflict || fatal) return;
  timer = setTimeout(() => { timer = null; void flush(); },delay);
}
function queued(raw) {
  if (!table || raw === table.raw) return;
  table.raw = raw; table.dirty = true;
  persist(); schedule(); render();
}
async function flush() {
  if (!current || !table || !table.dirty || syncing || remoteConflict || fatal || transitioning) return;
  const id = epoch, uid = current.uid;
  const pending = table.pending || {op:crypto.randomUUID(),raw:table.raw,base:table.rev};
  table.pending = pending;
  persist();
  syncing = true; note = ""; render();
  try {
    const ref = doc(db,"gardens",uid);
    const outcome = await runTransaction(db,async tx => {
      const record = (await tx.get(ref)).data();
      if (record?.mutation === pending.op) return {rev:record.revision};
      if ((record?.revision || 0) !== pending.base) return {conflict:record};
      tx.set(ref,{revision:pending.base+1,snapshot:pending.raw,mutation:pending.op,updatedAt:serverTimestamp()});
      return {rev:pending.base+1};
    });
    if (epoch !== id) return;
    if ("conflict" in outcome) {
      if (!outcome.conflict) { fatal = "Cloud save missing. Reconnect before syncing."; return; }
      remoteConflict=outcome.conflict;
    } else {
      table.rev=outcome.rev; table.pending=null; table.dirty=table.raw!==pending.raw;
      persist();
    }
  } catch {
    if (epoch===id) note="Saved on this device. Cloud sync will retry when connected.";
  } finally {
    if (epoch===id) { syncing=false; schedule(); render(); }
  }
}
async function activate(user) {
  const id=++epoch;
  clearTimeout(timer); timer=null; syncing=false; remoteConflict=null; fatal=""; note="";
  current=user; table=null; transitioning=true; render();
  try {
    if (!user) { apply("",""); return; }
    let row=read(user.uid), cloud, online=false;
    try { cloud=(await getDoc(doc(db,"gardens",user.uid))).data(); online=true; }
    catch {
      if (!row) throw new Error("Connect to the internet to open this account’s garden for the first time.");
    }
    if (id!==epoch) return;
    if (online && cloud && !row?.dirty) row={rev:cloud.revision,raw:cloud.snapshot,dirty:false};
    if (!row) {
      if (!online || !guest) throw new Error("Your garden is still opening. Try Sync now in a moment.");
      row={rev:0,raw:guest,dirty:true};
    }
    const raw=apply(user.uid,row.raw);
    table=row;
    if (raw!==row.raw) {table.raw=raw;table.dirty=true;}
    persist();
  } catch(e) { if(id===epoch) fatal=e.message; }
  finally {
    if (id===epoch) {
      transitioning=false; render();
      if (table?.dirty && (table.rev===0 || table.pending)) void flush(); else schedule();
    }
  }
}
function startIfReady() {
  if (authKnown && bindingReady && guest) void activate(auth.currentUser);
}
onAuthStateChanged(auth,user=>{
  authKnown=true;
  if (bindingReady && guest) void activate(user); else render();
});
window.SproutAccounts = {
  bind(cb) { game=cb; bindingReady=true; },
  applied(ok) { applied=ok; },
  saved(uid,raw) {
    if (switching) { switchedSave=raw; if (!uid) guest=raw; return; }
    if (!uid) {
      const first=!guest; guest=raw;
      if (first) queueMicrotask(startIfReady);
    } else if (uid===current?.uid) queued(raw);
  },
  open() {note="";render(); if (!dialog.open) dialog.showModal();}
};

form.addEventListener("submit",async event=>{
  event.preventDefault();
  const buttons=[...form.querySelectorAll("button")]; buttons.forEach(b=>b.disabled=true);
  note="Connecting…";render();
  try {
    const action=event.submitter?.value==="register" ? createUserWithEmailAndPassword : signInWithEmailAndPassword;
    await action(auth,element("email").value.trim(),element("password").value);
    element("password").value=""; note="";
  } catch(e) {
    const messages={"auth/email-already-in-use":"This email already has an account. Sign in to open it.",
      "auth/weak-password":"Choose a password with at least six characters.",
      "auth/too-many-requests":"Too many attempts. Please try again later.",
      "auth/network-request-failed":"Check your connection and try again."};
    note=messages[e.code] || "Could not sign in. Check your email and password.";
  } finally {buttons.forEach(b=>b.disabled=false);render();}
});
element("reset").onclick=async()=>{
  if (!element("email").reportValidity()) return;
  try { await sendPasswordResetEmail(auth,element("email").value.trim()); note="If that account exists, check your email for a reset link."; }
  catch {note="Could not request a reset. Try again when connected.";} render();
};
function checkpoint() {
  if (current && table && !transitioning && !switching) game("checkpoint","","");
}
element("sync").onclick=()=>{
  note="";
  if (fatal) void activate(auth.currentUser);
  else { checkpoint(); void flush(); }
  render();
};
element("out").onclick=async()=>{
  note="";
  if (!remoteConflict && !fatal) { checkpoint(); await flush(); }
  try {await signOut(auth);} catch {note="Sign-out failed. Try again.";render();}
};
function resolveConflict(useCloud) {
  if (!remoteConflict || !table || !current) return;
  try {
    if (useCloud) table.raw=apply(current.uid,remoteConflict.snapshot);
    table.rev=remoteConflict.revision; table.dirty=!useCloud || table.raw!==remoteConflict.snapshot;
    table.pending=null; remoteConflict=null;note="";persist();void flush();
  } catch(e) {note=e.message;} render();
}
element("remote").onclick=()=>resolveConflict(true);
element("local").onclick=()=>resolveConflict(false);
element("close").onclick=()=>dialog.close();
element("backup").onclick=()=>{ dialog.close(); game("backup","",""); };
window.addEventListener("online",()=>{if(fatal && current) void activate(current);else void flush();});
document.addEventListener("visibilitychange",()=>{
  if (document.hidden) { checkpoint(); void flush(); }
});
