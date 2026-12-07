import {
  mergeWalletForLayout, normalizeGuestOpening, readGardenCheckpoint, rebaseAfterCheckpoint
} from "./economy.js";

function walletChanged(before, after) {
  if (before === after) return false;
  const pending = JSON.parse(before);
  const committed = JSON.parse(after);
  function changed(keys, a, b) {
    return keys.some(key => (a[key] || 0) !== (b[key] || 0));
  }
  if (changed(["cash", "active_seconds", "away_windows"], pending, committed)) return true;
  return ["flows", "picks"].some(field => {
    const a = pending[field] || {};
    const b = committed[field] || {};
    return changed([...Object.keys(a), ...Object.keys(b)], a, b);
  });
}

export function createGardenSync({records, cachePrefix, checkpointMs, apply, guestSave, setNotice, render}) {
  // Each account switch invalidates all outstanding reads, commits and retries.
  let epoch = 0;
  let user;
  let cache;
  let timer;
  let conflict;
  let error = "";
  let syncing = false;
  let opening = false;

  function persist() {
    if (!user || !cache) return;
    try {
      localStorage.setItem(cachePrefix + user.uid, JSON.stringify(cache));
    } catch {
      setNotice("Browser storage is full. Keep the game open until cloud sync completes.");
    }
  }

  function readCache(uid) {
    try {
      const row = JSON.parse(localStorage.getItem(cachePrefix + uid));
      if (row && Number.isSafeInteger(row.rev) && row.rev >= 0 &&
          typeof row.raw === "string" && row.raw.length <= 24000) return row;
    } catch { /* The Godot save remains available on this device. */ }
    return null;
  }

  function schedule() {
    if (timer || !cache?.dirty || conflict || error) return;
    timer = setTimeout(() => {
      timer = null;
      void flush();
    }, checkpointMs);
  }

  function queue(uid, raw) {
    if (uid !== user?.uid || !cache || raw === cache.raw) return;
    cache.raw = raw;
    cache.dirty = true;
    persist();
    schedule();
    render();
  }

  function acknowledge(uid, pending, outcome) {
    let raw = cache.raw;
    if (walletChanged(pending.raw, outcome.raw)) {
      // Preserve edits made while the corrected balance was in flight.
      const corrected = raw === pending.raw ? outcome.raw : rebaseAfterCheckpoint(pending.raw, outcome.raw, raw);
      raw = apply(uid, corrected);
    } else if (raw === pending.raw) {
      raw = outcome.raw;
    }
    Object.assign(cache, {raw, rev: outcome.rev, pending: null, dirty: raw !== outcome.raw});
    persist();
  }

  async function recoverCommit(attempt, uid, failure) {
    if (failure.code !== "permission-denied" && !failure.code?.startsWith("garden/")) {
      setNotice("Saved on this device. Cloud sync will retry when connected.");
      return;
    }
    try {
      const latest = await records.read(uid);
      if (attempt !== epoch) return;
      if (latest) {
        conflict = latest;
        setNotice("Your changes could not be verified. Open your cloud garden or try applying this layout to its balance.");
      } else {
        error = "The cloud could not verify this first save. Your device still holds the garden.";
      }
    } catch {
      if (attempt === epoch) error = "Cloud access is unavailable. Your device still holds the garden.";
    }
  }

  async function flush() {
    if (!user || !cache?.dirty || syncing || conflict || error || opening) return;
    const attempt = epoch;
    const {uid} = user;
    const pending = cache.pending || {op: crypto.randomUUID(), raw: cache.raw, base: cache.rev};
    cache.pending = pending;
    persist();
    syncing = true;
    setNotice("");
    render();
    try {
      const outcome = await records.commit(uid, pending);
      if (attempt !== epoch) return;
      if ("conflict" in outcome) {
        if (outcome.conflict) conflict = outcome.conflict;
        else error = "Cloud save missing. Reconnect before syncing.";
      } else {
        acknowledge(uid, pending, outcome);
      }
    } catch (failure) {
      if (attempt === epoch) await recoverCommit(attempt, uid, failure);
    } finally {
      if (attempt === epoch) {
        syncing = false;
        // Another device saved first. Apply the player's choice to that newer revision.
        if (pending.choice !== undefined && conflict?.revision > pending.base) {
          resolveConflict(pending.choice);
        } else {
          schedule();
          render();
        }
      }
    }
  }

  async function activate(nextUser) {
    const attempt = ++epoch;
    clearTimeout(timer);
    timer = null;
    user = nextUser;
    cache = null;
    conflict = null;
    error = "";
    syncing = false;
    opening = true;
    setNotice("");
    render();

    let promoted = false;
    try {
      if (!nextUser) {
        apply("", "");
        return;
      }
      const {uid} = nextUser;
      let row = readCache(uid);
      let cloud;
      try {
        cloud = await records.read(uid);
      } catch (failure) {
        if (failure.code === "permission-denied") throw new Error("Cloud access is unavailable. Your garden is safe on this device.");
        if (!row) throw new Error("Connect to the internet to open this account’s garden for the first time.");
      }
      if (attempt !== epoch) return;

      if (cloud && !cloud.wallet) {
        // A legacy client may have lost its reply after its last successful commit.
        if (row?.pending && row.pending.op === cloud.mutation && row.raw === row.pending.raw) row = null;
        cloud = await records.promote(uid);
        if (attempt !== epoch) return;
        if (!cloud?.wallet) throw new Error("The cloud garden changed during migration. Reconnect to open it.");
        promoted = true;
      }

      if (cloud && !row?.dirty) {
        row = {rev: cloud.revision, raw: readGardenCheckpoint(cloud), dirty: false};
      } else if (cloud && row.rev !== cloud.revision && cloud.mutation !== row.pending?.op) {
        conflict = cloud;
      }
      if (!row) {
        const guest = guestSave();
        if (!guest) throw new Error("Your garden is still opening. Try Sync now in a moment.");
        row = {rev: 0, raw: normalizeGuestOpening(guest), dirty: true};
      }

      const raw = apply(uid, row.raw);
      cache = row;
      if (raw !== row.raw) {
        cache.raw = raw;
        cache.dirty = true;
      }
      persist();
    } catch (failure) {
      if (attempt === epoch) error = failure.message;
    } finally {
      if (attempt === epoch) {
        opening = false;
        render();
        if (cache?.dirty && (promoted || cache.rev === 0 || cache.pending)) void flush();
        else schedule();
      }
    }
  }

  function resolveConflict(useCloud) {
    if (!conflict || !cache || !user) return;
    try {
      const accepted = readGardenCheckpoint(conflict);
      const chosen = useCloud ? accepted : mergeWalletForLayout(conflict, cache.raw);
      const raw = apply(user.uid, chosen);
      const dirty = raw !== accepted;
      // The checkpoint carries the choice, so it still applies if the cloud changes before the save lands.
      const pending = dirty ? {op: crypto.randomUUID(), raw, base: conflict.revision, choice: useCloud} : null;
      Object.assign(cache, {raw, rev: conflict.revision, dirty, pending});
      conflict = null;
      setNotice("");
      persist();
      void flush();
    } catch (failure) {
      setNotice(failure.message);
    }
    render();
  }

  return {
    activate, queue, flush, resolveConflict,
    get state() { return {user, cache, conflict, error, opening, syncing}; }
  };
}
