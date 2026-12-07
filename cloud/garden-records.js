import {doc, getDoc, runTransaction, serverTimestamp} from "firebase/firestore/lite";
import {makeGardenCheckpoint, readGardenCheckpoint} from "./economy.js";

// Promote the exact server-held island before considering an older device's inventory.
function promoteLegacy(tx, ref, record, mutation) {
  const promoted = makeGardenCheckpoint(record, record.snapshot, mutation, serverTimestamp());
  tx.set(ref, promoted);
  return promoted;
}

export function createGardenRecords(db) {
  const garden = uid => doc(db, "gardens", uid);

  async function read(uid) {
    return (await getDoc(garden(uid))).data();
  }

  function promote(uid) {
    const ref = garden(uid);
    const mutation = crypto.randomUUID();
    return runTransaction(db, async tx => {
      const record = (await tx.get(ref)).data();
      return record && !record.wallet ? promoteLegacy(tx, ref, record, mutation) : record;
    });
  }

  function commit(uid, pending) {
    const ref = garden(uid);
    return runTransaction(db, async tx => {
      const record = (await tx.get(ref)).data();
      if (record && !record.wallet) {
        return {conflict: promoteLegacy(tx, ref, record, crypto.randomUUID())};
      }
      if (record?.mutation === pending.op) {
        // The previous attempt committed and its reply was lost.
        return {rev: record.revision, raw: readGardenCheckpoint(record)};
      }
      if ((record?.revision || 0) !== pending.base) return {conflict: record};

      const next = makeGardenCheckpoint(record || null, pending.raw, pending.op, serverTimestamp());
      tx.set(ref, next);
      return {rev: next.revision, raw: readGardenCheckpoint(next)};
    });
  }

  return {read, promote, commit};
}
