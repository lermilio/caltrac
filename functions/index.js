const functions = require("firebase-functions/v2");
const admin = require("firebase-admin");
admin.initializeApp();

const db = admin.firestore();
const { addFoodEntry } = require("./food_entry_log");
const { ownerOnly } = require("./owner_access");
const { WHOOP_CONNECTED, whenWhoopConnected } = require("./whoop_connection");
const ownerCall = (handler, options = {}) => functions.https.onCall(
  options, ownerOnly(handler, { HttpsError: functions.https.HttpsError })
);
// Authenticate first, then check the server connection switch before any work.
const whoopCall = (handler) => ownerCall(
  whenWhoopConnected(handler, { HttpsError: functions.https.HttpsError })
);

exports.addEntryLog = ownerCall((data) =>
  addFoodEntry(data, { db, HttpsError: functions.https.HttpsError })
);

exports.addWeightLog = ownerCall(async (data, context) => { // Define the func to add a weight log

  const userId = data.userId || data?.data?.userId;
  const dateString = data.dateString || data?.data?.dateString;
  const weight = data.weight || data?.data?.weight;

  console.log("Data received:", { userId, dateString, weight });

  if (!userId || !dateString || !weight) {
    throw new functions.https.HttpsError("invalid-argument", "Missing required fields");  // Validate input data
  }

  const docRef = admin.firestore()                 // Create a reference to the document
    .collection("users")
    .doc(userId)
    .collection("weightLogs")
    .doc(dateString);

  await admin.firestore().runTransaction(async (transaction) => {   // Updating the document in a transaction
    const doc = await transaction.get(docRef);
    if (doc.exists) {
      // Reject if a weight log for this date already exists
      throw new functions.https.HttpsError(
        "already-exists",
        `A weight entry already exists for ${dateString}`
      );
    }

    // Otherwise, create the weight log
    transaction.set(docRef, {
      date: admin.firestore.Timestamp.fromDate(new Date(dateString)),
      weight: parseFloat(weight),
    });
  });
});

const axios = require("axios");
require("dotenv").config();

const { defineString, defineSecret } = require("firebase-functions/params");
const { estimateNutrition } = require("./nutrition_parser");
const OPENAI_API_KEY = defineSecret("OPENAI_API_KEY");

exports.parseNutrition = ownerCall((data) => estimateNutrition(data, {
  http: axios,
  getApiKey: () => OPENAI_API_KEY.value(),
  HttpsError: functions.https.HttpsError,
}), { secrets: [OPENAI_API_KEY], timeoutSeconds: 45, maxInstances: 2 });

// Define runtime params (Gen2-friendly)
// A paused integration must not require credentials to deploy other functions.
const WHOOP_CLIENT_ID_PARAM = WHOOP_CONNECTED ? defineString("WHOOP_CLIENT_ID") : null;
const WHOOP_CLIENT_SECRET_PARAM = WHOOP_CONNECTED ? defineString("WHOOP_CLIENT_SECRET") : null;

// Helper: read creds from params OR plain env, then build Basic auth
function getBasicAuth() {
  const id =
    WHOOP_CLIENT_ID_PARAM?.value() || process.env.WHOOP_CLIENT_ID || "";
  const secret =
    WHOOP_CLIENT_SECRET_PARAM?.value() || process.env.WHOOP_CLIENT_SECRET || "";

  console.log("WHOOP env present?", { id: !!id, secret: !!secret });
  return "Basic " + Buffer.from(`${id}:${secret}`).toString("base64");
}



const { createWhoopService } = require("./whoop_calories");
const whoopService = createWhoopService({
  db,
  http: axios,
  getClientCredentials: getWhoopClientCreds,
  serverTimestamp: () => admin.firestore.FieldValue.serverTimestamp(),
  HttpsError: functions.https.HttpsError,
});

exports.fetchWhoopCalories = whoopCall(whoopService.fetchWhoopCalories);

function getWhoopClientCreds() {
  const id = WHOOP_CLIENT_ID_PARAM?.value() || process.env.WHOOP_CLIENT_ID || "";
  const secret = WHOOP_CLIENT_SECRET_PARAM?.value() || process.env.WHOOP_CLIENT_SECRET || "";
  return { id, secret };
}

exports.exchangeWhoopCode = whoopCall(async (data, context) => {
  const { code, userId } = data || {};
  if (!code || !userId) {
    throw new functions.https.HttpsError("invalid-argument", "Missing code or userId.");
  }

  const { id, secret } = getWhoopClientCreds();

  try {
    const resp = await axios.post(
      "https://api.prod.whoop.com/oauth/oauth2/token",
      new URLSearchParams({
        grant_type: "authorization_code",
        code,
        redirect_uri: "http://localhost:8080/callback",
        client_id: id,
        client_secret: secret,
      }),
      { headers: { "Content-Type": "application/x-www-form-urlencoded" } }
    );

    const { access_token, refresh_token, expires_in } = resp.data;

    await db.collection("users").doc(userId)
      .collection("integrations").doc("whoop")
      .set({
        access_token,
        refresh_token: refresh_token || null,
        expires_at: Date.now() + (expires_in ?? 3600) * 1000,
        updated_at: admin.firestore.FieldValue.serverTimestamp(),
      }, { merge: true });

    return {
      ok: true,
      hasRefresh: !!refresh_token,
      expires_in,
    };
  } catch (err) {
    console.error("exchangeWhoopCode error:", err.response?.data || err.message);
    throw new functions.https.HttpsError("internal", "WHOOP code exchange failed.");
  }
});
