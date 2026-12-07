import test from "node:test";
import assert from "node:assert/strict";
import { randomUUID } from "node:crypto";
import {
  normalizeGuestOpening,
  makeGardenCheckpoint,
  readGardenCheckpoint,
  mergeWalletForLayout,
  rebaseAfterCheckpoint
} from "./economy.js";

const TIMESTAMP = { seconds: 1700000000 };
const freshGarden = () => ({
  cash: 0,
  ground: [
    [-1, -1, "home"],
    [-1, 0, "path"],
    [1, 0, "grass"],
    [1, 1, "grass"]
  ],
  pots: [[1, 0, 1003, "daisy"]],
  trees: [],
  time: 1000,
  goal_ready: false,
  goal_claimed: false,
  harvests: 0,
  flows: { harvest: 0, idle: 0, buy: 0, upgrade: 0, sell: 0, reward: 0 },
  picks: { daisy: 0, pansy: 0, tulip: 0, sunflower: 0 },
  active_seconds: 0,
  away_windows: 0,
  version: 5
});
const save = (prior, garden) => makeGardenCheckpoint(prior, JSON.stringify(garden), randomUUID(), TIMESTAMP);

test("published wallets buy, rotate, move and sell decor through the existing asset proof", () => {
  const garden = freshGarden();
  garden.cash = 10000;
  const original = save(null, garden);
  assert.equal(Object.hasOwn(original.wallet.stock, "decor"), false);
  let cloud = original;
  for (const [kind, price] of [
    ["bench", 600],
    ["birdbath", 1200],
    ["lantern", 1600],
    ["fountain", 2000],
    ["coffee", 1500],
    ["lamp", 2500]
  ]) {
    garden.decor = [[1, 1, kind, 0]];
    garden.cash -= price;
    garden.flows.buy += price;
    cloud = save(cloud, garden);
    assert.equal(cloud.proof.assets, original.proof.assets + price);
    garden.decor = [[1, 2, kind, 3]];
    cloud = save(cloud, garden);
    assert.deepEqual(JSON.parse(readGardenCheckpoint(cloud)).decor, garden.decor);
    garden.decor = [];
    garden.cash += price / 2;
    garden.flows.sell += price / 2;
    cloud = save(cloud, garden);
    assert.equal(cloud.proof.assets, original.proof.assets);
  }
  const device = { ...garden, decor: [[1, 1, "lantern", 0]] };
  const merged = JSON.parse(mergeWalletForLayout(cloud, JSON.stringify(device)));
  assert.equal(merged.cash, garden.cash - 1600);
  assert.equal(save(cloud, merged).wallet.cash, merged.cash);
});

test("new guest cap preserves layout and existing cloud migration preserves exact balance", () => {
  const old = { ...freshGarden(), cash: 11_815_584_102 };
  const normalized = JSON.parse(normalizeGuestOpening(JSON.stringify(old)));
  assert.equal(normalized.cash, 10000);
  assert.deepEqual(normalized.pots, old.pots);
  const cloud = save({ snapshot: JSON.stringify(old), revision: 8 }, { ...old, cash: 12_500_000_000 });
  assert.equal(cloud.wallet.cash, 11_815_584_102);
  assert.equal(cloud.revision, 9);
  assert.equal(JSON.parse(readGardenCheckpoint(cloud)).cash, 11_815_584_102);
});

test("wallet tracks signed-in harvests, idle, purchases, upgrades and sales", () => {
  const garden = freshGarden();
  garden.cash = 5000;
  let cloud = save(null, garden);
  garden.time += 7;
  garden.active_seconds += 7;
  garden.picks.daisy++;
  garden.flows.harvest += 200;
  garden.cash += 200;
  cloud = save(cloud, garden);
  garden.time += 7;
  garden.active_seconds += 7;
  garden.flows.idle += 7;
  garden.cash += 7;
  garden.pots.push([1, 1, 1020, "pansy"]);
  garden.flows.buy += 1200;
  garden.cash -= 1200;
  cloud = save(cloud, garden);
  garden.upgrades = [[1, 1, 2]];
  garden.flows.upgrade += 600;
  garden.cash -= 600;
  cloud = save(cloud, garden);
  garden.time += 11;
  garden.away_windows++;
  garden.picks.pansy += 2;
  garden.flows.harvest += 1000;
  garden.cash += 1000;
  cloud = save(cloud, garden);
  garden.pots.pop();
  garden.upgrades = [];
  garden.flows.sell += 600;
  garden.cash += 600;
  cloud = save(cloud, garden);
  assert.equal(JSON.parse(readGardenCheckpoint(cloud)).cash, garden.cash);
  assert.throws(() => save(cloud, { ...garden, cash: garden.cash + 500 }), { code: "garden/cash-mismatch" });
  const counterfeit = structuredClone(cloud);
  counterfeit.snapshot = JSON.stringify({ ...garden, cash: 99999 });
  assert.throws(() => readGardenCheckpoint(counterfeit), { code: "garden/cash-mismatch" });
});

