"use strict";

const { Pool } = require("pg");

// Lazily created so unit tests can import this module without a live DB connection.
let pool;
function getPool() {
  if (!pool) {
    pool = new Pool({
      host: process.env.PGHOST,
      port: Number(process.env.PGPORT || 5432),
      database: process.env.PGDATABASE,
      user: process.env.PGUSER,
      password: process.env.PGPASSWORD,
      max: 1,
    });
  }
  return pool;
}

// Pure parsing step, kept separate from the DB call so it can be unit tested without a DB.
function parseRecord(record) {
  return JSON.parse(record.body);
}

async function handler(event) {
  const client = await getPool().connect();
  const batchItemFailures = [];

  try {
    for (const record of event.Records) {
      try {
        const message = parseRecord(record);

        // TODO(account-link): implement the real write once the target table/schema is agreed.
        // Example: await client.query("INSERT INTO <table> (...) VALUES (...)", [message....]);
        void message;
      } catch (err) {
        console.error("Failed to process SQS record", record.messageId, err);
        batchItemFailures.push({ itemIdentifier: record.messageId });
      }
    }
  } finally {
    client.release();
  }

  return { batchItemFailures };
}

module.exports = { handler, parseRecord };
