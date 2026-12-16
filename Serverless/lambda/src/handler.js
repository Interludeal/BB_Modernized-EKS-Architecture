"use strict";

const { Pool } = require("pg");

// Lazily created so unit tests can import this module without a live DB connection.
let pool;
function query(sql, params) {
  if (!pool) {
    pool = new Pool({
      host: process.env.PGHOST,
      port: Number(process.env.PGPORT || 5432),
      database: process.env.PGDATABASE,
      user: process.env.PGUSER,
      password: process.env.PGPASSWORD,
      max: 1,
      connectionTimeoutMillis: 5000,
    });
    // An idle connection dropped while the runtime was frozen must not crash the process.
    pool.on("error", (err) => console.error("Idle DB connection error", err.message));
  }
  return pool.query(sql, params);
}

// Validates the message {petId, visitDate, description}; throws on anything else.
function parseRecord(record) {
  const { petId, visitDate, description } = JSON.parse(record.body);
  if (!Number.isInteger(petId) || petId < 1 || petId > 2147483647) {
    throw new Error("petId must be a positive integer");
  }
  const date = /^\d{4}-\d{2}-\d{2}$/.test(visitDate) ? new Date(`${visitDate}T00:00:00Z`) : null;
  if (!date || Number.isNaN(date.getTime()) || date.toISOString().slice(0, 10) !== visitDate) {
    throw new Error("visitDate must be a real date in YYYY-MM-DD form");
  }
  if (typeof description !== "string" || !description.trim() || description.length > 255) {
    throw new Error("description must be 1-255 characters");
  }
  return { petId, visitDate, description };
}

// shortcut: SQS delivers at least once, so a redelivered message inserts a second row;
// add a message-id column with a unique index if that matters.
function createHandler(runQuery) {
  return async (event) => {
    const batchItemFailures = [];
    for (const record of event.Records) {
      try {
        const { petId, visitDate, description } = parseRecord(record);
        await runQuery("INSERT INTO visits (pet_id, visit_date, description) VALUES ($1, $2, $3)", [
          petId,
          visitDate,
          description,
        ]);
      } catch (err) {
        console.error("Failed to process SQS record", record.messageId, err.message);
        batchItemFailures.push({ itemIdentifier: record.messageId });
      }
    }
    return { batchItemFailures };
  };
}

module.exports = { handler: createHandler(query), createHandler, parseRecord };