test("reconnected grant is capped per absence and active play can continue after the cap", () => {
  const garden = freshGarden(),
    cloud = save(null, garden);
  garden.time += 36001;
  garden.away_windows++;
  garden.active_seconds++;
  garden.flows.idle = 28801;
  garden.cash = 28801;
  const resumed = save(cloud, garden);
  const later = structuredClone(garden);
  later.time += 3;
  later.active_seconds += 3;
  later.flows.idle += 3;
  later.cash += 3;
  assert.equal(save(resumed, later).wallet.cash, 28804);
  const bad = structuredClone(garden);
  bad.cash++;
  bad.flows.idle++;
  assert.throws(() => save(cloud, bad), { code: "garden/cash-mismatch" });
});

test("immediate handoff of an already-ripe upgraded plant and cap followed by spending", () => {
  const garden = freshGarden();
  garden.cash = 10000;
  const prior = save(null, garden);
  garden.upgrades = [[1, 0, 2]];
  garden.flows.upgrade += 400;
  garden.cash -= 400;
  garden.picks.daisy += 2;
  garden.flows.harvest += 400;
  garden.cash += 400;
  assert.equal(save(prior, garden).wallet.cash, 10000);
  const advanced = freshGarden();
  advanced.cash = 10000;
  const starter = save(null, advanced);
  advanced.upgrades = [[1, 0, 5]];
  advanced.flows.upgrade = 4000;
  advanced.flows.harvest = 1000;
  advanced.picks.daisy = 5;
  advanced.cash = 7000;
  assert.equal(save(starter, advanced).wallet.cash, 7000);
  const old = freshGarden();
  old.cash = 9_000_000_000_000 - 2;
  const legacy = save({ snapshot: JSON.stringify(old), revision: 1 }, old);
  old.flows.harvest += 2;
  old.cash += 2;
  old.picks.daisy++;
  old.flows.buy += 400;
  old.cash -= 400;
  old.ground.push([1, 2, "grass"]);
  assert.equal(save(legacy, old).wallet.cash, 9_000_000_000_000 - 400);
});

test("multiple devices cannot replay rewards, and a layout conflict retains earned cash", () => {
  const garden = freshGarden();
  garden.cash = 2000;
  const initial = save(null, garden);
  garden.goal_ready = garden.goal_claimed = true;
  garden.cash += 1000;
  garden.flows.reward += 1000;
  const claimed = save(initial, garden);
  const duplicated = structuredClone(garden);
  duplicated.cash += 1000;
  duplicated.flows.reward += 1000;
  assert.throws(() => save(claimed, duplicated), { code: "garden/cash-mismatch" });
  const local = freshGarden();
  local.cash = 999999;
  local.goal_ready = true;
  local.pots[0][0] = 0;
  const merged = JSON.parse(mergeWalletForLayout(claimed, JSON.stringify(local)));
  assert.equal(merged.cash, 3000);
  assert.equal(merged.goal_claimed, true);
  assert.equal(save(claimed, merged).wallet.cash, 3000);
  const pending = freshGarden(),
    latest = structuredClone(pending),
    corrected = structuredClone(pending);
  pending.cash = 12000;
  latest.cash = 12200;
  corrected.cash = 10000;
  latest.flows.harvest += 200;
  latest.picks.daisy++;
  assert.equal(
    JSON.parse(rebaseAfterCheckpoint(JSON.stringify(pending), JSON.stringify(corrected), JSON.stringify(latest)))
      .cash,
    10200
  );
});

