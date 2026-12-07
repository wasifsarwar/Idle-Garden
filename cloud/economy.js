// The server rules independently check these same bounds. The account wallet is authoritative.
// Keep the family order stable: the Firestore proof stores weighted picks in this order.
const FLOWERS = {
  daisy:     { price: 800,  payout: 200,  idleRate: 1, fastestBloom: 3 },
  pansy:     { price: 1200, payout: 500,  idleRate: 3, fastestBloom: 7 },
  tulip:     { price: 2200, payout: 800,  idleRate: 5, fastestBloom: 10 },
  sunflower: { price: 4000, payout: 1400, idleRate: 8, fastestBloom: 14 }
};
const SPECIES = Object.keys(FLOWERS);
const FLOW = ["harvest", "idle", "buy", "upgrade", "sell", "reward"];
const DECOR_PRICE = new Map([
  ["bench", 600], ["birdbath", 1200], ["lantern", 1600], ["fountain", 2000], ["coffee", 1500], ["lamp", 2500]
]);
const LAMP_PRICE = DECOR_PRICE.get("lamp");
const MAX_TILES = 13 * 13;
const MAX_FLOWER_UNITS = MAX_TILES * 5;
const MAX_IDLE_RATE = MAX_FLOWER_UNITS * 8;
const MAX_MONEY = 9_000_000_000_000;
export const GUEST_OPENING_LIMIT = 10_000;

const zero = keys => Object.fromEntries(keys.map(key => [key, 0]));
const accountingError = message => Object.assign(new Error(message), {code: "garden/cash-mismatch"});

function tally(data, keys) {
  const result = {};
  for (const key of keys) {
    const value = data?.[key] ?? 0;
    if (!Number.isSafeInteger(value) || value < 0) throw accountingError("Invalid garden earnings record.");
    result[key] = value;
  }
  return result;
}

function layout(garden) {
  const upgrades = new Map((garden.upgrades || []).map(([x, z, level]) => [x + "," + z, level]));
  // Firestore stores [pot count, total levels, value in half-price units] for each family.
  const stock = Object.fromEntries(SPECIES.map(family => [family, [0, 0, 0]]));
  for (const [x, z, , family = "daisy"] of garden.pots) {
    const level = upgrades.get(x + "," + z) || 1;
    if (!Object.hasOwn(FLOWERS, family) || !Number.isInteger(level) || level < 1 || level > 5) {
      throw accountingError("Unknown flower or upgrade in this garden.");
    }
    const familyStock = stock[family];
    familyStock[0]++;
    familyStock[1] += level;
    familyStock[2] += 2 + (level * (level - 1)) / 2;
  }

  stock.pines = (garden.trees || []).length;
  stock.land = garden.ground.length;
  stock.paths = 0;
  stock.cottages = 0;
  let bridges = 0;
  for (const tile of garden.ground) {
    if (tile[2] === "path") stock.paths++;
    if (tile[2] === "cottage") stock.cottages++;
    if (tile[2] === "bridge") bridges++;
  }

  // Omit fields a garden doesn't use so previously verified wallets compare identically.
  // A bridge spans water, so it isn't land.
  if (bridges) {
    stock.land -= bridges;
    stock.bridges = bridges;
  }
  if (garden.decor?.length) {
    stock.decor = 0;
    for (const [, , kind] of garden.decor) {
      if (!DECOR_PRICE.has(kind)) throw accountingError("Unknown garden furnishing.");
      stock.decor += DECOR_PRICE.get(kind);
      if (kind === "lamp") stock.lamps = (stock.lamps || 0) + 1;
    }
  }
  return stock;
}

function assetValue(stock) {
  const flowers = SPECIES.reduce((value, family) => value + stock[family][2] * FLOWERS[family].price / 2, 0);
  return 400 * stock.land + 200 * stock.paths + 600 * (stock.bridges || 0) + 1800 * stock.pines +
    3600 * stock.cottages + (stock.decor || 0) + flowers;
}

function pots(stock) {
  return SPECIES.reduce((total, family) => total + stock[family][0], 0);
}

function units(stock) {
  return SPECIES.reduce((total, family) => total + stock[family][1], 0);
}

function rate(stock) {
  return stock.pines * 2 + SPECIES.reduce((total, family) => total + stock[family][1] * FLOWERS[family].idleRate, 0);
}

// A lamp lights the pots on its four neighbouring tiles, and a lit harvest yields one more
// weighted pick in the same bloom time. Lamps move freely, so only their count is verified.
function lit(potCount, lamps) {
  return Math.min(potCount, 4 * lamps);
}

