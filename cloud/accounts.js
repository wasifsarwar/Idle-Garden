import {initializeApp} from "firebase/app";
import {connectAuthEmulator, getAuth, onAuthStateChanged, signOut} from "firebase/auth";
import {connectFirestoreEmulator, getFirestore} from "firebase/firestore/lite";
import {createAccountProviders} from "./account-providers.js";
import {GUEST_OPENING_LIMIT, mergeWalletForLayout} from "./economy.js";
import {createGardenRecords} from "./garden-records.js";
import {createGardenSync} from "./garden-sync.js";
import publicConfig from "./firebase-config.json";

const element = id => document.getElementById("account-" + id);
const dialog = element("dialog");
const localTest = ["localhost", "127.0.0.1"].includes(location.hostname) &&
  new URLSearchParams(location.search).get("emulator") === "1";
const config = localTest ? {
  apiKey: "demo-key", authDomain: "demo-sprout-garden.firebaseapp.com",
  projectId: "demo-sprout-garden", appId: "1:123:web:demo"
} : publicConfig;
const app = initializeApp(config);
const auth = getAuth(app);
const db = getFirestore(app);
const returnURL = new URL(location.pathname, location.origin);
if (localTest) {
  connectAuthEmulator(auth, "http://127.0.0.1:9099", {disableWarnings: true});
  connectFirestoreEmulator(db, "127.0.0.1", 8080);
  returnURL.searchParams.set("emulator", "1");
}

let game;
let guest = "";
let authKnown = false;
let notice = "";
// Godot calls saved() and applied() synchronously while opening a profile.
let profileSwitch;

const storagePrefix = "sprout-idle-garden:" + config.projectId + ":";
const setNotice = value => { notice = value; };
const sync = createGardenSync({
  records: createGardenRecords(db), cachePrefix: storagePrefix + "cloud:", checkpointMs: localTest ? 800 : 60_000,
  apply: applyProfile, guestSave: () => guest, setNotice, render
});
const providers = createAccountProviders({
  auth, dialog, element, returnURL, emailCacheKey: storagePrefix + "email-request", setNotice, render
});
const currency = new Intl.NumberFormat("en-US", {style: "currency", currency: "USD"});

function guestStatus() {
  const message = "Your garden saves automatically on this device. Sign in to play it on another device.";
  try {
    if (guest && JSON.parse(guest).cash > GUEST_OPENING_LIMIT) {
      return message + " A new cloud garden keeps your layout and up to $100 of guest coins. Your full guest garden stays here. Existing cloud gardens keep their balance.";
    }
  } catch { /* Game validation reports malformed snapshots. */ }
  return message;
}

function memberStatus({conflict, cache, error, opening, syncing}) {
  if (conflict) {
    try {
      const merged = JSON.parse(mergeWalletForLayout(conflict, cache.raw));
      const balance = currency.format(merged.cash / 100);
      return "Both devices have progress. Open the cloud garden, or apply this device’s layout with a reconciled balance of " + balance + ".";
    } catch (failure) {
      element("local").disabled = true;
      return failure.message;
    }
  }
  if (error) return error;
  if (opening) return "Opening your account garden…";
  if (syncing) return "Saving your garden to the cloud…";
  if (cache?.dirty) return "Saved on this device. Cloud sync is queued.";
  if (cache?.rev) return "Your garden is saved to the cloud.";
  return "Connecting to your cloud garden…";
}

function render() {
  const user = auth.currentUser;
  const state = sync.state;
  const {busy, confirming} = providers;
  element("form").hidden = !!user || !authKnown || confirming;
  element("member").hidden = !user || confirming;
  element("confirm").hidden = !confirming;
  element("link-google").hidden = !!providers.hasProvider("google.com");
  element("link-email").hidden = !!providers.hasProvider("password") && !!user?.emailVerified;
  element("backup").hidden = !game || confirming;
  for (const id of ["google", "send", "link-email", "link-google"]) element(id).disabled = busy;
  element("confirm").querySelector("button").disabled = busy;
  element("legacy-form").querySelector("button").disabled = busy;
  element("conflict").hidden = !state.conflict;
  element("local").disabled = false;
  element("sync").disabled = busy || state.syncing || state.opening || !!state.conflict;
  element("out").disabled = busy || state.opening || state.syncing;
  const message = user?.email ? user.email + " · " + memberStatus(state) : guestStatus();
  element("status").textContent = notice || message;
}

function applyProfile(uid, raw) {
  const result = {applied: false, raw: ""};
  profileSwitch = result;
  try {
    game("profile", uid, raw || "");
  } finally {
    profileSwitch = null;
  }
  if (!result.applied) throw new Error("The garden could not be opened. Your saved copy is safe.");
  return result.raw || raw;
}

function startIfReady() {
  if (authKnown && game && guest) void sync.activate(auth.currentUser);
}

onAuthStateChanged(auth, user => {
  authKnown = true;
  if (game && guest) void sync.activate(user);
  else render();
});

window.SproutAccounts = {
  beforePlay: providers.beforePlay,
  bind(callback) { game = callback; },
  applied(ok) { if (profileSwitch) profileSwitch.applied = ok; },
  saved(uid, raw) {
    if (profileSwitch) {
      profileSwitch.raw = raw;
      if (!uid) guest = raw;
    } else if (!uid) {
      const first = !guest;
      guest = raw;
      if (first) queueMicrotask(startIfReady);
    } else {
      sync.queue(uid, raw);
    }
  },
  open() {
    setNotice("");
    render();
    if (!dialog.open) dialog.showModal();
  }
};

function checkpoint() {
  const {user, cache, opening} = sync.state;
  if (user && cache && !opening && !profileSwitch) game("checkpoint", "", "");
}
element("sync").onclick = () => {
  setNotice("");
  if (sync.state.error) void sync.activate(auth.currentUser);
  else {
    checkpoint();
    void sync.flush();
  }
  render();
};
element("out").onclick = async () => {
  setNotice("");
  const {conflict, error} = sync.state;
  if (!conflict && !error) {
    checkpoint();
    await sync.flush();
  }
  try {
    await signOut(auth);
  } catch {
    setNotice("Sign-out failed. Try again.");
    render();
  }
};
element("remote").onclick = () => sync.resolveConflict(true);
element("local").onclick = () => sync.resolveConflict(false);
element("close").onclick = () => dialog.close();
element("backup").onclick = () => {
  dialog.close();
  game("backup", "", "");
};
window.addEventListener("online", () => {
  const {error, user} = sync.state;
  if (error && user) void sync.activate(user);
  else void sync.flush();
});
document.addEventListener("visibilitychange", () => {
  if (document.hidden) {
    checkpoint();
    void sync.flush();
  }
});
providers.bind();