test("unverified gross turnover cannot expand physical production", () => {
  const garden = freshGarden(),
    prior = save(null, garden);
  garden.time += 110;
  garden.active_seconds += 110;
  garden.flows.buy = 100000000;
  garden.flows.idle = 100000000;
  assert.throws(() => save(prior, garden), { code: "garden/cash-mismatch" });
  garden.flows.idle = 0;
  garden.flows.harvest = 100000000;
  garden.picks.daisy = garden.flows.harvest / 200;
  assert.throws(() => save(prior, garden), { code: "garden/cash-mismatch" });
});

test("a pine purchase after a mixed harvest replenishes one island reserve", () => {
  const garden = freshGarden();
  garden.cash = 10000;
  garden.ground.push([2, 0, "grass"], [3, 0, "grass"], [4, 0, "grass"]);
  garden.pots.push([2, 0, 1000, "pansy"], [3, 0, 1000, "tulip"], [4, 0, 1000, "sunflower"]);
  const opening = save(null, garden);
  for (const family of Object.keys(garden.picks)) garden.picks[family] = 1;
  garden.flows.harvest += 2900;
  garden.cash += 2900;
  const picked = save(opening, garden);
  assert.equal(picked.proof.reserve, 0);
  garden.time++;
  garden.active_seconds++;
  garden.trees = [[1, 1]];
  garden.cash -= 1800;
  garden.flows.buy += 1800;
  garden.cash += 17;
  garden.flows.idle += 17;
  const current = save(picked, garden);
  assert.equal(current.proof.reserve, 8);
});

test("gardens without bridges or lamps keep their published stock and proof", () => {
  const garden = freshGarden();
  garden.cash = 10000;
  garden.ground.push([2, 0, "cottage"], [2, 1, "grass"], [3, 0, "grass"], [3, 1, "grass"]);
  garden.pots.push([1, 1, 1000, "pansy"]);
  garden.upgrades = [[1, 1, 2]];
  garden.trees = [[3, 1]];
  garden.decor = [
    [2, 1, "bench", 1],
    [3, 0, "lantern", 0]
  ];
  const opening = save(null, garden);
  garden.time += 20;
  garden.active_seconds += 20;
  garden.picks.daisy += 2;
  garden.picks.pansy += 2;
  garden.flows.harvest += 1400;
  garden.ground.push([4, 0, "grass"]);
  garden.pots.push([4, 0, 1034, "sunflower"]);
  garden.flows.buy += 4400;
  garden.cash += 1400 - 4400;
  const next = save(opening, garden);
  // The v2.2 wallet stored exactly these values, so existing cloud gardens still verify.
  assert.deepEqual(next.wallet.stock, {
    daisy: [1, 1, 2],
    pansy: [1, 2, 3],
    tulip: [0, 0, 0],
    sunflower: [1, 1, 2],
    pines: 1,
    land: 9,
    paths: 1,
    cottages: 1,
    decor: 2200
  });
  assert.deepEqual(next.proof, {
    cash: 7000,
    spent: 4400,
    idle: 0,
    paid: 1400,
    sold: 0,
    reward: 0,
    picks: [2, 2, 0, 0],
    units: [1, 2, 0, 1],
    slots: 4,
    assets: 18000,
    rate: 17,
    reserve: 31,
    claimed: false,
    at: 1020,
    origin: 1000,
    started: TIMESTAMP,
    active: 20,
    away: 0
  });
});

test("a bridge costs 600, spans water without counting as land and sells for half", () => {
  const garden = freshGarden();
  garden.cash = 5000;
  const opening = save(null, garden);
  garden.ground.push([2, 0, "bridge"], [3, 0, "grass"]);
  garden.cash -= 1000;
  garden.flows.buy += 1000;
  const bridged = save(opening, garden);
  assert.equal(bridged.wallet.stock.bridges, 1);
  assert.equal(bridged.wallet.stock.land, opening.wallet.stock.land + 1);
  assert.equal(bridged.proof.assets, opening.proof.assets + 1000);
  const landPrice = { ...garden, cash: garden.cash + 200, flows: { ...garden.flows, buy: garden.flows.buy - 200 } };
  assert.throws(() => save(opening, landPrice), { code: "garden/cash-mismatch" });
  garden.ground = garden.ground.filter(tile => tile[2] !== "bridge");
  garden.cash += 300;
  garden.flows.sell += 300;
  const sold = save(bridged, garden);
  assert.equal(Object.hasOwn(sold.wallet.stock, "bridges"), false);
  assert.equal(sold.proof.assets, opening.proof.assets + 400);
  assert.equal(JSON.parse(readGardenCheckpoint(sold)).cash, garden.cash);
});

