const OWNER_AUTH_UID = "e2aPtNbtaDSQZVcoRyCI5S49r0h2";
// Preserve the existing logs and integration location; it is not an Auth UID.
const OWNER_DATA_UID = "e2aPNbtabDSQZVcoRyCIS549reh2";

// Firebase verifies the caller's ID token before supplying context.auth.
function ownerOnly(handler, { HttpsError }) {
  return async (data, context) => {
    const uid = context?.auth?.uid;
    if (!uid) throw new HttpsError("unauthenticated", "Sign in to use CalTrac.");
    if (uid !== OWNER_AUTH_UID) {
      throw new HttpsError("permission-denied", "This account cannot access CalTrac.");
    }
    const payload = data?.data ?? data ?? {};
    if (typeof payload !== "object" || Array.isArray(payload)) {
      throw new HttpsError("invalid-argument", "Invalid request data.");
    }
    if (payload.userId !== undefined && payload.userId !== OWNER_DATA_UID) {
      throw new HttpsError("permission-denied", "Cannot access another user's data.");
    }
    // Only the verified owner can reach the fixed, existing data path.
    return handler({ ...payload, userId: OWNER_DATA_UID }, context);
  };
}

module.exports = { OWNER_AUTH_UID, OWNER_DATA_UID, ownerOnly };
