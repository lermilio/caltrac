// Manual switch. This does not inspect or refresh the stored WHOOP tokens.
const WHOOP_CONNECTED = false;

function whenWhoopConnected(handler, { HttpsError, connected = WHOOP_CONNECTED }) {
  return async (...args) => {
    if (!connected) {
      throw new HttpsError(
        "failed-precondition",
        "WHOOP is disconnected. Automatic calorie updates are off."
      );
    }
    return handler(...args);
  };
}

module.exports = { WHOOP_CONNECTED, whenWhoopConnected };
