const { useDb } = require('../testing/db');

const pool = useDb();
const request = require('supertest');
const app = require('../app');
const { sweepBookings } = require('../services/bookings');
const { chargePlatformPacks } = require('../services/inventory');
const {
  createUser, signIn, createOrg, createRider, createSwapPoint, rewind,
} = require('../testing/fixtures');

const api = (session, method, url, body) => request(app)[method](`/api${url}`).set(session.auth).send(body);
const balance = async (user) =>
  Number((await pool.query('SELECT wallet_balance FROM users WHERE id = $1', [user.id])).rows[0].wallet_balance);
const one = async (sql, params) => (await pool.query(sql, params)).rows[0];

async function startSession(org, rider) {
  const res = await api(rider.session, 'post', '/sessions/start', {
    stationId: org.station.id, connectorId: org.connector.id, vehicleId: rider.vehicle.id,
  }).expect(201);
  return res.body.session.id;
}

/// A booking whose slot starts this many minutes from now, holding ₹50.
async function bookingAt(org, rider, minutes) {
  const row = await one(
    `INSERT INTO bookings (user_id, station_id, connector_id, vehicle_id, slot_start, slot_end, hold_amount)
     VALUES ($1, $2, $3, $4, now() + make_interval(mins => $5), now() + make_interval(mins => $5 + 60), 50) RETURNING id`,
    [rider.user.id, org.station.id, org.connector.id, rider.vehicle.id, minutes]
  );
  return row.id;
}

describe('live view and force stop', () => {
  test('shows only first name, last 4 digits, model and plate', async () => {
    const org = await createOrg(pool, 'live');
    const rider = await createRider(pool);
    await startSession(org, rider);
    const res = await api(org.managerSession, 'get', `/partner/stations/${org.station.id}/live`).expect(200);
    const { session } = res.body.connectors[0];
    expect(Object.keys(session.rider).sort()).toEqual(['firstName', 'phoneLast4', 'vehicle']);
    expect(session.rider).toMatchObject({ firstName: 'Ravi', phoneLast4: rider.user.phone.slice(-4) });
    expect(Object.keys(session.rider.vehicle).sort()).toEqual(['model', 'plate']);
    const text = JSON.stringify(res.body);
    expect(text).not.toContain(rider.user.phone);
    expect(text).not.toContain('Kumar');
    expect(text).not.toContain(rider.user.id);
  });

  test('force stop needs a reason and bills only what was delivered', async () => {
    const org = await createOrg(pool, 'force');
    const rider = await createRider(pool);
    const id = await startSession(org, rider);
    await rewind(pool, id, 10);
    await api(org.managerSession, 'post', `/partner/sessions/${id}/force-stop`, {}).expect(400);
    const res = await api(org.managerSession, 'post', `/partner/sessions/${id}/force-stop`, { reason: 'Queue' }).expect(200);
    expect(res.body.session.status).toBe('stopped');
    expect(res.body.session.cost).toBeGreaterThan(0);
    expect(await balance(rider.user)).toBeCloseTo(1000 - res.body.session.cost, 2);
    const row = await one('SELECT stop_reason, stopped_by FROM charging_sessions WHERE id = $1', [id]);
    expect(row).toEqual({ stop_reason: 'Queue', stopped_by: org.manager.id });
  });

  test('a rider stop and a force stop at the same instant bill exactly once', async () => {
    const org = await createOrg(pool, 'race');
    for (let round = 0; round < 5; round++) {
      const rider = await createRider(pool);
      const id = await startSession(org, rider);
      await rewind(pool, id, 10);
      const results = await Promise.all([
        api(rider.session, 'post', `/sessions/${id}/stop`),
        api(org.managerSession, 'post', `/partner/sessions/${id}/force-stop`, { reason: 'Closing' }),
      ]);
      expect(results.filter((r) => r.status === 200)).toHaveLength(1);
      const sales = await pool.query('SELECT 1 FROM ledger_journals WHERE idempotency_key = $1', [`session:${id}`]);
      const debits = await pool.query("SELECT amount FROM wallet_transactions WHERE user_id = $1", [rider.user.id]);
      expect(sales.rows).toHaveLength(1);
      expect(debits.rows).toHaveLength(1);
      expect(await balance(rider.user)).toBeCloseTo(1000 - Number(debits.rows[0].amount), 2);
    }
  });
});

