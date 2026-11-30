const { test, before, after } = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { initializeTestEnvironment, assertFails, assertSucceeds } = require('@firebase/rules-unit-testing');
const { doc, collection, getDoc, getDocs, setDoc, updateDoc, deleteDoc } = require('firebase/firestore');
const { OWNER_AUTH_UID, OWNER_DATA_UID } = require('../owner_access');

let env;
before(async () => {
  // Refuse to run against any real project or remote database.
  assert.match(process.env.FIRESTORE_EMULATOR_HOST || '', /^(127\.0\.0\.1|localhost):\d+$/);
  env = await initializeTestEnvironment({
    projectId: 'demo-caltrac-security',
    firestore: {
      rules: fs.readFileSync(path.join(__dirname, '../../firestore.rules'), 'utf8'),
    },
  });
  await env.withSecurityRulesDisabled(async (context) => {
    const db = context.firestore();
    for (const uid of [OWNER_DATA_UID, OWNER_AUTH_UID, 'stranger']) {
      await setDoc(doc(db, `users/${uid}/dailyLogs/2026-11-25`), { calories_in: 200, meals: [] });
      await setDoc(doc(db, `users/${uid}/weightLogs/2026-11-25`), { weight: 170 });
    }
    await setDoc(doc(db, `users/${OWNER_DATA_UID}/integrations/whoop`), { access_token: 'dummy-token' });
    await setDoc(doc(db, `users/${OWNER_DATA_UID}`), { private: true });
  });
});
after(async () => { if (env) await env.cleanup(); });

for (const account of ['signed-out', 'stranger', 'legacy-id', 'owner']) {
  const dbFor = () => account === 'signed-out'
    ? env.unauthenticatedContext().firestore()
    : env.authenticatedContext(
      account === 'owner' ? OWNER_AUTH_UID : account === 'legacy-id' ? OWNER_DATA_UID : 'stranger',
    ).firestore();

  for (const log of ['dailyLogs', 'weightLogs']) {
    test(`${account}: ${log} access is restricted to the owner`, async () => {
      const db = dbFor();
      const entry = doc(db, `users/${OWNER_DATA_UID}/${log}/2026-11-25`);
      const allowed = account === 'owner' ? assertSucceeds : assertFails;
      await allowed(getDoc(entry));
      await allowed(getDocs(collection(db, `users/${OWNER_DATA_UID}/${log}`)));
      const created = doc(db, `users/${OWNER_DATA_UID}/${log}/new-${account}`);
      await allowed(setDoc(created, { value: 1 }));
      await allowed(updateDoc(entry, { checked: true }));
      await allowed(deleteDoc(created));
    });
  }

  test(`${account}: WHOOP tokens and user-profile documents are inaccessible`, async () => {
    const db = dbFor();
    for (const location of [`users/${OWNER_DATA_UID}/integrations/whoop`, `users/${OWNER_DATA_UID}`]) {
      const entry = doc(db, location);
      await assertFails(getDoc(entry));
      await assertFails(setDoc(entry, { access_token: 'replacement' }));
      await assertFails(deleteDoc(entry));
    }
    await assertFails(getDocs(collection(db, `users/${OWNER_DATA_UID}/integrations`)));
  });

  test(`${account}: cannot access another user's logs or unexpected nested paths`, async () => {
    const db = dbFor();
    for (const location of [
      'users/stranger/dailyLogs/2026-11-25',
      'users/stranger/weightLogs/2026-11-25',
      `users/${OWNER_AUTH_UID}/dailyLogs/2026-11-25`,
      `users/${OWNER_AUTH_UID}/weightLogs/2026-11-25`,
      `users/${OWNER_DATA_UID}/dailyLogs/2026-11-25/private/token`,
      'otherCollection/document',
    ]) {
      await assertFails(getDoc(doc(db, location)));
      await assertFails(setDoc(doc(db, location), { value: 1 }));
    }
  });
}
