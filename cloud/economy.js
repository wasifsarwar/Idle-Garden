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
const DECOR_PRICE = new Map([["bench",600],["birdbath",1200],["lantern",1600]]);
const MAX_FLOWER_UNITS = 13*13*5;
const MAX_IDLE_RATE = MAX_FLOWER_UNITS*8;
const MAX_MONEY = 9_000_000_000_000;
export const GUEST_OPENING_LIMIT = 10000;
const zero = keys => Object.fromEntries(keys.map(k=>[k,0]));
const accountingError = (message) => Object.assign(new Error(message),{code:"garden/cash-mismatch"});

function tally(data, keys) {
  const result={};
  for (const key of keys) {
    const value=data?.[key] ?? 0;
    if (!Number.isSafeInteger(value) || value < 0) throw accountingError("Invalid garden earnings record.");
    result[key]=value;
  }
  return result;
}
function layout(data) {
  const levels=new Map((data.upgrades || []).map(([x,z,n])=>[x+","+z,n]));
  const stock=Object.fromEntries(SPECIES.map(k=>[k,[0,0,0]]));
  for(const [x,z,,name="daisy"] of data.pots) {
    const level=levels.get(x+","+z) || 1;
    if (!Object.hasOwn(FLOWERS, name) || !Number.isInteger(level) || level < 1 || level > 5)
      throw accountingError("Unknown flower or upgrade in this garden.");
    const bucket=stock[name];
    bucket[0]++; bucket[1]+=level; bucket[2]+=2+(level*(level-1))/2;
  }
  stock.pines=(data.trees || []).length;
  stock.land=data.ground.length;
  stock.paths=data.ground.filter(r=>r[2]==="path").length;
  stock.cottages=data.ground.filter(r=>r[2]==="cottage").length;
  // Omit the field for an unfurnished garden so previously verified wallets compare identically.
  if (data.decor?.length) {
    stock.decor=0;
    for (const [, , kind] of data.decor) {
      if (!DECOR_PRICE.has(kind)) throw accountingError("Unknown garden furnishing.");
      stock.decor+=DECOR_PRICE.get(kind);
    }
  }
  return stock;
}
function assetValue(s) {
  return 400*s.land+200*s.paths+1800*s.pines+3600*s.cottages+(s.decor || 0)+
    SPECIES.reduce((value, family) => value + s[family][2] * FLOWERS[family].price / 2, 0);
}
function units(s) {return SPECIES.reduce((n,k)=>n+s[k][1],0);}
function rate(s) {return s.pines*2+SPECIES.reduce((income, family) => income + s[family][1] * FLOWERS[family].idleRate, 0);}
function burst(s) {return SPECIES.reduce((seconds, family) => seconds + s[family][1] * FLOWERS[family].fastestBloom, 0);}
function net(f) {return f.idle+f.harvest+f.reward+f.sell-f.buy-f.upgrade;}
function parse(raw) {
  if (typeof raw!=="string" || raw.length>24000) throw accountingError("Invalid garden save size.");
  const d=JSON.parse(raw);
  if(!Number.isSafeInteger(d.cash) || d.cash<0 || d.cash>MAX_MONEY ||
    !Number.isSafeInteger(d.time) || !Array.isArray(d.ground) || !Array.isArray(d.pots))
    throw accountingError("Invalid garden save.");
  return d;
}
// Canonical first field lets Firestore bind the serialized cash to the structured balance.
function encode(data) {return JSON.stringify({cash:data.cash,...data});}
function equal(a,b) {
  if(a===b)return true;
  if(!a || !b || typeof a!=="object" || typeof b!=="object")return false;
  return Object.keys(a).length===Object.keys(b).length && Object.keys(a).every(k=>equal(a[k],b[k]));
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
function certificate(w) {
  const s=w.stock, f=w.flow;
  const units=SPECIES.map(k=>s[k][1]);
  return {cash:w.cash,spent:f.buy+f.upgrade,idle:f.idle,paid:f.harvest,sold:f.sell,reward:f.reward,
    picks:SPECIES.map(k=>w.picks[k]),units,slots:units.reduce((a,b)=>a+b,0),
    assets:assetValue(s),rate:rate(s),
    reserve:w.reserve,claimed:w.claimed,at:w.at,origin:w.origin,
    started:w.started,active:w.active,away:w.away};
}
function changes(a,b) {
  return {spend:b.spent-a.spent,idle:b.idle-a.idle,pay:b.paid-a.paid,sell:b.sold-a.sold,
    prize:b.reward-a.reward,picks:b.picks.map((n,i)=>n-a.picks[i]),dt:b.at-a.at,
    active:b.active-a.active,away:b.away-a.away};
}
function envelope(record,wallet,raw,mutation,updatedAt) {
  const proof=certificate(wallet);
  return {revision:(record?.revision||0)+1,snapshot:raw,wallet,proof,
    delta:record?.proof?changes(record.proof,proof):null,mutation,updatedAt};
}
export function readGardenCheckpoint(record) {
  if(!record?.wallet) {
    if(record?.proof) throw accountingError("The cloud wallet is incomplete.");
    return record.snapshot;
  }
  const d=parse(record.snapshot),w=record.wallet;
  if(!equal(certificate(w),record.proof) || d.cash!==w.cash || d.time!==w.at || d.goal_claimed!==w.claimed || (d.active_seconds || 0)!==w.active || (d.away_windows || 0)!==w.away ||
    !equal(layout(d),w.stock) || !equal(tally(d.flows,FLOW),w.flow) || !equal(tally(d.picks,SPECIES),w.picks))
    throw accountingError("The cloud garden does not match its verified wallet.");
  return record.snapshot;
}
function opening(d,stamp) {
  const stock=layout(d);
  return {cash:d.cash,stock,flow:tally(d.flows,FLOW),picks:tally(d.picks,SPECIES),
    credit:Object.fromEntries(SPECIES.map(family => [family, stock[family][1] * FLOWERS[family].fastestBloom])),
    reserve:burst(stock),at:d.time,origin:d.time,started:stamp,claimed:d.goal_claimed,active:d.active_seconds||0,away:d.away_windows||0};
}
// A checkpoint may include buying, harvesting and selling the same pot. Spending bounds
// the capacity we could have used between the two saved layouts.
function harvestAllowance(previous, stock, flow, picks, elapsed, spent) {
  const credit = {};
  const upgrades = flow.upgrade - previous.flow.upgrade;
  let bloomSecondsUsed = 0;
  let payout = 0;

  for (const family of SPECIES) {
    const {price, fastestBloom, payout: pricePerPick} = FLOWERS[family];
    const picksSinceSave = picks[family] - previous.picks[family];
    const knownLevels = Math.max(previous.stock[family][1], stock[family][1]);
    const peakLevels = Math.min(MAX_FLOWER_UNITS, knownLevels + Math.floor(spent / (price / 2)));
    const addedLevels = Math.floor(upgrades / (price / 2));
    const upgradeCredit = Math.min(4 * previous.credit[family], addedLevels * fastestBloom);
    const timeUsed = picksSinceSave * fastestBloom;
    const remaining = previous.credit[family] + upgradeCredit + elapsed * peakLevels - timeUsed;
    if (remaining < 0) throw accountingError("The harvest exceeds available bloom time.");

    credit[family] = Math.min(remaining, stock[family][1] * fastestBloom);
    bloomSecondsUsed += timeUsed;
    payout += picksSinceSave * pricePerPick;
  }

  // The shared reserve prevents claiming the same temporary capacity for every family.
  const peakUnits = Math.min(MAX_FLOWER_UNITS, Math.max(units(previous.stock), units(stock)) + Math.floor(spent / 400));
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
export function makeGardenCheckpoint(record,raw,mutation,stamp) {
  const d=parse(raw);
  let wallet;
  if(record?.wallet) {
    wallet=accountStep(record.wallet,d);
  } else if(record) {
    // Anchor migration to money already stored by the previous release. Local v4 copies
    // carry no verifiable incremental earnings; the original guest/device save remains intact.
    const prior=parse(record.snapshot);
    wallet=opening(prior,record.updatedAt ?? stamp);
    wallet.legacyCash=prior.cash;
    // Pin the old snapshot byte-for-byte before the game upgrades it or applies away
    // earnings. Old server commit time anchors the first absence across the upgrade.
    return envelope(record,wallet,record.snapshot,mutation,stamp);
  } else {
    // A new owner may arrive with guest play but no previous trusted history.
    // Guest onboarding already reset counters before switching to this account.
    resetGuestEarnings(d);
    wallet=opening(d,stamp);
  }
  return envelope(record,wallet,encode(d),mutation,stamp);
}
export function mergeWalletForLayout(record,deviceRaw) {
  const cloud=parse(readGardenCheckpoint(record)), local=parse(deviceRaw);
  const deviceClaimedReward = local.goal_claimed;
  const localStock=layout(local),cloudStock=layout(cloud);
  const extraAssets=Math.max(0,assetValue(localStock)-assetValue(cloudStock),
    400*(units(localStock)-units(cloudStock)),100*(rate(localStock)-rate(cloudStock)));
  if(extraAssets>cloud.cash) throw accountingError("This layout costs more than the cloud balance can cover. Open the cloud garden to continue.");
  local.flows=tally(cloud.flows,FLOW); local.flows.buy+=extraAssets;
  local.picks=tally(cloud.picks,SPECIES);
  local.active_seconds=cloud.active_seconds||0; local.away_windows=cloud.away_windows||0;
  local.cash=cloud.cash-extraAssets;
  local.goal_claimed=cloud.goal_claimed; local.goal_ready=cloud.goal_ready || local.goal_ready;
  // Honor a legitimate, once-only pending reward selected during conflict resolution.
  if (!cloud.goal_claimed && deviceClaimedReward && local.goal_ready) {
    const reward=Math.min(1000,MAX_MONEY-local.cash);
    local.goal_claimed=true; local.cash+=reward; local.flows.reward+=reward;
  }
  local.time=Math.max(cloud.time,local.time);
  return encode(local);
}
export function rebaseAfterCheckpoint(rawPending,rawCommitted,rawLatest) {
  const pending=parse(rawPending),committed=parse(rawCommitted),latest=parse(rawLatest);
  latest.cash+=committed.cash-pending.cash;
  for(const field of ["active_seconds","away_windows"]) latest[field]=(latest[field]||0)+(committed[field]||0)-(pending[field]||0);
  if(latest.cash<0 || latest.cash>MAX_MONEY) throw accountingError("The latest purchase exceeds the verified balance.");
  for(const [field,keys] of [["flows",FLOW],["picks",SPECIES]]) {
    const f=tally(latest[field],keys),p=tally(pending[field],keys),c=tally(committed[field],keys);
    for(const k of keys) f[k]+=c[k]-p[k];
    latest[field]=tally(f,keys);
  }
  return encode(latest);
}
