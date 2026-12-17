const express = require('express');
const request = require('supertest');

// No database: each query is answered from what it asks for.
jest.mock('../db/pool', () => ({ pool: { query: jest.fn(), connect: jest.fn() } }));
jest.mock('../middleware/auth', () => ({
  requireAuth: (req, _res, next) => {
    req.user = { id: 'u1' };
    next();
  },
}));
jest.mock('./vehicleCompat', () => ({ checkVehicleConnectorCompatible: async () => ({ ok: true }) }));

const { pool } = require('../db/pool');

function app(path, router) {
  const a = express();
  a.use(express.json());
  a.use(path, router);
  return a;
}

describe('POST /sessions/start', () => {
  const sessions = app('/sessions', require('../routes/sessions'));
  let inserted;

  function withVehicleAt(level) {
    inserted = null;
    pool.query.mockImplementation(async (sql) => {
      if (sql.includes('FROM connectors')) return { rows: [{ status: 'available', connector_type: 'CCS2' }] };
      if (sql.includes('FROM vehicles')) return { rows: [{ battery_capacity_kwh: '40', battery_level_pct: level }] };
      return { rows: [] };
    });
    pool.connect.mockResolvedValue({
      release: () => {},
      query: async (sql, params) => {
        if (sql.includes('INSERT')) inserted = params;
        return { rows: [{}] };
      },
    });
  }

  const start = (autoStopPct) =>
    request(sessions).post('/sessions/start').send({ stationId: 's', connectorId: 'c', vehicleId: 'v', autoStopPct });

  it("starts from the vehicle's current level and accepts any target above it", async () => {
    withVehicleAt(73);
    const res = await start(84);
    expect(res.status).toBe(201);
    expect(inserted.slice(5, 7)).toEqual([73, 84]);
  });

  it('refuses a target the battery has already reached', async () => {
    withVehicleAt(73);
    const res = await start(70);
    expect(res.status).toBe(400);
    expect(inserted).toBeNull();
  });

  it('refuses to charge a full battery', async () => {
    withVehicleAt(100);
    expect((await start(null)).status).toBe(409);
  });
});

describe('vehicle number plates', () => {
  const vehicles = app('/vehicles', require('../routes/vehicles'));
  const car = { make: 'A', model: 'B', connectorType: 'CCS2' };
  let saved;

  beforeEach(() => {
    saved = undefined;
    pool.query.mockImplementation(async (sql, params) => {
      if (sql.includes('INSERT INTO vehicles')) saved = params[4];
      return { rows: [{ battery_capacity_kwh: '40' }] };
    });
  });

  it('stores a valid plate spaced the usual way, or none', async () => {
    await request(vehicles).post('/vehicles').send({ ...car, regNumber: 'mp04ab1234' }).expect(201);
    expect(saved).toBe('MP 04 AB 1234');
    await request(vehicles).post('/vehicles').send(car).expect(201);
    expect(saved).toBeNull();
  });

  it('rejects anything else on add and on edit', async () => {
    await request(vehicles).post('/vehicles').send({ ...car, regNumber: 'HELLO' }).expect(400);
    await request(vehicles).patch('/vehicles/v').send({ regNumber: 'HELLO' }).expect(400);
    expect(saved).toBeUndefined();
  });
});
