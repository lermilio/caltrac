const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const { OWNER_AUTH_UID, OWNER_DATA_UID, ownerOnly } = require('../owner_access');

class HttpsError extends Error {
  constructor(code, message) { super(message); this.code = code; }
}
const owner = { auth: { uid: OWNER_AUTH_UID } };

test('signed-out callers are rejected even when supplying the owner ID', async () => {
  let calls = 0;
  const handler = ownerOnly(() => { calls++; }, { HttpsError });
  for (const context of [undefined, {}, { auth: null }]) {
    await assert.rejects(handler({ userId: OWNER_DATA_UID }, context), { code: 'unauthenticated' });
  }
  assert.equal(calls, 0);
});

test('another authenticated account cannot claim the owner ID', async () => {
  let calls = 0;
  const handler = ownerOnly(() => { calls++; }, { HttpsError });
  for (const uid of ['stranger', OWNER_DATA_UID]) {
    await assert.rejects(handler({ userId: OWNER_DATA_UID }, { auth: { uid } }), { code: 'permission-denied' });
  }
  assert.equal(calls, 0);
});

test('the owner cannot target a different user through direct or nested data', async () => {
  const handler = ownerOnly(() => assert.fail('Must not reach handler'), { HttpsError });
  for (const userId of ['stranger', OWNER_AUTH_UID]) {
    for (const data of [{ userId }, { data: { userId } }]) {
      await assert.rejects(handler(data, owner), { code: 'permission-denied' });
    }
  }
});

test('the verified Auth UID maps to the existing data path when the client omits it', async () => {
  assert.notEqual(OWNER_AUTH_UID, OWNER_DATA_UID);
  const verifiedAccount = { auth: { uid: 'e2aPtNbtaDSQZVcoRyCI5S49r0h2' } };
  const handler = ownerOnly((data, context) => {
    assert.equal(context, verifiedAccount);
    return data;
  }, { HttpsError });
  assert.equal(verifiedAccount.auth.uid, OWNER_AUTH_UID);
  assert.deepEqual(await handler({ calories: 200 }, verifiedAccount), {
    calories: 200, userId: 'e2aPNbtabDSQZVcoRyCIS549reh2',
  });
});

test('existing direct and nested payloads still work for the owner', async () => {
  const data = { userId: OWNER_DATA_UID, entryData: { id: 'meal' } };
  const handler = ownerOnly((payload) => payload, { HttpsError });
  assert.deepEqual(await handler(data, owner), data);
  assert.deepEqual(await handler({ data }, owner), data);
});

test('malformed owner payloads are rejected', async () => {
  const handler = ownerOnly(() => assert.fail('Must not reach handler'), { HttpsError });
  for (const data of ['invalid', [], { data: [] }]) {
    await assert.rejects(handler(data, owner), { code: 'invalid-argument' });
  }
});

test('business errors propagate through the owner guard', async () => {
  const error = new Error('Write failed');
  const handler = ownerOnly(async () => { throw error; }, { HttpsError });
  await assert.rejects(handler({}, owner), (actual) => actual === error);
});

// Load the real entry point with SDK substitutes. No dotenv, Firebase, or HTTP
// module is initialized. This verifies that every exported callable is guarded.
function loadCallables() {
  const forbidden = () => assert.fail('Unauthorized request reached a dependency');
  const modules = {
    'firebase-functions': { https: { onCall: (handler) => handler, HttpsError } },
    'firebase-admin': { initializeApp() {}, firestore: () => ({ collection: forbidden }) },
    './owner_access': { ownerOnly },
    './food_entry_log': { addFoodEntry: forbidden },
    './whoop_calories': { createWhoopService: () => ({ fetchWhoopCalories: forbidden }) },
    axios: { get: forbidden, post: forbidden },
    dotenv: { config() {} },
    'firebase-functions/params': { defineString: () => ({ value: forbidden }) },
  };
  const exports = {};
  vm.runInNewContext(fs.readFileSync(path.join(__dirname, '../index.js'), 'utf8'), {
    exports,
    require(name) {
      assert.ok(Object.hasOwn(modules, name), `Unexpected dependency: ${name}`);
      return modules[name];
    },
  });
  return exports;
}

for (const name of ['addEntryLog', 'addWeightLog', 'fetchWhoopCalories', 'exchangeWhoopCode']) {
  test(`${name} denies signed-out, non-owner, and mismatched-path requests before accessing services`, async () => {
    const handlers = loadCallables();
    await assert.rejects(handlers[name]({ userId: OWNER_DATA_UID }, {}), { code: 'unauthenticated' });
    for (const uid of ['stranger', OWNER_DATA_UID]) {
      await assert.rejects(handlers[name]({ userId: OWNER_DATA_UID }, { auth: { uid } }), { code: 'permission-denied' });
    }
    await assert.rejects(handlers[name]({ userId: 'stranger' }, owner), { code: 'permission-denied' });
  });
}