// The bloom seconds that every ripe flower can deliver at once. A lit pot adds at most a
// sunflower's 14 seconds.
function burst(stock) {
  const ripe = SPECIES.reduce((total, family) => total + stock[family][1] * FLOWERS[family].fastestBloom, 0);
  return ripe + 14 * lit(pots(stock), stock.lamps || 0);
}

function familyBurst(stock, family) {
  const [potCount, levels] = stock[family];
  return (levels + lit(potCount, stock.lamps || 0)) * FLOWERS[family].fastestBloom;
}

function net(flow) {
  return flow.idle + flow.harvest + flow.reward + flow.sell - flow.buy - flow.upgrade;
}

function parse(raw) {
  if (typeof raw !== "string" || raw.length > 24000) throw accountingError("Invalid garden save size.");
  const garden = JSON.parse(raw);
  if (!Number.isSafeInteger(garden.cash) || garden.cash < 0 || garden.cash > MAX_MONEY ||
      !Number.isSafeInteger(garden.time) || !Array.isArray(garden.ground) || !Array.isArray(garden.pots)) {
    throw accountingError("Invalid garden save.");
  }
  return garden;
}

// Firestore checks the opening cash field against the structured balance.
function encode(garden) {
  return JSON.stringify({cash: garden.cash, ...garden});
}

function equal(left, right) {
  if (left === right) return true;
  if (!left || !right || typeof left !== "object" || typeof right !== "object") return false;
  const keys = Object.keys(left);
  return keys.length === Object.keys(right).length && keys.every(key => equal(left[key], right[key]));
}

function resetGuestEarnings(garden) {
  garden.cash = Math.min(garden.cash, GUEST_OPENING_LIMIT);
  garden.flows = zero(FLOW);
  garden.picks = zero(SPECIES);
  garden.active_seconds = 0;
  garden.away_windows = 0;
}

export function normalizeGuestOpening(raw) {
  const garden = parse(raw);
  resetGuestEarnings(garden);
  return encode(garden);
}

// Project the detailed game state into a small Firestore certificate. Rules can validate
// this in one atomic document under their 1,000-expression limit. On load, recompute the
// complete projection so a layout or detailed wallet inconsistent with it cannot open.
function certificate(wallet) {
  const {stock, flow} = wallet;
  const units = SPECIES.map(family => stock[family][1]);
  return {
    cash: wallet.cash, spent: flow.buy + flow.upgrade, idle: flow.idle, paid: flow.harvest,
    sold: flow.sell, reward: flow.reward, picks: SPECIES.map(family => wallet.picks[family]),
    units, slots: units.reduce((sum, count) => sum + count, 0),
    assets: assetValue(stock), rate: rate(stock), ...(stock.lamps && {lamps: stock.lamps}),
    reserve: wallet.reserve, claimed: wallet.claimed,
    at: wallet.at, origin: wallet.origin, started: wallet.started, active: wallet.active, away: wallet.away
  };
}

function changes(previous, next) {
  return {
    spend: next.spent - previous.spent, idle: next.idle - previous.idle,
    pay: next.paid - previous.paid, sell: next.sold - previous.sold, prize: next.reward - previous.reward,
    picks: next.picks.map((count, index) => count - previous.picks[index]), dt: next.at - previous.at,
    active: next.active - previous.active, away: next.away - previous.away
  };
}

function envelope(record, wallet, raw, mutation, updatedAt) {
  const proof = certificate(wallet);
  return {
    revision: (record?.revision || 0) + 1, snapshot: raw, wallet, proof,
    delta: record?.proof ? changes(record.proof, proof) : null, mutation, updatedAt
  };
}

export function readGardenCheckpoint(record) {
  if (!record?.wallet) {
    if (record?.proof) throw accountingError("The cloud wallet is incomplete.");
    return record.snapshot;
  }
  const garden = parse(record.snapshot);
  const wallet = record.wallet;
  const matches = equal(certificate(wallet), record.proof) &&
    garden.cash === wallet.cash && garden.time === wallet.at && garden.goal_claimed === wallet.claimed &&
    (garden.active_seconds || 0) === wallet.active && (garden.away_windows || 0) === wallet.away &&
    equal(layout(garden), wallet.stock) && equal(tally(garden.flows, FLOW), wallet.flow) &&
    equal(tally(garden.picks, SPECIES), wallet.picks);
  if (!matches) throw accountingError("The cloud garden does not match its verified wallet.");
  return record.snapshot;
}

