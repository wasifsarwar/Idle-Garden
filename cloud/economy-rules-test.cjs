// Run with firebase emulators:exec --project demo-sprout-garden --only auth,firestore.
const assert = require("node:assert/strict");
const { randomUUID } = require("node:crypto");
const { initializeApp, deleteApp } = require("firebase/app");
const { getAuth, connectAuthEmulator, createUserWithEmailAndPassword } = require("firebase/auth");
const {
  getFirestore,
  connectFirestoreEmulator,
  doc,
  setDoc,
  getDoc,
  serverTimestamp,
  setLogLevel
} = require("firebase/firestore/lite");

const PROJECT = "demo-sprout-garden";
const HOST = "127.0.0.1";
const denied = error => error.code === "permission-denied";
const read = async ref => (await getDoc(ref)).data();

async function createPlayer(apps) {
  const app = initializeApp({ projectId: PROJECT, apiKey: "demo-key", appId: "1:100:web:dev" }, randomUUID());
  apps.push(app);
  const auth = getAuth(app);
  const db = getFirestore(app);
  connectAuthEmulator(auth, "http://" + HOST + ":9099", { disableWarnings: true });
  connectFirestoreEmulator(db, HOST, 8080);
  const { user } = await createUserWithEmailAndPassword(auth, randomUUID() + "@example.invalid", randomUUID());
  return { uid: user.uid, ref: doc(db, "gardens", user.uid), db };
}

const fixture = () => ({
  version: 5,
  time: 1000,
  cash: 5000,
  ground: [
    [0, 0, "home"],
    [0, 1, "path"],
    [1, 1, "grass"],
    [1, 0, "grass"]
  ],
  pots: [[1, 1, 1003, "daisy"]],
  trees: [],
  upgrades: [],
  goal_claimed: false,
  goal_ready: false,
  flows: { harvest: 0, idle: 0, buy: 0, upgrade: 0, sell: 0, reward: 0 },
  picks: { daisy: 0, pansy: 0, tulip: 0, sunflower: 0 },
  active_seconds: 0,
  away_windows: 0
});
function replaceCash(record, cash) {
  record.proof.cash = cash;
  record.wallet.cash = cash;
  record.snapshot = JSON.stringify({ ...JSON.parse(record.snapshot), cash });
}

async function assertRejectedUpdates(ref, prior, checkpoint, readGardenCheckpoint) {
  // Use legitimate next revision and timestamp for each isolated validation check.
  const attempt = () => checkpoint(prior, JSON.parse(readGardenCheckpoint(prior)));
  const unsupported = attempt();
  replaceCash(unsupported, 8000);
  await assert.rejects(setDoc(ref, unsupported), denied);

  const snapshot = attempt();
  snapshot.snapshot = JSON.stringify({ ...JSON.parse(snapshot.snapshot), cash: 8000 });
  await assert.rejects(setDoc(ref, snapshot), denied);

  const premature = attempt();
  replaceCash(premature, prior.wallet.cash + 1000);
  premature.wallet.picks.daisy += 5;
  premature.wallet.flow.harvest += 1000;
  premature.proof.paid += 1000;
  premature.delta.pay += 1000;
  premature.proof.picks[0] += 5;
  premature.delta.picks[0] += 5;
  await assert.rejects(setDoc(ref, premature), denied);

  const future = attempt();
  future.wallet.at += 100000;
  future.proof.at += 100000;
  future.delta.dt += 100000;
  await assert.rejects(setDoc(ref, future), denied);

  const oversized = attempt();
  oversized.wallet.at += 100;
  oversized.wallet.active += 100;
  oversized.wallet.flow.buy += 100000000;
  oversized.wallet.flow.idle += 100000000;
  oversized.proof.at += 100;
  oversized.delta.dt += 100;
  oversized.proof.active += 100;
  oversized.delta.active += 100;
  oversized.proof.spent += 100000000;
  oversized.proof.idle += 100000000;
  oversized.delta.spend += 100000000;
  oversized.delta.idle += 100000000;
  await assert.rejects(setDoc(ref, oversized), denied);

  const oldStyle = attempt();
  delete oldStyle.wallet;
  await assert.rejects(setDoc(ref, oldStyle), denied);
  console.log(
    "Rejected foreign access, replay, unsupported balance, premature production, invalid clock, and old client."
  );
}

async function testOwnerProgress(apps, checkpoint, readGardenCheckpoint) {
  const owner = await createPlayer(apps);
  const stranger = await createPlayer(apps);
  const ref = owner.ref;
  const foreign = doc(stranger.db, "gardens", owner.uid);
  const data = fixture();
  const opening = checkpoint(null, data);
  await setDoc(ref, opening);
  console.log("Allowed owner opening checkpoint.");
  let prior = await read(ref);
  assert.equal(JSON.parse(readGardenCheckpoint(prior)).cash, 5000);
  await assert.rejects(getDoc(foreign), denied);
  data.time += 7;
  data.active_seconds += 7;
  data.cash += 207;
  data.flows.idle += 7;
  data.flows.harvest += 200;
  data.picks.daisy++;
  const update = checkpoint(prior, data);
  await assert.rejects(setDoc(foreign, update), denied);
  await setDoc(ref, update);
  console.log("Allowed real harvest/idle checkpoint.");
  await assert.rejects(setDoc(ref, update), denied);
  prior = await read(ref);
  await assertRejectedUpdates(ref, prior, checkpoint, readGardenCheckpoint);
  data.cash -= 1200;
  data.flows.buy += 1200;
  data.pots.push([1, 0, 1020, "pansy"]);
  await setDoc(ref, checkpoint(prior, data));
  prior = await read(ref);
  console.log("Allowed pansy purchase.");
  data.time += 11;
  data.away_windows++;
  data.cash += 500;
  data.flows.harvest += 500;
  data.picks.pansy++;
  await setDoc(ref, checkpoint(prior, data));
  prior = await read(ref);
  console.log("Allowed purchased pansy harvest.");
  data.goal_claimed = true;
  data.goal_ready = true;
  data.cash += 1000;
  data.flows.reward += 1000;
  await setDoc(ref, checkpoint(prior, data));
  prior = await read(ref);
  assert.equal(JSON.parse(readGardenCheckpoint(prior)).cash, data.cash);
  console.log("Allowed single earned reward.");
}

