import assert from "node:assert/strict";
import test from "node:test";
import {createEmailLinkRequests} from "./email-link-requests.js";

function twoTabs() {
  const rows = new Map();
  const storage = () => ({
    getItem: key => rows.get(key),
    setItem: (key, value) => rows.set(key, value),
    removeItem: key => rows.delete(key)
  });
  const tab = () => createEmailLinkRequests("garden:email", storage);
  return {sender: tab(), callback: tab(), rows};
}

test("a callback can finish before the requesting tab receives Firebase's response", async () => {
  const {sender, callback} = twoTabs();
  const email = "player@example.test";
  let acknowledge;
  const sending = sender.send(email, "uid-a", () => new Promise(resolve => { acknowledge = resolve; }));

  const request = callback.read();
  assert.equal(request.email, email);
  assert.equal(request.uid, "uid-a");
  callback.clear(request);
  acknowledge();
  assert.equal(await sending, true);
  assert.deepEqual(sender.read(), {});
});

test("a rejected send releases the cooldown for an immediate retry", async () => {
  const {sender, callback} = twoTabs();
  const email = "player@example.test";
  await assert.rejects(sender.send(email, "", async () => { throw Error("offline"); }), /offline/);
  assert.deepEqual(callback.read(), {});
  assert.equal(await sender.send(email, "", async () => {}), true);
  assert.equal(await sender.send(email, "", () => assert.fail("duplicate delivery")), false);
});

test("late failures and callbacks preserve a newer email request", async () => {
  const {sender, callback} = twoTabs();
  let reject;
  const first = sender.send("first@example.test", "", () => new Promise((_, fail) => { reject = fail; }));
  const original = callback.read();
  callback.clear(original);
  await callback.send("next@example.test", "", async () => {});
  reject(Error("late failure"));
  await assert.rejects(first, /late failure/);
  callback.clear(original);
  assert.equal(sender.read().email, "next@example.test");
});

test("blocked browser storage still allows delivery and manual email confirmation", async () => {
  const requests = createEmailLinkRequests("email", () => { throw Error("storage unavailable"); });
  let delivered = false;
  assert.equal(await requests.send("player@example.test", "", async () => { delivered = true; }), true);
  assert.equal(delivered, true);
  assert.deepEqual(requests.read(), {});
});
