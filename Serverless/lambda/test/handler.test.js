"use strict";

const test = require("node:test");
const assert = require("node:assert/strict");
const { parseRecord, createHandler } = require("../src/handler");

const valid = { petId: 1, visitDate: "2026-01-01", description: "checkup" };
const record = (body, messageId = "m") => ({ messageId, body: JSON.stringify(body) });

test("parseRecord accepts a valid message", () => {
  assert.deepEqual(parseRecord(record(valid)), valid);
});

test("parseRecord rejects bad input", () => {
  assert.throws(() => parseRecord({ body: "not-json" }));
  for (const bad of [
    { petId: "1" },
    { petId: 0 },
    { visitDate: "2026-02-30" },
    { visitDate: "2026-13-01" },
    { visitDate: undefined },
    { description: " " },
    { description: "x".repeat(256) },
  ]) {
    assert.throws(() => parseRecord(record({ ...valid, ...bad })), JSON.stringify(bad));
  }
});

test("handler inserts with bound parameters and reports only the failed records", async () => {
  const calls = [];
  const handler = createHandler(async (sql, params) => calls.push({ sql, params }));
  const result = await handler({ Records: [record(valid, "ok"), record({ petId: 1 }, "bad")] });
  assert.deepEqual(result, { batchItemFailures: [{ itemIdentifier: "bad" }] });
  assert.equal(calls.length, 1);
  assert.match(calls[0].sql, /VALUES \(\$1, \$2, \$3\)/);
  assert.deepEqual(calls[0].params, [1, "2026-01-01", "checkup"]);
});
