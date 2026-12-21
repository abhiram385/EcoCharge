# Retailer Partner Side Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Give station and swap-point businesses a partner mode: onboarding, live operations, inventory, pricing, money, reports and a service desk.

**Architecture:** New Express routers under `routes/partner/` call small service modules; every partner route goes through `authorize(action, resource)`; all money goes through `ledger.postJournal`. Flutter partner code lives in `frontend/lib/partner/` and reuses `ApiService`, providers and the aero widgets.

**Tech Stack:** Node/Express/pg, pg-boss 10 (CommonJS), Jest + supertest against embedded PostgreSQL 17, Flutter with `provider`, `mobile_scanner`, `qr_flutter`.

**Spec:** `docs/superpowers/specs/2026-12-21-retailer-partner-design.md`

## Global Constraints

- The spec's fixed decisions 1–10 apply to every task.
- Migrations are idempotent: `IF NOT EXISTS`, `ADD COLUMN IF NOT EXISTS`, constraints in `DO` blocks.
- No role checks in route files; only `auth/permissions.js` reads `role`.
- Every partner write adds an `audit_log` row in the same transaction.
- Money is integer paise in JS, `NUMERIC` in SQL.

## Review Focus

- Two requests moving the same money at once (stop vs force-stop, two refunds, two top-up verifications) → exactly one journal.
- Server asleep for hours → sessions bill only to their target, no-shows and payouts catch up from timestamps.
- A manager passing another organisation's id in a request *body* (outlet assignment, refund, tariff target, pack scan) → 404.
- Wallet money already held by a booking being spent elsewhere → refused.
- Database that already has riders, balances, bookings and stock → migrations keep balances equal to the ledger and do not rewrite old bookings.

## Test harness

`backend/testing/globalSetup.js` starts embedded PostgreSQL (or uses
`TEST_DATABASE_URL`) and builds a migrated template database.
`testing/db.js` gives each test file its own copy and asserts in `afterAll` that
debits equal credits overall and per journal. `testing/fixtures.js` builds two
organisations (A and B), each with an owner, a manager, a station, a swap point
and a rider.

## Phase 0 — foundations

- [ ] Harness; `app.js` split from `server.js`; `db/migrate.js` exports `migrate(client)`.
- [ ] Migrations `0007`, `0008`, `0009`.
- [ ] `auth/otp.js`, `auth/tokens.js`, `middleware/auth.js`, `routes/auth.js` (refresh, step-up, devices, logout). Tests: `utils/auth.test.js` — hashing, three limits, revoked device refused on next request, step-up freshness.
- [ ] `ledger/ledger.js`: `splitSale(paise, {gstPct, commissionBps})`, `postJournal(client, {kind, key, entries, …})`. Tests: ₹118 example, unbalanced journal rejected, replayed key posts once.
- [ ] `services/billing.js` + `utils/sessionFinalize.js`, swap redeem, top-up on the ledger; price and power snapshot. Tests: `utils/money.test.js` — price change mid-session, double top-up verify, holds.
- [ ] `services/audit.js`, `jobs/queue.js`, `jobs/sweeps.js` (auto-stop). Flutter `ApiService` silent refresh.

## Phase 1 — partners and outlets

- [ ] `auth/permissions.js` with `authorize`; `routes/partner/orgs.js` (apply, me, org, members, invites); `routes/partner/outlets.js` (outlets, connectors, status, maintenance); `routes/admin.js`; `services/notify.js`; rider routes show only live outlets.
- [ ] Tests: `utils/partnerIsolation.test.js` walks every partner endpoint with B's ids as A's manager; `utils/onboarding.test.js`.
- [ ] Flutter `lib/partner/`: `partner_api.dart`, `partner_provider.dart`, shell with route guard, apply, outlets, team, admin approvals.

## Phase 2 — operations

- [ ] `services/bookings.js` (holds, check-in, no-show), live view, force-stop. Tests: stop vs force-stop bills once; no-show sweep.
- [ ] `services/pricing.js` + tariff routes. Tests: approval race, >50% confirmation, hour boundary, existing booking keeps price.
- [ ] `0010`, `services/inventory.js`, pack scan, stolen block, low stock. Tests: same pack twice at once, stock returns to full, stolen never released.
- [ ] Flutter live ops (10 s poll), scanner, tariffs, rider booking QR.

## Phase 3 — money

- [ ] `services/refunds.js`, `payouts.js`, `razorpayRoute.js`, `exports.js`, `invoices.js`, webhook route, earnings and statements.
- [ ] Tests: `utils/refunds.test.js` (caps, balanced journal), `utils/payouts.test.js` (webhook replay, duplicate transfer, failed retry), `utils/exports.test.js`.
- [ ] Flutter earnings, payouts, refunds.

## Phase 4 — insight and service

- [ ] `0011`, reports, reliability, reviews, incidents, preferences, care tickets + consent, rider GET additions.
- [ ] Tests: `utils/insight.test.js`, and isolation list extended.
- [ ] Flutter reports, reviews, incidents, service desk, rider report-a-problem, care tickets on server.
- [ ] README, `.env.example`, `flutter analyze`, `flutter test`, `flutter build web`.

## Progress notes

### Phase 0 — shipped

Hashed, rate-limited login codes; 15-minute access tokens with revocable
refresh tokens and silent renewal in the app; double-entry ledger carrying
top-ups, session payments and swaps (existing balances get opening journals);
price and power stored on each session; server-side auto-stop on pg-boss;
append-only audit log. Tests run against a real PostgreSQL 17.

**Next:** partners, outlets, permissions and the partner mode shell.

### Phase 1 — shipped

One permissions map and `authorize`; applications, staff approval, teams and
invites; outlets, pack types and connectors with a draft → review → live
lifecycle; maintenance that cancels bookings and tells riders; riders see live
outlets only; partner mode in the app (home, outlets, team, staff approvals) and
a rider notifications screen. An isolation test walks every partner route.

**Next:** live operations, booking holds and no-shows, tariffs, pack inventory.

### Phase 2 — shipped

Live view (rider shown as first name, last 4 digits, model and plate) with
force-stop; booking holds, price snapshot, QR check-in, automatic and manual
no-show; owner tariffs and manager proposals on Indian hour boundaries with
off-peak bands; battery packs tracked one by one with scanning, quarantine, the
permanent stolen block and low-stock alerts. Cancelling or arriving after the
check-in window counts as a no-show even if the sweep has not run yet.

**Next:** refunds, payouts through Razorpay Route (test mode), earnings,
statements, exports and invoices.

### Phase 3 — shipped

Refunds with role limits and automatic credit for failed sessions; weekly
payouts through Razorpay Route (test keys only) with signed, replay-safe
webhooks; earnings, statements, draft invoices; formula-safe CSV exports, with
large ones built in the background; money screens in the app.

Open TODOs: TODO(CA) on invoice and GST treatment; TODO(Razorpay Route) for
Route approval, account activation and idempotency-key expiry.

**Next:** reports, reliability score, reviews, incidents, Care tickets.

### Phase 4 — shipped

Seven owner reports with CSV; a nightly reliability score that replaces the fixed
rating; reviews with one reply; problem reports; notification preferences; Care
tickets on the server with a consent-gated service desk queue; riders see the
operator, GST split, coming price changes and maintenance reasons. Screen tests
render every partner screen against responses recorded from the backend.

**Next:** nothing in this plan. Open items are the TODO(CA) and
TODO(Razorpay Route) notes and a run on real devices before release.