async function testMixedHarvest(apps, checkpoint, readGardenCheckpoint) {
  // Stress the maximum case for rule evaluations, with every species, idle and asset
  // values changing together within the same valid transaction.
  const { ref } = await createPlayer(apps);
  const garden = fixture();
  garden.cash = 10000;
  garden.ground.push([2, 0, "grass"], [3, 0, "grass"], [4, 0, "grass"]);
  garden.pots.push([2, 0, 1000, "pansy"], [3, 0, 1000, "tulip"], [4, 0, 1000, "sunflower"]);
  await setDoc(ref, checkpoint(null, garden));
  const beforeMixed = await read(ref);
  garden.flows.upgrade += 4100;
  garden.cash -= 4100;
  garden.upgrades = [
    [1, 1, 2],
    [2, 0, 2],
    [3, 0, 2],
    [4, 0, 2]
  ];
  garden.time += 20;
  garden.away_windows++;
  for (const key of ["daisy", "pansy", "tulip", "sunflower"]) garden.picks[key] = 2;
  garden.flows.harvest = 2 * (200 + 500 + 800 + 1400);
  garden.flows.idle = 20 * (1 + 3 + 5 + 8) * 2;
  garden.cash += garden.flows.harvest + garden.flows.idle;
  await setDoc(ref, checkpoint(beforeMixed, garden));
  assert.equal(JSON.parse(readGardenCheckpoint(await read(ref))).cash, garden.cash);
  console.log(
    "Allowed four simultaneous species harvests, multiple upgrades and changed stock at one checkpoint."
  );
}

async function testLegacyMigration(apps, checkpoint) {
  // Seed a pre-release fixture through the emulator's local administrator interface.
  const { uid, ref } = await createPlayer(apps);
  const legacy = fixture();
  legacy.cash = 11_815_584_102;
  const oldRaw = JSON.stringify({ cash: legacy.cash, ...legacy, version: 4 });
  const seed = await fetch(
    "http://" + HOST + ":8080/v1/projects/" + PROJECT + "/databases/(default)/documents/gardens/" + uid,
    {
      method: "PATCH",
      headers: { Authorization: "Bearer owner", "Content-Type": "application/json" },
      body: JSON.stringify({
        fields: {
          snapshot: { stringValue: oldRaw },
          revision: { integerValue: "7" },
          mutation: { stringValue: randomUUID() },
          updatedAt: { timestampValue: new Date(Date.now() - 36_000_000).toISOString() }
        }
      })
    }
  );
  assert.ok(seed.ok, "local legacy fixture " + seed.status);
  const previous = await read(ref);
  const migrated = checkpoint(previous, legacy);
  const raised = { ...migrated, wallet: { ...migrated.wallet }, proof: { ...migrated.proof } };
  replaceCash(raised, legacy.cash + 1);
  raised.wallet.legacyCash = legacy.cash + 1;
  await assert.rejects(setDoc(ref, raised), denied);
  await setDoc(ref, migrated);
  console.log("Allowed byte-identical legacy snapshot with its exact original balance.");
  const pinned = await read(ref);
  assert.equal(pinned.wallet.cash, legacy.cash);
  assert.equal(pinned.snapshot, oldRaw);
  assert.equal(pinned.wallet.started.toMillis(), previous.updatedAt.toMillis());
  legacy.time += 36000;
  legacy.away_windows = 1;
  legacy.flows.idle = 28800;
  legacy.cash += 28800;
  await setDoc(ref, checkpoint(pinned, legacy));
  assert.equal((await read(ref)).wallet.cash, 11_815_584_102 + 28800);
}

async function main() {
  assert.equal(process.env.FIRESTORE_EMULATOR_HOST, HOST + ":8080", "Use the local emulators");
  const { makeGardenCheckpoint, readGardenCheckpoint } = await import("./economy.js");
  const checkpoint = (prior, garden) =>
    makeGardenCheckpoint(prior, JSON.stringify(garden), randomUUID(), serverTimestamp());
  const apps = [];
  setLogLevel("silent");
  try {
    await testOwnerProgress(apps, checkpoint, readGardenCheckpoint);
    await testMixedHarvest(apps, checkpoint, readGardenCheckpoint);
    await testLegacyMigration(apps, checkpoint);
    console.log(
      "Firestore emulator passed owner isolation, supported earnings and purchases, old-client denial, replay protection, controlled guest opening and exact legacy migration."
    );
  } finally {
    await Promise.all(apps.map(deleteApp));
  }
}
main().catch(error => {
  console.error(error);
  process.exitCode = 1;
});