function opening(garden, stamp) {
  const stock = layout(garden);
  const credit = Object.fromEntries(SPECIES.map(family => [family, familyBurst(stock, family)]));
  return {
    cash: garden.cash, stock, flow: tally(garden.flows, FLOW), picks: tally(garden.picks, SPECIES), credit,
    reserve: burst(stock), at: garden.time, origin: garden.time, started: stamp,
    claimed: garden.goal_claimed, active: garden.active_seconds || 0, away: garden.away_windows || 0
  };
}

// A checkpoint may include buying, harvesting and selling the same pot or lamp. Spending
// bounds the capacity we could have used between the two saved layouts, including the
// pots that lamps bought since the last save could light.
function harvestAllowance(previous, stock, flow, picks, elapsed, spent) {
  const credit = {};
  const upgrades = flow.upgrade - previous.flow.upgrade;
  const savedLamps = previous.stock.lamps || 0;
  const addedLamps = Math.floor(spent / LAMP_PRICE);
  let bloomSecondsUsed = 0;
  let payout = 0;

  for (const family of SPECIES) {
    const {price, fastestBloom, payout: pricePerPick} = FLOWERS[family];
    const picksSinceSave = picks[family] - previous.picks[family];
    const knownPots = Math.max(previous.stock[family][0], stock[family][0]);
    const knownLevels = Math.max(previous.stock[family][1], stock[family][1]);
    const peakLevels = Math.min(MAX_FLOWER_UNITS, knownLevels + Math.floor(spent / (price / 2)));
    const peakLit = lit(Math.min(MAX_TILES, knownPots + Math.floor(spent / price)), savedLamps + addedLamps);
    const addedLevels = Math.floor(upgrades / (price / 2));
    const upgradeCredit = Math.min(4 * previous.credit[family], addedLevels * fastestBloom);
    // A new lamp beside ripe flowers adds one pick to each of up to four pending harvests.
    const lampCredit = Math.min(previous.credit[family], 4 * addedLamps * fastestBloom);
    const timeUsed = picksSinceSave * fastestBloom;
    const remaining = previous.credit[family] + upgradeCredit + lampCredit + elapsed * (peakLevels + peakLit) - timeUsed;
    if (remaining < 0) throw accountingError("The harvest exceeds available bloom time.");

    credit[family] = Math.min(remaining, familyBurst(stock, family));
    bloomSecondsUsed += timeUsed;
    payout += picksSinceSave * pricePerPick;
  }

  // The shared reserve prevents claiming the same temporary capacity for every family. Each
  // 400 cents spent between the saves adds at most one level or one lit pot to the island.
  const knownUnits = Math.max(units(previous.stock), units(stock));
  const knownLit = lit(Math.max(pots(previous.stock), pots(stock)), savedLamps);
  const peakUnits = Math.min(MAX_FLOWER_UNITS, knownUnits + knownLit + Math.floor(spent / 400));
  const addedReserve = Math.min(4 * previous.reserve, Math.floor(spent / 20));
  const available = previous.reserve + addedReserve + elapsed * peakUnits - bloomSecondsUsed;
  if (available < 0) throw accountingError("The harvest exceeds the island’s production time.");
  return {credit, reserve: Math.min(burst(stock), available), payout};
}

function validateIdleIncome(previous, stock, spent, elapsed, active, away, idleIncome) {
  const played = active - previous.active;
  const absences = away - previous.away;
  const peakRate = Math.min(MAX_IDLE_RATE, Math.max(rate(stock), rate(previous.stock)) + Math.floor(spent / 100));
  const creditedSeconds = Math.min(elapsed, played + 8 * 3600 * absences);

  // Short pauses (ten seconds or fewer) are counted as active time by the game.
  if (!Number.isSafeInteger(played) || !Number.isSafeInteger(absences) || played < 0 ||
      absences < 0 || played + 11 * absences > elapsed || idleIncome > creditedSeconds * peakRate) {
    throw accountingError("The idle earnings exceed this checkpoint’s time allowance.");
  }
}

