import test from "node:test";
import assert from "node:assert/strict";
import {makeGardenCheckpoint, readGardenCheckpoint} from "./economy.js";
import {createGardenSync} from "./garden-sync.js";

const guest = JSON.stringify({cash: 1200, time: 1000, ground: [], pots: [], goal_claimed: false});
const published = makeGardenCheckpoint(null, guest, "first", {seconds: 1000});

function device(t, records) {
  const values = new Map();
  const applied = [];
  const notices = [];
  Object.defineProperty(globalThis, "localStorage", {
    configurable: true,
    value: {
      getItem: key => values.get(key) ?? null,
      setItem: (key, value) => values.set(key, value)
    }
  });
  const sync = createGardenSync({
    records, cachePrefix: "save:", checkpointMs: 60_000, guestSave: () => guest,
    apply(uid, raw) { applied.push({uid, raw}); return raw; },
    setNotice: value => notices.push(value), render() {}
  });
  t.after(async () => {
    await sync.activate(null);
    delete globalThis.localStorage;
  });
  return {sync, values, applied, notices};
}

function deferred() {
  let resolve;
  const promise = new Promise(done => { resolve = done; });
  return {resolve, promise};
}

test("a late account read cannot open the previous user's garden", async t => {
  const firstRead = deferred();
  const {sync, applied} = device(t, {read: uid => uid === "a" ? firstRead.promise : published});
  const openingA = sync.activate({uid: "a"});
  await sync.activate({uid: "b"});
  firstRead.resolve(published);
  await openingA;
  assert.deepEqual(applied.map(call => call.uid), ["b"]);
});

test("a late commit preserves the previous user's retry and the new user's clean cache", async t => {
  const saving = deferred();
  const {sync, values} = device(t, {read: () => published, commit: () => saving.promise});
  await sync.activate({uid: "a"});
  const edited = JSON.stringify({...JSON.parse(published.snapshot), look: "feminine"});
  sync.queue("a", edited);
  const flushing = sync.flush();
  const pending = JSON.parse(values.get("save:a")).pending;
  await sync.activate({uid: "b"});
  saving.resolve({rev: 2, raw: edited});
  await flushing;
  assert.equal(sync.state.cache.raw, published.snapshot);
  assert.equal(sync.state.cache.dirty, false);
  assert.deepEqual(JSON.parse(values.get("save:a")).pending, pending);
});

test("a retry uses the stored mutation and retains local edits made before acknowledgement", async t => {
  const saved = deferred();
  const requests = [];
  const {sync, values} = device(t, {
    read: () => published,
    commit(uid, request) { requests.push(request); return saved.promise; }
  });
  const pending = {base: published.revision, op: "already-sent", raw: published.snapshot};
  values.set("save:a", JSON.stringify({rev: pending.base, raw: pending.raw, dirty: true, pending}));
  await sync.activate({uid: "a"});
  const latest = JSON.stringify({...JSON.parse(pending.raw), look: "feminine"});
  sync.queue("a", latest);
  saved.resolve({rev: 2, raw: pending.raw});
  await new Promise(resolve => setImmediate(resolve));
  assert.deepEqual(requests, [pending]);
  assert.deepEqual(JSON.parse(values.get("save:a")), {rev: 2, raw: latest, dirty: true, pending: null});
});

test("a conflict choice still reaches the cloud after another device saves again", async t => {
  let cloud = published;
  const otherDevice = changes => {
    const raw = JSON.stringify({...JSON.parse(cloud.snapshot), ...changes});
    cloud = makeGardenCheckpoint(cloud, raw, crypto.randomUUID(), {seconds: 1000});
  };
  const {sync} = device(t, {
    read: () => cloud,
    commit(uid, pending) {
      if (cloud.revision !== pending.base) return {conflict: cloud};
      cloud = makeGardenCheckpoint(cloud, pending.raw, pending.op, {seconds: 1000});
      return {rev: cloud.revision, raw: readGardenCheckpoint(cloud)};
    }
  });
  await sync.activate({uid: "a"});
  otherDevice({look: "feminine"});
  sync.queue("a", JSON.stringify({...JSON.parse(published.snapshot), goal_ready: true}));
  await sync.flush();
  assert.equal(sync.state.conflict.revision, 2);

  // The prompt was computed from revision 2 before this newer save.
  otherDevice({time: 1010, active_seconds: 10});
  sync.resolveConflict(false);
  await new Promise(resolve => setImmediate(resolve));
  assert.equal(sync.state.conflict, null);
  assert.equal(sync.state.cache.rev, 4);
  const saved = JSON.parse(cloud.snapshot);
  assert.equal(saved.goal_ready, true);
  assert.equal(saved.active_seconds, 10);
});

test("offline opening requires a cache for the same UID", async t => {
  const {sync, values, applied} = device(t, {read() { throw new Error("offline"); }});
  values.set("save:a", JSON.stringify({rev: 1, raw: published.snapshot, dirty: false}));
  await sync.activate({uid: "b"});
  assert.match(sync.state.error, /first time/);
  assert.deepEqual(applied, []);
  await sync.activate({uid: "a"});
  assert.equal(sync.state.error, "");
  assert.deepEqual(applied, [{uid: "a", raw: published.snapshot}]);
});

test("an uncached legacy island without a mutation ID opens from its server snapshot", async t => {
  const legacy = {revision: 3, snapshot: guest, updatedAt: {seconds: 900}};
  const promoted = makeGardenCheckpoint(legacy, guest, "migration", {seconds: 1000});
  const {sync, applied} = device(t, {read: () => legacy, promote: () => promoted});
  await sync.activate({uid: "a"});
  assert.equal(sync.state.error, "");
  assert.equal(sync.state.cache.rev, 4);
  assert.deepEqual(applied, [{uid: "a", raw: guest}]);
});

test("legacy promotion preserves a divergent cached layout until the player resolves it", async t => {
  const legacy = {revision: 3, snapshot: guest, mutation: "other-device"};
  const promoted = makeGardenCheckpoint(legacy, guest, "migration", {seconds: 1000});
  const {sync, values, applied} = device(t, {read: () => legacy, promote: () => promoted});
  const local = JSON.stringify({...JSON.parse(guest), look: "feminine"});
  values.set("save:a", JSON.stringify({rev: 3, raw: local, dirty: true}));
  await sync.activate({uid: "a"});
  assert.deepEqual(applied, [{uid: "a", raw: local}]);
  assert.equal(sync.state.conflict, promoted);
  sync.resolveConflict(true);
  assert.equal(sync.state.cache.raw, guest);
  assert.equal(sync.state.cache.dirty, false);
  assert.equal(sync.state.conflict, null);
});
