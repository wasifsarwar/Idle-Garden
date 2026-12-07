// The server rules independently check these same bounds. The account wallet is authoritative.
const SPECIES = ["daisy","pansy","tulip","sunflower"];
const FLOW = ["harvest","idle","buy","upgrade","sell","reward"];
const PRICE = [800,1200,2200,4000];
const PAY = [200,500,800,1400];
const RATE = [1,3,5,8];
const FASTEST_BLOOM = [3,7,10,14];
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
    if (!stock[name] || !Number.isInteger(level) || level<1 || level>5)
      throw accountingError("Unknown flower or upgrade in this garden.");
    const bucket=stock[name];
    bucket[0]++; bucket[1]+=level; bucket[2]+=2+(level*(level-1))/2;
  }
  stock.pines=(data.trees || []).length;
  stock.land=data.ground.length;
  stock.paths=data.ground.filter(r=>r[2]==="path").length;
  stock.cottages=data.ground.filter(r=>r[2]==="cottage").length;
  return stock;
}
function assetValue(s) {
  return 400*s.land+200*s.paths+1800*s.pines+3600*s.cottages+
    SPECIES.reduce((n,k,i)=>n+s[k][2]*PRICE[i]/2,0);
}
function units(s) {return SPECIES.reduce((n,k)=>n+s[k][1],0);}
function rate(s) {return s.pines*2+SPECIES.reduce((n,k,i)=>n+s[k][1]*RATE[i],0);}
function burst(s) {return SPECIES.reduce((n,k,i)=>n+s[k][1]*FASTEST_BLOOM[i],0);}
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
export function normalizeGuestOpening(raw) {
  const d=parse(raw);
  d.cash=Math.min(d.cash,GUEST_OPENING_LIMIT);
  d.flows=zero(FLOW); d.picks=zero(SPECIES); d.active_seconds=0; d.away_windows=0;
  return encode(d);
}
// Project the detailed game state into a small Firestore certificate. Rules can validate
// this in one atomic document under their 1,000-expression limit. On load, recompute the
// complete projection so a layout or detailed wallet inconsistent with it cannot open.
function certificate(w) {
  const s=w.stock, f=w.flow;
  const units=SPECIES.map(k=>s[k][1]);
  return {cash:w.cash,spent:f.buy+f.upgrade,idle:f.idle,paid:f.harvest,sold:f.sell,reward:f.reward,
    picks:SPECIES.map(k=>w.picks[k]),units,slots:units.reduce((a,b)=>a+b,0),
    assets:assetValue(s),rate:s.pines*2+units.reduce((v,n,i)=>v+n*RATE[i],0),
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
    credit:Object.fromEntries(SPECIES.map((s,i)=>[s,stock[s][1]*FASTEST_BLOOM[i]])),
    reserve:burst(stock),at:d.time,origin:d.time,started:stamp,claimed:d.goal_claimed,active:d.active_seconds||0,away:d.away_windows||0};
}
function accountStep(old,d) {
  const stock=layout(d),f=tally(d.flows,FLOW),p=tally(d.picks,SPECIES);
  const elapsed=d.time-old.at,spend=f.buy+f.upgrade-old.flow.buy-old.flow.upgrade;
  if(elapsed<0 || FLOW.some(k=>f[k]<old.flow[k]) || SPECIES.some(k=>p[k]<old.picks[k]))
    throw accountingError("The device garden is older than the account wallet.");
  const expected=old.cash+net(f)-net(old.flow);
  if(d.cash!==expected || assetValue(stock)-assetValue(old.stock)+2*(f.sell-old.flow.sell)>spend)
    throw accountingError("This balance or purchase is unsupported by the account’s earnings.");
  const credit={};
  for(const [i,k] of SPECIES.entries()) {
    // Purchased and sold within a checkpoint is possible. Spending bounds transient capacity.
    const peak=Math.min(MAX_FLOWER_UNITS, Math.max(old.stock[k][1],stock[k][1])+Math.floor(spend/(PRICE[i]/2)));
    const extraLevels=Math.floor((f.upgrade-old.flow.upgrade)/(PRICE[i]/2));
    const upgradeCredit=Math.min(4*old.credit[k],extraLevels*FASTEST_BLOOM[i]);
    const remaining=old.credit[k]+upgradeCredit+elapsed*peak-(p[k]-old.picks[k])*FASTEST_BLOOM[i];
    if (remaining<0) throw accountingError("The harvest exceeds available bloom time.");
    credit[k]=Math.min(remaining,stock[k][1]*FASTEST_BLOOM[i]);
  }
  // The aggregate reserve replenishes once per garden. A transient purchase cannot
  // recharge the same investment separately for all four species.
  const peakUnits=Math.min(MAX_FLOWER_UNITS, Math.max(units(old.stock),units(stock))+Math.floor(spend/400));
  const work=SPECIES.reduce((n,k,i)=>n+(p[k]-old.picks[k])*FASTEST_BLOOM[i],0);
  const available=old.reserve+Math.min(4*old.reserve,Math.floor(spend/20))+elapsed*peakUnits-work;
  if(available<0) throw accountingError("The harvest exceeds the island’s production time.");
  const reserve=Math.min(burst(stock),available);
  const maxRate=Math.min(MAX_IDLE_RATE, Math.max(rate(stock),rate(old.stock))+Math.floor(spend/100));
  const active=d.active_seconds||0, away=d.away_windows||0;
  const played=active-old.active, absences=away-old.away;
  if(!Number.isSafeInteger(played) || !Number.isSafeInteger(absences) || played<0 || absences<0 ||
    played+11*absences>elapsed || f.idle-old.flow.idle>Math.min(elapsed,played+28800*absences)*maxRate)
    throw accountingError("The idle earnings exceed this checkpoint’s time allowance.");
  const payout=SPECIES.reduce((sum,k,i)=>sum+(p[k]-old.picks[k])*PAY[i],0);
  const credited=["idle","harvest","reward","sell"].reduce((a,k)=>a+f[k]-old.flow[k],0);
  if((f.harvest-old.flow.harvest!==payout && old.cash+credited<MAX_MONEY) || f.harvest-old.flow.harvest>payout)
    throw accountingError("The harvest payment exceeds the recorded flowers.");
  const reward=f.reward-old.flow.reward;
  if (f.reward>1000 || (old.claimed ? (!d.goal_claimed || reward!==0) : (!d.goal_claimed && reward!==0)))
    throw accountingError("The path reward can only be collected once.");
  return {...old,cash:d.cash,stock,flow:f,picks:p,credit,reserve,at:d.time,claimed:d.goal_claimed,active,away};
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
    d.cash=Math.min(d.cash,GUEST_OPENING_LIMIT); d.flows=zero(FLOW); d.picks=zero(SPECIES); d.active_seconds=0; d.away_windows=0;
    wallet=opening(d,stamp);
  }
  return envelope(record,wallet,encode(d),mutation,stamp);
}
export function mergeWalletForLayout(record,deviceRaw) {
  const cloud=parse(readGardenCheckpoint(record)), local=parse(deviceRaw);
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
  if(!cloud.goal_claimed && JSON.parse(deviceRaw).goal_claimed && local.goal_ready) {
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
