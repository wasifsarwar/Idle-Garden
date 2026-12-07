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
  garden.cash = 5000;
  const original = save(null, garden);
  assert.equal(Object.hasOwn(original.wallet.stock, "decor"), false);
  let cloud = original;
  for (const [kind, price] of [
    ["bench", 600],
    ["birdbath", 1200],
    ["lantern", 1600]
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
