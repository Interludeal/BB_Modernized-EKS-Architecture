"use strict";

const test = require("node:test");
const assert = require("node:assert/strict");
const { parseRecord } = require("../src/handler");

test("parseRecord parses the SQS message body as JSON", () => {
  const record = { body: JSON.stringify({ petId: 1, visitDate: "2026-01-01" }) };
  assert.deepEqual(parseRecord(record), { petId: 1, visitDate: "2026-01-01" });
});

test("parseRecord throws on malformed body", () => {
  assert.throws(() => parseRecord({ body: "not-json" }));
});