// Two beds of four level-one sunflowers around (3, 1) and (3, 4), with a lamp in the first.
const lampGarden = () => {
  const garden = freshGarden();
  garden.cash = 10000;
  for (const [x, z] of [
    [3, 1],
    [3, 4]
  ]) {
    garden.ground.push([x, z, "grass"]);
    for (const [dx, dz] of [
      [0, -1],
      [1, 0],
      [0, 1],
      [-1, 0]
    ]) {
      garden.ground.push([x + dx, z + dz, "grass"]);
      garden.pots.push([x + dx, z + dz, 1000, "sunflower"]);
    }
  }
  garden.decor = [[3, 1, "lamp", 0]];
  return garden;
};

// Every sunflower is picked once; the four beside a lamp pay and count one level higher.
function harvestBeds(garden, seconds) {
  garden.time += seconds;
  garden.active_seconds += seconds;
  garden.picks.sunflower += 4 * 2 + 4;
  garden.flows.harvest += 12 * 1400;
  garden.cash += 12 * 1400;
}

test("lit harvests need a lamp for every four pots, wherever the lamp stands", () => {
  const garden = lampGarden();
  const opening = save(null, garden);
  harvestBeds(garden, 1);
  const lit = save(opening, garden);
  assert.equal(lit.proof.lamps, 1);
  assert.equal(lit.delta.pay, 12 * 1400);
  const unlit = lampGarden();
  unlit.decor = [];
  const unlitOpening = save(null, unlit);
  harvestBeds(unlit, 1);
  assert.throws(() => save(unlitOpening, unlit), { code: "garden/cash-mismatch" });
  garden.decor = [[3, 4, "lamp", 2]];
  harvestBeds(garden, 18);
  const moved = save(lit, garden);
  assert.deepEqual(JSON.parse(readGardenCheckpoint(moved)).decor, garden.decor);
});

test("a wallet saved before lamps existed records its first lamp, which lights a ripe flower at once", () => {
  const garden = freshGarden();
  garden.cash = 5000;
  garden.pots = [[1, 0, 1000, "daisy"]];
  // Lamp-free wallets keep the published proof format checked above.
  const legacy = save(null, garden);
  assert.equal(Object.hasOwn(legacy.proof, "lamps"), false);
  garden.decor = [[1, 1, "lamp", 0]];
  garden.picks.daisy += 2;
  garden.flows.harvest += 400;
  garden.flows.buy += 2500;
  garden.cash += 400 - 2500;
  const lamplit = save(legacy, garden);
  assert.equal(lamplit.wallet.stock.lamps, 1);
  assert.equal(lamplit.proof.lamps, 1);
  assert.equal(lamplit.proof.assets, legacy.proof.assets + 2500);
  assert.equal(JSON.parse(readGardenCheckpoint(lamplit)).cash, garden.cash);
});

test("applying a device layout to the cloud balance pays the full price of each added lamp", () => {
  const garden = freshGarden();
  garden.cash = 5000;
  garden.trees = [[1, 1]];
  const cloud = save(null, garden);
  const device = { ...garden, trees: [], decor: [[1, 1, "lamp", 0]] };
  const merged = JSON.parse(mergeWalletForLayout(cloud, JSON.stringify(device)));
  assert.equal(merged.cash, garden.cash - 2500);
  assert.equal(save(cloud, merged).proof.lamps, 1);
});

test("a fountain-fed pot regrowing at its family's level-5 bloom time fits the existing bloom accounting", () => {
  // A level-4 daisy regrows in 4 s; a neighbouring fountain makes it 3 s, the fastest daisy bloom.
  const garden = freshGarden();
  garden.upgrades = [[1, 0, 4]];
  garden.decor = [[1, 1, "fountain", 0]];
  const regrow = (cloud, seconds) => {
    garden.time += seconds;
    garden.active_seconds += seconds;
    garden.picks.daisy += 4;
    garden.flows.harvest += 800;
    garden.cash += 800;
    return save(cloud, garden);
  };
  let cloud = save(null, garden);
  for (let harvest = 0; harvest < 20; harvest++) cloud = regrow(cloud, 3);
  assert.equal(JSON.parse(readGardenCheckpoint(cloud)).cash, garden.cash);
  assert.throws(() => {
    for (let harvest = 0; harvest < 10; harvest++) cloud = regrow(cloud, 2);
  }, { code: "garden/cash-mismatch" });
});
