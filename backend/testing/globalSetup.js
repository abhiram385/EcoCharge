// One PostgreSQL server for the whole test run, holding a migrated template
// database that each test file copies. Set TEST_DATABASE_URL to use your own
// server instead of the embedded one.
const fs = require('fs');
const os = require('os');
const net = require('net');
const path = require('path');
const { Client } = require('pg');
const { migrate } = require('../db/migrate');

const freePort = () =>
  new Promise((resolve) => {
    const server = net.createServer().listen(0, () => {
      const { port } = server.address();
      server.close(() => resolve(port));
    });
  });

module.exports = async () => {
  let adminUrl = process.env.TEST_DATABASE_URL;
  if (!adminUrl) {
    const { default: EmbeddedPostgres } = await import('embedded-postgres');
    const port = await freePort();
    const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'ecocharge-pg-'));
    const server = new EmbeddedPostgres({
      databaseDir: dir,
      user: 'postgres',
      password: 'postgres',
      port,
      persistent: false,
      onLog: () => {},
      onError: () => {},
    });
    await server.initialise();
    await server.start();
    global.__PG__ = server;
    adminUrl = `postgres://postgres:postgres@127.0.0.1:${port}/postgres`;
  }
  process.env.PG_ADMIN_URL = adminUrl;

  const admin = new Client({ connectionString: adminUrl });
  await admin.connect();
  await admin.query('DROP DATABASE IF EXISTS eco_template');
  await admin.query('CREATE DATABASE eco_template');
  await admin.end();

  const url = new URL(adminUrl);
  url.pathname = '/eco_template';
  const template = new Client({ connectionString: url.toString() });
  await template.connect();
  await migrate(template, { log: () => {} });
  await template.end();
};