describe('bookings', () => {
  test('a booking holds money and keeps its price when the tariff changes', async () => {
    const org = await createOrg(pool, 'hold');
    const rider = await createRider(pool, { balance: 60 });
    const slot = {
      stationId: org.station.id, connectorId: org.connector.id, vehicleId: rider.vehicle.id,
      slotStart: new Date().toISOString(), slotEnd: new Date(Date.now() + 3600000).toISOString(),
    };
    const booked = await api(rider.session, 'post', '/bookings', slot).expect(201);
    expect(booked.body.booking.holdAmount).toBe(50);
    expect((await api(rider.session, 'get', '/wallet').expect(200)).body.heldForBookings).toBe(50);

    await pool.query(
      `INSERT INTO tariffs (connector_id, price, effective_at, approved_at, status)
       VALUES ($1, 90, now() - interval '1 minute', now(), 'active')`,
      [org.connector.id]
    );
    const id = await startSession(org, rider);
    const row = await one('SELECT booking_id, price_per_kwh_snapshot::float AS price FROM charging_sessions WHERE id = $1', [id]);
    expect(row).toEqual({ booking_id: booked.body.booking.id, price: booked.body.booking.pricePerKwh });
    expect(row.price).not.toBe(90);
  });

  test('check-in only inside the window', async () => {
    const org = await createOrg(pool, 'checkin');
    const rider = await createRider(pool);
    const early = await bookingAt(org, rider, 120);
    await api(org.managerSession, 'post', `/partner/bookings/${early}/check-in`).expect(409);
    const other = await createRider(pool);
    const now = await bookingAt(org, other, -5);
    await api(org.managerSession, 'post', `/partner/bookings/${now}/no-show`).expect(409);
    await api(org.managerSession, 'post', `/partner/bookings/${now}/check-in`).expect(200);
    await sweepBookings(pool, new Date(Date.now() + 1200000));
    expect((await one('SELECT status FROM bookings WHERE id = $1', [now])).status).toBe('confirmed');
  });

  test('a late sweep still marks the no-show, releases the hold and takes the fee once', async () => {
    const org = await createOrg(pool, 'noshow');
    await pool.query('UPDATE retailer_orgs SET no_show_fee = 20 WHERE id = $1', [org.org.id]);
    const rider = await createRider(pool);
    const id = await bookingAt(org, rider, -40);
    await sweepBookings(pool);
    await sweepBookings(pool);
    expect(await one('SELECT status, hold_amount::float AS hold FROM bookings WHERE id = $1', [id]))
      .toEqual({ status: 'no_show', hold: 0 });
    expect(await balance(rider.user)).toBe(980);
  });

  test('cancelling or arriving after the window cannot dodge a no-show', async () => {
    const org = await createOrg(pool, 'late');
    await pool.query('UPDATE retailer_orgs SET no_show_fee = 20 WHERE id = $1', [org.org.id]);
    const rider = await createRider(pool);
    const id = await bookingAt(org, rider, -20);
    await api(rider.session, 'post', '/sessions/start', {
      stationId: org.station.id, connectorId: org.connector.id, vehicleId: rider.vehicle.id, bookingId: id,
    }).expect(409);
    await api(rider.session, 'post', `/bookings/${id}/cancel`).expect(409);
    expect((await one('SELECT status FROM bookings WHERE id = $1', [id])).status).toBe('no_show');
    expect(await balance(rider.user)).toBe(980);
  });
});

describe('tariffs', () => {
  test('a manager proposes, the owner approves once, and large changes need confirming', async () => {
    const org = await createOrg(pool, 'price');
    const connectorId = org.connector.id;
    const base = Number(org.connector.price_per_kwh);
    const proposed = await api(org.managerSession, 'post', '/partner/tariffs', { connectorId, price: base + 1 }).expect(201);
    expect(proposed.body.tariff.status).toBe('proposed');
    await api(org.managerSession, 'post', `/partner/tariffs/${proposed.body.tariff.id}/approve`).expect(403);

    const results = await Promise.all([1, 2, 3].map(() =>
      api(org.ownerSession, 'post', `/partner/tariffs/${proposed.body.tariff.id}/approve`)));
    expect(results.map((r) => r.status).sort()).toEqual([200, 409, 409]);

    const big = await api(org.ownerSession, 'post', '/partner/tariffs', { connectorId, price: base * 2 }).expect(409);
    expect(big.body.code).toBe('confirm_large_change');
    const confirmed = await api(org.ownerSession, 'post', '/partner/tariffs', {
      connectorId, price: base * 2, confirmLargeChange: true,
    }).expect(201);
    const startsAt = new Date(confirmed.body.tariff.effectiveAt);
    expect(startsAt.getTime()).toBeGreaterThan(Date.now());
    expect((startsAt.getUTCMinutes() + 330) % 60).toBe(0); // on an Indian hour

    // Not in force yet, so a session started now pays the old price.
    const rider = await createRider(pool);
    const id = await startSession(org, rider);
    expect((await one('SELECT price_per_kwh_snapshot::float AS p FROM charging_sessions WHERE id = $1', [id])).p).toBe(base);
  });
});

