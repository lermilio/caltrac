function requireLogDate(value, { HttpsError }) {
  const date = typeof value === 'string' && /^\d{4}-\d{2}-\d{2}$/.test(value)
    ? new Date(`${value}T00:00:00.000Z`) : new Date(NaN);
  if (!Number.isFinite(date.getTime()) || date.getUTCFullYear() < 1 ||
      date.toISOString().slice(0, 10) !== value) {
    throw new HttpsError('invalid-argument', 'Enter a valid date in YYYY-MM-DD format');
  }
  return date;
}

module.exports = { requireLogDate };
