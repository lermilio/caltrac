const OWNER_UID = "e2aPNbtabDSQZVcoRyCIS549reh2";

// Firebase verifies the caller's ID token before supplying context.auth.
function ownerOnly(handler, { HttpsError }) {
  return async (data, context) => {
    const uid = context?.auth?.uid;
    if (!uid) throw new HttpsError("unauthenticated", "Sign in to use CalTrac.");
    if (uid !== OWNER_UID) {
      throw new HttpsError("permission-denied", "This account cannot access CalTrac.");
    }
    const payload = data?.data ?? data ?? {};
    if (typeof payload !== "object" || Array.isArray(payload)) {
      throw new HttpsError("invalid-argument", "Invalid request data.");
    }
    if (payload.userId !== undefined && payload.userId !== uid) {
      throw new HttpsError("permission-denied", "Cannot access another user's data.");
    }
    // The trusted caller, rather than client input, determines the data path.
    return handler({ ...payload, userId: uid }, context);
  };
}

module.exports = { OWNER_UID, ownerOnly };