describe('swap stock', () => {
  const stock = (org) => one('SELECT available_count, total_count FROM swap_packs WHERE id = $1', [org.packType.id]);
  const redeem = (rider, org) =>
    api(rider.session, 'post', `/swap/${org.swapPoint.id}/redeem`, { packId: org.packType.id, vehicleId: rider.vehicle.id });
  const scan = (org, serial, action, extra = {}) =>
    api(org.managerSession, 'post', '/partner/packs/scan', { serial, action, ...extra });

  test('stock returns to full once the returned packs are marked charged', async () => {
    const org = await createOrg(pool, 'swap');
    const full = (await stock(org)).available_count;
    const rider = await createRider(pool);
    await redeem(rider, org).expect(201);
    expect((await stock(org)).available_count).toBe(full - 1);
    const out = await one("SELECT serial FROM packs WHERE swap_pack_id = $1 AND state = 'in_vehicle'", [org.packType.id]);

    await scan(org, out.serial, 'receive', { swapPointId: org.swapPoint.id }).expect(200);
    expect((await stock(org)).available_count).toBe(full - 1);
    const results = await Promise.all([1, 2].map(() => scan(org, out.serial, 'mark_charged')));
    expect(results.map((r) => r.status).sort()).toEqual([200, 409]);
    expect((await stock(org)).available_count).toBe(full);
    const moves = await pool.query(
      "SELECT 1 FROM pack_movements m JOIN packs p ON p.id = m.pack_id WHERE p.serial = $1 AND m.to_state = 'charged'",
      [out.serial]
    );
    expect(moves.rows).toHaveLength(1);
  });

  test('the same new pack scanned twice at once is added once', async () => {
    const org = await createOrg(pool, 'twice');
    const results = await Promise.all([1, 2].map(() =>
      scan(org, 'NEW-TWICE-1', 'receive', { swapPointId: org.swapPoint.id })));
    expect(results.map((r) => r.status).sort()).toEqual([200, 409]);
    expect((await pool.query("SELECT 1 FROM packs WHERE serial = 'NEW-TWICE-1'")).rows).toHaveLength(1);
  });

  test('a weak pack goes to quarantine, not back on the shelf', async () => {
    const org = await createOrg(pool, 'weak');
    const full = (await stock(org)).available_count;
    const res = await scan(org, 'WEAK-1', 'receive', { swapPointId: org.swapPoint.id, stateOfHealthPct: 70 }).expect(200);
    expect(res.body.pack.state).toBe('quarantined');
    await scan(org, 'WEAK-1', 'mark_charged').expect(409);
    expect((await stock(org)).available_count).toBe(full);
  });

  test('a flagged stolen pack can never be released', async () => {
    const org = await createOrg(pool, 'stolen');
    const staff = await createUser(pool);
    await pool.query('INSERT INTO platform_admins (user_id) VALUES ($1)', [staff.id]);
    const admin = await signIn(pool, staff);
    const pack = await one("SELECT id, serial FROM packs WHERE swap_pack_id = $1 AND state = 'charged' LIMIT 1", [org.packType.id]);
    const full = (await stock(org)).available_count;

    await api(org.ownerSession, 'post', `/admin/packs/${pack.id}/flag-stolen`).expect(404);
    await api(admin, 'post', `/admin/packs/${pack.id}/flag-stolen`).expect(200);
    expect((await stock(org)).available_count).toBe(full - 1);
    await scan(org, pack.serial, 'mark_charged').expect(409);
    await expect(pool.query("UPDATE packs SET state = 'charged' WHERE id = $1", [pack.id])).rejects.toThrow(/stolen/);
    await expect(pool.query("UPDATE packs SET state = 'in_vehicle' WHERE id = $1", [pack.id])).rejects.toThrow(/stolen/);
    await expect(pool.query('UPDATE packs SET flagged_stolen = FALSE WHERE id = $1', [pack.id])).rejects.toThrow(/stolen/);
  });

  test('low stock is reported once, as it crosses the line', async () => {
    const org = await createOrg(pool, 'low');
    for (let i = 0; i < 4; i++) {
      const available = (await stock(org)).available_count;
      if (available === 0) break;
      await redeem(await createRider(pool), org).expect(201);
    }
    const notes = await pool.query("SELECT 1 FROM notifications WHERE user_id = $1 AND kind = 'low_stock'", [org.owner.id]);
    expect(notes.rows).toHaveLength(1);
  });

  test("EcoCharge's own points refill by themselves", async () => {
    const platform = await createSwapPoint(pool, null);
    const rider = await createRider(pool);
    const target = { swapPoint: platform.swapPoint, packType: platform.packType };
    await redeem(rider, target).expect(201);
    await redeem(rider, target).expect(201); // hands the first one back
    const before = (await stock(target)).available_count;
    expect(await chargePlatformPacks(pool, new Date(Date.now() + 2 * 3600000))).toBeGreaterThan(0);
    // The one already on charge, the unknown one registered at the first swap,
    // and the one handed back at the second.
    expect((await stock(target)).available_count).toBe(before + 3);
  });
});
