const test = require('node:test');
const assert = require('node:assert/strict');
const { HttpsError } = require('firebase-functions/v2').https;
const { requireLogDate } = require('../log_validation');

test('real dates retain their calendar day at UTC midnight', () => {
  for (const value of ['2024-02-29', '2000-02-29', '2026-11-30', '2026-12-31']) {
    assert.equal(requireLogDate(value, { HttpsError }).toISOString(), `${value}T00:00:00.000Z`);
  }
});

test('impossible dates, timestamps, and nonstrings are rejected', () => {
  for (const value of [
    '2026-02-29', '2026-02-30', '1900-02-29', '2026-04-31',
    '2026-00-10', '2026-13-01', '2026-11-00', '0000-01-01',
    '2026-1-01', '20261130', '11/30/2026', '2026-11-30T00:00:00Z',
    '', 'abc', null, undefined, 20261130, [], {},
  ]) {
    assert.throws(() => requireLogDate(value, { HttpsError }), { code: 'invalid-argument' });
  }
});