function accountStep(previous, garden) {
  const stock = layout(garden);
  const flow = tally(garden.flows, FLOW);
  const picks = tally(garden.picks, SPECIES);
  const elapsed = garden.time - previous.at;
  const spent = flow.buy + flow.upgrade - previous.flow.buy - previous.flow.upgrade;

  if (elapsed < 0 || FLOW.some(key => flow[key] < previous.flow[key]) ||
      SPECIES.some(key => picks[key] < previous.picks[key])) {
    throw accountingError("The device garden is older than the account wallet.");
  }

  const expectedCash = previous.cash + net(flow) - net(previous.flow);
  const assetGrowth = assetValue(stock) - assetValue(previous.stock);
  const saleProceeds = flow.sell - previous.flow.sell;
  if (garden.cash !== expectedCash || assetGrowth + 2 * saleProceeds > spent) {
    throw accountingError("This balance or purchase is unsupported by the account’s earnings.");
  }

  const {credit, reserve, payout} = harvestAllowance(previous, stock, flow, picks, elapsed, spent);
  const active = garden.active_seconds || 0;
  const away = garden.away_windows || 0;
  validateIdleIncome(previous, stock, spent, elapsed, active, away, flow.idle - previous.flow.idle);

  const credited = ["idle", "harvest", "reward", "sell"].reduce((total, key) => total + flow[key] - previous.flow[key], 0);
  const harvested = flow.harvest - previous.flow.harvest;
  const clippedAtWalletLimit = previous.cash + credited >= MAX_MONEY;
  if (harvested > payout || (harvested !== payout && !clippedAtWalletLimit)) {
    throw accountingError("The harvest payment exceeds the recorded flowers.");
  }

  const rewardDelta = flow.reward - previous.flow.reward;
  if (flow.reward > 1000 || (previous.claimed && !garden.goal_claimed) ||
      ((previous.claimed || !garden.goal_claimed) && rewardDelta !== 0)) {
    throw accountingError("The path reward can only be collected once.");
  }

  return {...previous, cash: garden.cash, stock, flow, picks, credit, reserve,
    at: garden.time, claimed: garden.goal_claimed, active, away};
}

export function makeGardenCheckpoint(record, raw, mutation, stamp) {
  const garden = parse(raw);
  if (record?.wallet) {
    const wallet = accountStep(record.wallet, garden);
    return envelope(record, wallet, encode(garden), mutation, stamp);
  }
  if (record) {
    // Promote the stored snapshot byte-for-byte. Its server timestamp anchors the first absence.
    const previous = parse(record.snapshot);
    const wallet = opening(previous, record.updatedAt ?? stamp);
    wallet.legacyCash = previous.cash;
    return envelope(record, wallet, record.snapshot, mutation, stamp);
  }

  resetGuestEarnings(garden);
  return envelope(null, opening(garden, stamp), encode(garden), mutation, stamp);
}

export function mergeWalletForLayout(record, deviceRaw) {
  const cloud = parse(readGardenCheckpoint(record));
  const local = parse(deviceRaw);
  const deviceClaimedReward = local.goal_claimed;
  const localStock = layout(local);
  const cloudStock = layout(cloud);
  const extraAssets = Math.max(0, assetValue(localStock) - assetValue(cloudStock),
    400 * (units(localStock) - units(cloudStock)), 100 * (rate(localStock) - rate(cloudStock)),
    LAMP_PRICE * ((localStock.lamps || 0) - (cloudStock.lamps || 0)));
  if (extraAssets > cloud.cash) {
    throw accountingError("This layout costs more than the cloud balance can cover. Open the cloud garden to continue.");
  }

  local.flows = tally(cloud.flows, FLOW);
  local.flows.buy += extraAssets;
  local.picks = tally(cloud.picks, SPECIES);
  local.active_seconds = cloud.active_seconds || 0;
  local.away_windows = cloud.away_windows || 0;
  local.cash = cloud.cash - extraAssets;
  local.goal_claimed = cloud.goal_claimed;
  local.goal_ready = cloud.goal_ready || local.goal_ready;

  // Preserve a once-only reward the player claimed locally while offline.
  if (!cloud.goal_claimed && deviceClaimedReward && local.goal_ready) {
    const reward = Math.min(1000, MAX_MONEY - local.cash);
    local.goal_claimed = true;
    local.cash += reward;
    local.flows.reward += reward;
  }
  local.time = Math.max(cloud.time, local.time);
  return encode(local);
}

export function rebaseAfterCheckpoint(rawPending, rawCommitted, rawLatest) {
  const pending = parse(rawPending);
  const committed = parse(rawCommitted);
  const latest = parse(rawLatest);

  latest.cash += committed.cash - pending.cash;
  for (const field of ["active_seconds", "away_windows"]) {
    latest[field] = (latest[field] || 0) + (committed[field] || 0) - (pending[field] || 0);
  }
  if (latest.cash < 0 || latest.cash > MAX_MONEY) {
    throw accountingError("The latest purchase exceeds the verified balance.");
  }
  for (const [field, keys] of [["flows", FLOW], ["picks", SPECIES]]) {
    const rebased = tally(latest[field], keys);
    const before = tally(pending[field], keys);
    const after = tally(committed[field], keys);
    for (const key of keys) rebased[key] += after[key] - before[key];
    latest[field] = tally(rebased, keys);
  }
  return encode(latest);
}
