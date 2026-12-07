import { initializeApp } from "firebase/app";
import {
  getAuth, connectAuthEmulator, onAuthStateChanged, signInWithEmailAndPassword, signOut,
  GoogleAuthProvider, signInWithPopup, linkWithPopup, EmailAuthProvider, linkWithCredential,
  signInWithEmailLink, isSignInWithEmailLink, sendSignInLinkToEmail, reauthenticateWithCredential
} from "firebase/auth";
import { getFirestore, connectFirestoreEmulator, doc, getDoc, runTransaction, serverTimestamp } from "firebase/firestore/lite";
import {GUEST_OPENING_LIMIT, makeGardenCheckpoint, readGardenCheckpoint, normalizeGuestOpening, mergeWalletForLayout, rebaseAfterCheckpoint} from "./economy.js";
import publicConfig from "./firebase-config.json";

const element = id => document.getElementById("account-" + id);
const dialog = element("dialog");
const form = element("form");
const status = element("status");
const localTest = ["localhost","127.0.0.1"].includes(location.hostname) &&
  new URLSearchParams(location.search).get("emulator") === "1";
const checkpointMs = localTest ? 800 : 60000;
const config = localTest ? {apiKey:"demo-key",authDomain:"demo-sprout-garden.firebaseapp.com",projectId:"demo-sprout-garden",appId:"1:123:web:demo"} : publicConfig;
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
const authLink = isSignInWithEmailLink(auth,location.href) ? location.href : null;
const emailCacheKey = "sprout-idle-garden:" + config.projectId + ":email-request";
const resendMs = 60000;
let finishLink, linkActive = !!authLink, authBusy = false;
let stagedGoogle;
const beforePlay = linkActive ? new Promise(resolve => { finishLink=resolve; }) : Promise.resolve(false);
const hasProvider = id => auth.currentUser?.providerData.some(p => p.providerId === id);
function storedRequest() {
  try { return JSON.parse(localStorage.getItem(emailCacheKey)) || {}; } catch { return {}; }
}
function storeRequest(value) {
  try {
    if (value) localStorage.setItem(emailCacheKey,JSON.stringify(value));
    else localStorage.removeItem(emailCacheKey);
  } catch { /* The link can still be opened by confirming the email. */ }
}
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
  form.hidden = !!auth.currentUser || !authKnown || linkActive;
  element("member").hidden = !auth.currentUser || linkActive;
  element("confirm").hidden = !linkActive;
  element("link-google").hidden = !!hasProvider("google.com");
  element("link-email").hidden = !!hasProvider("password") && !!auth.currentUser?.emailVerified;
  element("backup").hidden = !bindingReady || linkActive;
  for (const id of ["google","send","link-email","link-google"]) element(id).disabled = authBusy;
  element("confirm").querySelector("button").disabled = authBusy;
  element("legacy-form").querySelector("button").disabled = authBusy;
  element("conflict").hidden = !remoteConflict;
  element("local").disabled = false;
  element("sync").disabled = authBusy || syncing || transitioning || !!remoteConflict;
  element("out").disabled = authBusy || transitioning || syncing;
  const email = auth.currentUser?.email || "";
  let msg = "Your garden saves automatically on this device. Sign in to play it on another device.";
  if (!email && guest) {
    try {
      if (JSON.parse(guest).cash>GUEST_OPENING_LIMIT) msg+=" A new cloud garden keeps your layout and up to $100 of guest coins. Your full guest garden stays here. Existing cloud gardens keep their balance.";
    } catch { /* Game validation reports malformed snapshots. */ }
  }
  if (email) {
    if (remoteConflict) {
      try {
        const merged=JSON.parse(mergeWalletForLayout(remoteConflict,table.raw));
        const balance=new Intl.NumberFormat("en-US",{style:"currency",currency:"USD"}).format(merged.cash/100);
        msg="Both devices have progress. Open the cloud garden, or apply this device’s layout with a reconciled balance of "+balance+".";
      } catch (err) {
        msg=err.message;
        element("local").disabled=true;
      }
    }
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
function walletChanged(before,after) {
  if (before===after) return false;
  const pending=JSON.parse(before), committed=JSON.parse(after);
  if (["cash","active_seconds","away_windows"].some(key=>(pending[key] || 0)!==(committed[key] || 0))) return true;
  return ["flows","picks"].some(field=> {
    const a=pending[field] || {}, b=committed[field] || {};
    return [...new Set([...Object.keys(a),...Object.keys(b)])].some(k=>(a[k] || 0)!==(b[k] || 0));
  });
}
// A legacy wallet always opens on the last server-held island. An offline device
// with different inventory then goes through the same priced layout conflict as any two devices.
function pinLegacyWallet(tx,ref,record,mutation) {
  const pinned=makeGardenCheckpoint(record,record.snapshot,mutation,serverTimestamp());
  tx.set(ref,pinned);
  return pinned;
}
async function getPromotedRecord(ref) {
  const mutation=crypto.randomUUID();
  return runTransaction(db,async tx=>{
    const record=(await tx.get(ref)).data();
    return record && !record.wallet ? pinLegacyWallet(tx,ref,record,mutation) : record;
  });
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
      // Reconnecting a V2 cache also must first establish the server wallet before accepting device edits.
      if (record && !record.wallet) return {conflict:pinLegacyWallet(tx,ref,record,crypto.randomUUID())};
      if (record?.mutation === pending.op) return {rev:record.revision,raw:readGardenCheckpoint(record)};
      if ((record?.revision || 0) !== pending.base) return {conflict:record};
      const next=makeGardenCheckpoint(record || null,pending.raw,pending.op,serverTimestamp());
      tx.set(ref,next);
      return {rev:next.revision,raw:readGardenCheckpoint(next)};
    });
    if (epoch !== id) return;
    if ("conflict" in outcome) {
      if (!outcome.conflict) { fatal = "Cloud save missing. Reconnect before syncing."; return; }
      remoteConflict=outcome.conflict;
    } else {
      let raw=table.raw;
      if (walletChanged(pending.raw,outcome.raw)) {
        // Keep edits made while the acknowledgment was in flight.
        const corrected=raw===pending.raw ? outcome.raw : rebaseAfterCheckpoint(pending.raw,outcome.raw,raw);
        raw=apply(uid,corrected);
      }
      else if (raw===pending.raw) raw=outcome.raw;
      table.raw=raw; table.rev=outcome.rev; table.pending=null; table.dirty=raw!==outcome.raw;
      persist();
    }
  } catch (err) {
    if (epoch!==id) return;
    if (err.code==="permission-denied" || err.code?.startsWith("garden/")) {
      try {
        const latest=(await getDoc(doc(db,"gardens",uid))).data();
        if (epoch!==id) return;
        if (latest) {
          remoteConflict=latest;
          note="Your changes could not be verified. Open your cloud garden or try applying this layout to its balance.";
        } else {
          fatal="The cloud could not verify this first save. Your device still holds the garden.";
        }
      } catch { if (epoch===id) fatal="Cloud access is unavailable. Your device still holds the garden."; }
    } else note="Saved on this device. Cloud sync will retry when connected.";
  } finally {
    if (epoch===id) { syncing=false; schedule(); render(); }
  }
}
async function activate(user) {
  const id=++epoch;
  clearTimeout(timer); timer=null; syncing=false; remoteConflict=null; fatal=""; note="";
  current=user; table=null; transitioning=true; render();
  let promoted=false;
  try {
    if (!user) { apply("",""); return; }
    const ref=doc(db,"gardens",user.uid);
    let row=read(user.uid), cloud, online=false;
    try { cloud=(await getDoc(ref)).data(); online=true; }
    catch (err) {
      if (err.code==="permission-denied") throw new Error("Cloud access is unavailable. Your garden is safe on this device.");
      if (!row) throw new Error("Connect to the internet to open this account’s garden for the first time.");
    }
    if (id!==epoch) return;
    if (cloud && !cloud.wallet) {
      // The previous client may have committed its last save before losing its reply.
      if (row?.pending?.op===cloud.mutation && row.raw===row.pending.raw) row=null;
      cloud=await getPromotedRecord(ref);
      if (id!==epoch) return;
      if (!cloud?.wallet) throw new Error("The cloud garden changed during migration. Reconnect to open it.");
      promoted=true;
    }
    if (cloud && !row?.dirty) row={rev:cloud.revision,raw:readGardenCheckpoint(cloud),dirty:false};
    else if (cloud && row?.dirty && row.rev!==cloud.revision && cloud.mutation!==row.pending?.op) {
      remoteConflict=cloud;
    }
    if (!row) {
      if (!online || !guest) throw new Error("Your garden is still opening. Try Sync now in a moment.");
      row={rev:0,raw:normalizeGuestOpening(guest),dirty:true};
    }
    const raw=apply(user.uid,row.raw);
    table=row;
    if (raw!==row.raw) {table.raw=raw;table.dirty=true;}
    persist();
  } catch(e) { if(id===epoch) fatal=e.message; }
  finally {
    if (id===epoch) {
      transitioning=false; render();
      if (table?.dirty && (promoted || table.rev===0 || table.pending)) void flush(); else schedule();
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
  beforePlay,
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

const authMessages = {
  "auth/quota-exceeded":"Today's email-link limit has been reached. Continue with Google or keep playing as a guest.",
  "auth/too-many-requests":"Please wait before requesting another link, or continue with Google.",
  "auth/popup-closed-by-user":"Google sign-in was canceled. Your garden is saved on this device.",
  "auth/cancelled-popup-request":"The sign-in window closed. Try again when ready.",
  "auth/popup-blocked":"Allow the sign-in popup or use an email link.",
  "auth/operation-not-supported-in-this-environment":"Open the game in Safari or Chrome, or use an email link.",
  "auth/credential-already-in-use":"That Google account already has a garden. Sign in to it separately or choose a different Google account.",
  "auth/email-already-in-use":"That email belongs to another account. Sign in to it separately to open that garden.",
  "auth/account-exists-with-different-credential":"Sign in to your existing garden first, then link Google to it.",
  "auth/user-mismatch":"This sign-in belongs to another account. Open the link using the matching account.",
  "auth/invalid-email":"Please enter a valid email address.",
  "auth/invalid-credential":"Check the email and password for your existing garden.",
  "auth/user-not-found":"Check the email and password for your existing garden.",
  "auth/wrong-password":"Check the email and password for your existing garden.",
  "auth/invalid-action-code":"This sign-in link has expired, was already used, or was opened with the wrong email. Request a fresh link or try the original email.",
  "auth/expired-action-code":"This link has expired. Close this window and request a new sign-in link.",
  "auth/network-request-failed":"Check your connection and try again.",
  "auth/unauthorized-domain":"This web address is unavailable for sign-in. Open the game on its official GitHub Pages URL."
};
async function authenticate(action) {
  if (authBusy) return;
  authBusy=true; note="Connecting…"; render();
  try { await action(); }
  catch (err) {
    note=authMessages[err.code] || "Sign-in could not finish. Try again or use the other sign-in method.";
  } finally { authBusy=false; render(); }
}
const google = new GoogleAuthProvider();
google.setCustomParameters({prompt:"select_account"});
async function googleSignIn(link) {
  const user=auth.currentUser;
  try {
    if (link && user) {
      await linkWithPopup(user,google);
      note="Google is now linked to this garden.";
    } else {
      await signInWithPopup(auth,google);
      note="";
    }
    stagedGoogle=null;
  } catch (err) {
    if (err.code==="auth/account-exists-with-different-credential") {
      stagedGoogle={email:err.customData?.email?.toLowerCase(),credential:GoogleAuthProvider.credentialFromError(err)};
    }
    throw err;
  }
}
async function linkStagedGoogle(user) {
  const pending=stagedGoogle;
  stagedGoogle=null;
  if (pending?.credential && pending.email===user.email?.toLowerCase()) {
    await linkWithCredential(user,pending.credential);
    note="Google is now linked to this garden.";
  }
}
element("google").onclick=()=>authenticate(()=>googleSignIn(false));
element("link-google").onclick=()=>authenticate(()=>googleSignIn(true));
element("legacy-form").onsubmit=event=>{
  event.preventDefault();
  void authenticate(async()=>{
    const {user}=await signInWithEmailAndPassword(auth,element("legacy-email").value.trim(),element("password").value);
    element("password").value="";
    element("legacy").open=false;
    note="";
    await linkStagedGoogle(user);
  });
};
async function requestLink(email) {
  if (Date.now()-(storedRequest().sent || 0)<resendMs) {
    note="A link was sent recently. Check your inbox or try again in one minute."; return;
  }
  const next=new URL(location.pathname,location.origin);
  if (localTest) next.searchParams.set("emulator","1");
  await sendSignInLinkToEmail(auth,email,{url:next.href,handleCodeInApp:true});
  storeRequest({email,sent:Date.now(),uid:auth.currentUser?.uid || ""});
  note="Check your inbox for your garden sign-in link.";
}
element("email-form").onsubmit=event=>{
  event.preventDefault();
  void authenticate(()=>requestLink(element("email").value.trim()));
};
element("link-email").onclick=()=>authenticate(()=>requestLink(auth.currentUser.email));
function endLink(completed) {
  if (!linkActive) return;
  linkActive=false;
  const clean=new URL(location.pathname,location.origin);
  if (localTest) clean.searchParams.set("emulator","1");
  history.replaceState(null,"",clean);
  finishLink(completed);
  render();
}
async function completeLink(email) {
  await auth.authStateReady();
  const existing=auth.currentUser;
  if (existing?.email && existing.email.toLowerCase()!==email.toLowerCase()) {
    note="This browser is signed in to another garden. Open the link in a signed-out browser or sign out of that garden first.";
    return;
  }
  const request=storedRequest();
  if (request.uid && request.email?.toLowerCase()===email.toLowerCase() && existing && existing.uid!==request.uid) {
    note="Open this link in the garden that requested it."; return;
  }
  let user;
  if (existing) {
    const credential=EmailAuthProvider.credentialWithLink(email,authLink);
    const action=hasProvider("password") ? reauthenticateWithCredential : linkWithCredential;
    ({user}=await action(existing,credential));
  } else {
    ({user}=await signInWithEmailLink(auth,email,authLink));
  }
  storeRequest(null);
  await linkStagedGoogle(user);
  note="";
  endLink(true);
  dialog.close();
}
element("confirm").onsubmit=event=>{
  event.preventDefault();
  void authenticate(()=>completeLink(element("confirm-email").value.trim()));
};
if (linkActive) {
  dialog.showModal();
  note="Confirm the address this sign-in link was sent to.";
  render();
  const saved=storedRequest();
  if (saved.email && Date.now()-saved.sent<24*60*60*1000) {
    element("confirm-email").value=saved.email;
    void authenticate(()=>completeLink(saved.email));
  }
}
dialog.addEventListener("close",()=>{if (linkActive) endLink(false);});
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
    const accepted=readGardenCheckpoint(remoteConflict);
    const chosen=useCloud ? accepted : mergeWalletForLayout(remoteConflict,table.raw);
    table.raw=apply(current.uid,chosen);
    table.rev=remoteConflict.revision; table.dirty=table.raw!==accepted;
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
