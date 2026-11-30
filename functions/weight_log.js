const { requireLogDate } = require('./log_validation');

async function addWeightEntry(data, { db, HttpsError, timestampFromDate }) {
  const { userId, dateString, weight } = data;
  const date = requireLogDate(dateString, { HttpsError });
  if (typeof weight !== 'number' || !Number.isFinite(weight) || weight <= 0) {
    throw new HttpsError('invalid-argument', 'Weight must be a number greater than 0');
  }

  const docRef = db.collection('users').doc(userId)
    .collection('weightLogs').doc(dateString);
  await db.runTransaction(async (transaction) => {
    const doc = await transaction.get(docRef);
    if (doc.exists) {
      throw new HttpsError('already-exists', `A weight entry already exists for ${dateString}`);
    }
    transaction.set(docRef, { date: timestampFromDate(date), weight });
  });
}

module.exports = { addWeightEntry };
