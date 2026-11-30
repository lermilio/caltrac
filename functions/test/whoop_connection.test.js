const test = require('node:test');
const assert = require('node:assert/strict');
const { HttpsError } = require('firebase-functions/v2/https');
const { WHOOP_CONNECTED, whenWhoopConnected } = require('../whoop_connection');

test('the default disconnected switch prevents all handler work', async () => {
  assert.equal(WHOOP_CONNECTED, false);
  const handler = whenWhoopConnected(() => assert.fail('Must not run'), { HttpsError });
  await assert.rejects(handler({ whoopConnected: true }), { code: 'failed-precondition' });
});

test('a connected switch forwards data and the handler result', async () => {
  const data = { userId: 'dummy-user' };
  const context = {};
  const handler = whenWhoopConnected((actualData, actualContext) => {
    assert.equal(actualData, data);
    assert.equal(actualContext, context);
    return { calories_out: 123 };
  }, { HttpsError, connected: true });
  assert.deepEqual(await handler(data, context), { calories_out: 123 });
});

test('a connected handler failure reaches the caller', async () => {
  const error = new Error('Request failed');
  const handler = whenWhoopConnected(async () => { throw error; }, { HttpsError, connected: true });
  await assert.rejects(handler(), actual => actual === error);
});
