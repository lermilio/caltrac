const ENDPOINT = "https://api.openai.com/v1/chat/completions";
const FIELDS = ["calories", "protein", "carbs", "fat"];
const MAX_INPUT_LENGTH = 2000;
const PROMPT =
  "You are a nutrition parser. Extract TOTAL calories, protein (g), carbs (g), fat (g) from a single user entry. " +
  "Rules: return INTEGERS ONLY; if a value cannot be inferred, use 0. " +
  "Use sensible, real-world estimates based on typical foods and drinks (e.g., restaurant meals, snacks, soft drinks, coffee drinks, protein shakes). " +
  "Multiply by quantity when the user gives counts, package sizes, or weights. " +
  "Account for multiple items; do NOT ask clarifying questions—make a best reasonable estimate.";

function parseObject(text, HttpsError) {
  try {
    const value = JSON.parse(text);
    if (value && typeof value === "object" && !Array.isArray(value)) return value;
  } catch (_) { /* Report a safe error, never the provider response. */ }
  throw new HttpsError("data-loss", "Could not read nutrition data. Please try again.");
}

function decodeNutritionResponse(body, HttpsError) {
  const choice = body?.choices?.[0];
  const message = choice?.message;
  if (!Array.isArray(body?.choices) || !message || typeof message !== "object" ||
      Array.isArray(message) || choice.finish_reason === "length") {
    throw new HttpsError("data-loss", "Could not read nutrition data. Please try again.");
  }
  let values;
  if (message.function_call != null) {
    const call = message.function_call;
    if (call.name !== "return_nutrition" || typeof call.arguments !== "string") {
      throw new HttpsError("data-loss", "Could not read nutrition data. Please try again.");
    }
    values = parseObject(call.arguments, HttpsError);
  } else {
    if (typeof message.content !== "string") {
      throw new HttpsError("data-loss", "Could not read nutrition data. Please try again.");
    }
    const content = message.content.trim().replace(/^```[^\n]*\n/, "").replace(/\n```$/, "");
    values = parseObject(content, HttpsError);
  }
  const nutrition = {};
  for (const field of FIELDS) {
    const value = values[field];
    if (typeof value !== "number" || !Number.isFinite(value) || value < 0 ||
        !Number.isSafeInteger(Math.round(value))) {
      throw new HttpsError("data-loss", "Could not read nutrition data. Please try again.");
    }
    nutrition[field] = Math.round(value);
  }
  return nutrition;
}

function providerFailure(error, HttpsError) {
  const status = error?.response?.status;
  const code = error?.response?.data?.error?.code;
  const type = error?.response?.data?.error?.type;
  if (status === 429) {
    if (code === "credit_balance_exhausted") {
      return new HttpsError("failed-precondition", "Nutrition service is out of API credits. Check OpenAI API billing.", { reason: "credit_balance_exhausted" });
    }
    if (type === "insufficient_quota" || ["insufficient_quota", "organization_spend_limit_exceeded", "project_spend_limit_exceeded", "organization_usage_limit_exceeded"].includes(code)) {
      return new HttpsError("failed-precondition", "Nutrition service billing or usage limit reached. Check OpenAI API billing and limits.", { reason: "api_quota" });
    }
    return new HttpsError("resource-exhausted", "Nutrition service is busy. Wait briefly and try again.", { reason: "rate_limit" });
  }
  if (status === 401 || status === 403) {
    return new HttpsError("failed-precondition", "Nutrition service credentials need attention.", { reason: "service_configuration" });
  }
  if (error?.code === "ECONNABORTED" || error?.code === "ETIMEDOUT") {
    return new HttpsError("deadline-exceeded", "Nutrition request timed out. Please try again.");
  }
  return new HttpsError("unavailable", "Nutrition service is unavailable. Please try again later.");
}

// Dependencies are injected so tests never use real credentials or paid requests.
async function estimateNutrition(data, { http, getApiKey, HttpsError }) {
  const input = data?.input;
  if (typeof input !== "string" || !input.trim() || input.trim().length > MAX_INPUT_LENGTH) {
    throw new HttpsError("invalid-argument", `Enter a food description of 1–${MAX_INPUT_LENGTH} characters.`);
  }
  const configuredKey = getApiKey();
  const apiKey = typeof configuredKey === "string" ? configuredKey.trim() : "";
  if (!apiKey) {
    throw new HttpsError("failed-precondition", "Nutrition service is not configured.", { reason: "service_configuration" });
  }
  const request = {
    model: "gpt-4o-mini", temperature: 0.0, seed: 7, max_tokens: 200,
    messages: [{ role: "system", content: PROMPT }, { role: "user", content: input.trim() }],
    functions: [{
      name: "return_nutrition", description: "Return total macros for the described food or drink input.",
      parameters: {
        type: "object", properties: Object.fromEntries(FIELDS.map(field => [field, { type: "integer", minimum: 0 }])),
        required: FIELDS, additionalProperties: false,
      },
    }],
    function_call: { name: "return_nutrition" },
  };
  let response;
  try {
    response = await http.post(ENDPOINT, request, {
      headers: { "Content-Type": "application/json", Authorization: `Bearer ${apiKey}` },
      timeout: 20000, maxContentLength: 1024 * 1024,
    });
  } catch (error) {
    // Do not log Axios errors: they can include the key in request headers.
    throw providerFailure(error, HttpsError);
  }
  return decodeNutritionResponse(response.data, HttpsError);
}

module.exports = { estimateNutrition, decodeNutritionResponse, MAX_INPUT_LENGTH };
