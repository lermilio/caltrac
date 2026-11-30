const test = require('node:test');
const assert = require('node:assert/strict');
const { HttpsError } = require('firebase-functions/v2/https');
const { estimateNutrition, MAX_INPUT_LENGTH } = require('../nutrition_parser');
const nutrition = { calories: 200, protein: 30, carbs: 5, fat: 7 };

const response = (values = nutrition) => ({ data: { choices: [{
  finish_reason: 'stop',
  message: { function_call: { name: 'return_nutrition', arguments: JSON.stringify(values) } },
}] } });

function harness({ reply = response(), failure, apiKey = 'test-key' } = {}) {
  const calls = [];
  let keyReads = 0;
  const run = (...args) => estimateNutrition(args.length ? args[0] : { input: 'Chicken breast' }, {
    HttpsError,
    getApiKey: () => { keyReads++; return apiKey; },
    http: { post: async (...args) => {
      calls.push(args);
      if (failure) throw failure;
      return reply;
    } },
  });
  return { run, calls, keyReads: () => keyReads };
}

test('nutrition request runs server-side with a bounded response and timeout', async () => {
  const h = harness();
  assert.deepEqual(await h.run({ input: '  Chicken breast  ' }), nutrition);
  const [url, body, options] = h.calls[0];
  assert.equal(url, 'https://api.openai.com/v1/chat/completions');
  assert.equal(body.model, 'gpt-4o-mini');
  assert.equal(body.messages.at(-1).content, 'Chicken breast');
  assert.equal(body.function_call.name, 'return_nutrition');
  assert.equal(body.max_tokens, 200);
  assert.equal(options.headers.Authorization, 'Bearer test-key');
  assert.equal(options.timeout, 20000);
  assert.equal(h.calls.length, 1);
});

test('invalid or oversized descriptions fail before secret access or HTTP', async () => {
  const h = harness();
  for (const data of [undefined, null, {}, { input: '' }, { input: '   ' }, { input: 5 }, { input: 'x'.repeat(MAX_INPUT_LENGTH + 1) }]) {
    await assert.rejects(h.run(data), { code: 'invalid-argument' });
  }
  assert.equal(h.keyReads(), 0);
  assert.equal(h.calls.length, 0);
});

test('maximum-length descriptions are accepted and missing keys are handled safely', async () => {
  assert.deepEqual(await harness().run({ input: 'x'.repeat(MAX_INPUT_LENGTH) }), nutrition);
  const h = harness({ apiKey: '  ' });
  await assert.rejects(h.run(), { code: 'failed-precondition', details: { reason: 'service_configuration' } });
  assert.equal(h.calls.length, 0);
});

test('zero nutrition remains valid and finite decimals round as before', async () => {
  const zeros = { calories: 0, protein: 0, carbs: 0, fat: 0 };
  assert.deepEqual(await harness({ reply: response(zeros) }).run(), zeros);
  assert.deepEqual(await harness({ reply: response({ calories: 200.6, protein: 30.4, carbs: 5.5, fat: 0 }) }).run(), {
    calories: 201, protein: 30, carbs: 6, fat: 0,
  });
});

test('every nutrition field is required and rejects invalid values', async () => {
  for (const field of Object.keys(nutrition)) {
    for (const invalid of [undefined, null, true, false, -1, -0.1, '200', 'unknown', [], {}, Number.MAX_VALUE]) {
      const values = { ...nutrition, [field]: invalid };
      await assert.rejects(harness({ reply: response(values) }).run(), { code: 'data-loss' });
    }
  }
});

test('malformed response envelopes cannot become zero nutrition', async () => {
  for (const data of [null, {}, [], { choices: [] }, { choices: {} }, { choices: [null] }, { choices: [{ message: [] }] }]) {
    await assert.rejects(harness({ reply: { data } }).run(), { code: 'data-loss' });
  }
});

test('invalid JSON and overflowing values are rejected without exposing response content', async () => {
  for (const argumentsValue of ['', 'not JSON', '{', 'null', '[]', '{"calories":1e999,"protein":1,"carbs":1,"fat":1}']) {
    const reply = response();
    reply.data.choices[0].message.function_call.arguments = argumentsValue;
    await assert.rejects(harness({ reply }).run(), { code: 'data-loss' });
  }
});

test('invalid function calls cannot silently fall back to valid content', async () => {
  for (const call of [true, [], {}, { name: 'wrong', arguments: '{}' }, { name: 'return_nutrition', arguments: {} }]) {
    const reply = response();
    reply.data.choices[0].message = { function_call: call, content: JSON.stringify(nutrition) };
    await assert.rejects(harness({ reply }).run(), { code: 'data-loss' });
  }
});

test('plain and fenced JSON content fallbacks are validated', async () => {
  for (const content of [JSON.stringify(nutrition), `  \n\`\`\`json\n${JSON.stringify(nutrition)}\n\`\`\`\n  `]) {
    const reply = response();
    reply.data.choices[0].message = { content };
    assert.deepEqual(await harness({ reply }).run(), nutrition);
  }
});

test('truncated responses are rejected even with valid JSON', async () => {
  const reply = response();
  reply.data.choices[0].finish_reason = 'length';
  await assert.rejects(harness({ reply }).run(), { code: 'data-loss' });
});

const upstream = (status, code, type) => ({
  response: { status, data: { error: { code, type, message: 'raw provider details test-key' } } },
  config: { headers: { Authorization: 'Bearer test-key' } },
});

test('exhausted API credits produce an actionable billing error without retrying', async () => {
  const h = harness({ failure: upstream(429, 'credit_balance_exhausted', 'insufficient_quota') });
  await assert.rejects(h.run(), error => {
    assert.equal(error.code, 'failed-precondition');
    assert.equal(error.details.reason, 'credit_balance_exhausted');
    assert.match(error.message, /out of API credits/);
    assert.ok(!JSON.stringify(error).includes('test-key'));
    return true;
  });
  assert.equal(h.calls.length, 1);
});

test('quota and spend limits are separated from temporary rate limits', async () => {
  for (const code of ['insufficient_quota', 'organization_spend_limit_exceeded', 'project_spend_limit_exceeded', 'organization_usage_limit_exceeded']) {
    const h = harness({ failure: upstream(429, code, 'insufficient_quota') });
    await assert.rejects(h.run(), { code: 'failed-precondition', details: { reason: 'api_quota' } });
    assert.equal(h.calls.length, 1);
  }
  for (const code of ['rate_limit_exceeded', 'slow_down', undefined]) {
    const h = harness({ failure: upstream(429, code, 'rate_limit_error') });
    await assert.rejects(h.run(), { code: 'resource-exhausted', details: { reason: 'rate_limit' } });
    assert.equal(h.calls.length, 1);
  }
});

test('provider authentication errors never expose key or provider response', async () => {
  for (const status of [401, 403]) {
    await assert.rejects(harness({ failure: upstream(status, 'invalid_api_key') }).run(), error => {
      assert.equal(error.code, 'failed-precondition');
      assert.ok(!JSON.stringify(error).includes('test-key'));
      assert.ok(!error.message.includes('raw provider'));
      return true;
    });
  }
});

test('timeouts and upstream failures have safe retryable messages', async () => {
  await assert.rejects(harness({ failure: { code: 'ECONNABORTED' } }).run(), { code: 'deadline-exceeded' });
  for (const failure of [upstream(500), new Error('raw provider details test-key')]) {
    await assert.rejects(harness({ failure }).run(), error => {
      assert.equal(error.code, 'unavailable');
      assert.ok(!JSON.stringify(error).includes('test-key'));
      return true;
    });
  }
});
