const test = require('node:test');
const assert = require('node:assert/strict');
const { HttpsError } = require('firebase-functions/v2').https;
const { addWeightEntry } = require('../weight_log');

const request = { userId: 'test-user', dateString: '2024-02-29', weight: 170.5 };
function store(initial) {
  let document = initial;
  let transactions = 0;
  const ref = {};
  const db = {
    collection(name) {
      assert.equal(name, 'users');
      return { doc(uid) {
        assert.equal(uid, 'test-user');
        return { collection(logs) {
          assert.equal(logs, 'weightLogs');
          return { doc(date) { assert.equal(date, request.dateString); return ref; } };
        } };
      } };
    },
    async runTransaction(callback) {
      transactions++;
      await callback({
        async get(actual) { assert.equal(actual, ref); return { exists: document !== undefined }; },
        set(actual, value) { assert.equal(actual, ref); document = value; },
      });
    },
  };
  return {
    db, read: () => document, transactions: () => transactions,
    save: (data = request) => addWeightEntry(data, {
      db, HttpsError, timestampFromDate: (date) => date.toISOString(),
    }),
  };
}

test('a positive decimal weight retains its value and calendar date', async () => {
  const database = store();
  await database.save();
  assert.deepEqual(database.read(), { weight: 170.5, date: '2024-02-29T00:00:00.000Z' });
});

test('invalid weights are rejected before a transaction starts', async () => {
  const database = store();
  for (const weight of [0, -1, NaN, Infinity, -Infinity, '170', '170abc', null, undefined, true]) {
    await assert.rejects(database.save({ ...request, weight }), { code: 'invalid-argument' });
  }
  assert.equal(database.transactions(), 0);
  assert.equal(database.read(), undefined);
});

test('an impossible date is rejected before a transaction starts', async () => {
  const database = store();
  await assert.rejects(database.save({ ...request, dateString: '2026-02-30' }), { code: 'invalid-argument' });
  assert.equal(database.transactions(), 0);
});

test('a duplicate date preserves the original weight', async () => {
  const original = { weight: 171, date: '2024-02-29T00:00:00.000Z' };
  const database = store(original);
  await assert.rejects(database.save(), { code: 'already-exists' });
  assert.deepEqual(database.read(), original);
});

test('database errors propagate to the caller', async () => {
  const database = store();
  const error = new Error('Save failed');
  database.db.runTransaction = async () => { throw error; };
  await assert.rejects(database.save(), (actual) => actual === error);
});
