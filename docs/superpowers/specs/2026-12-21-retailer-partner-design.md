# Retailer partner side — design

Status: approved (scope and fixed decisions given in the request)
Date: 2026-12-21

## Context

EcoCharge has only a rider side. This adds a partner side for businesses that
run charging stations and swap points, plus a small platform admin role.

## Gaps confirmed in the code before fixing

| Gap | Confirmed in |
|---|---|
| No owner column on `stations` / `swap_points` | `0001`, `0003` |
| JWT holds only id and phone, 30 days, no refresh or revocation | `routes/auth.js`, `middleware/auth.js` |
| `users.wallet_balance` + `wallet_transactions`, no ledger | `utils/sessionFinalize.js`, `routes/swap.js`, `routes/wallet.js` |
| Cost reads `connectors.price_per_kwh` at stop time (power is read live too) | `routes/sessions.js` |
| Auto-stop only on rider poll | `GET /api/sessions/active` |
| `available_count` only ever decremented | `routes/swap.js` |
| Connector status is available / occupied / offline only | `0002` |
| `no_show` never set; bookings place no hold | `routes/bookings.js` |
| `rating` defaults to 4.5 (seed data hand-picks other values) | `0001`, `0003`, `seed.sql` |
| Care tickets in `shared_preferences` | `frontend/lib/care/care_store.dart` |
| OTP stored in plain text (also printed to the log), echoed when `EXPOSE_OTP_IN_RESPONSE` | `routes/auth.js`, `utils/sms.js` |

Found while reading, fixed on the way: two concurrent top-up verifications
could credit twice; a manual stop could bill past a full battery; a retailer
controlled station name would reach the rider CSV unescaped.

## Fixed decisions (from the request)

1. EcoCharge is merchant of record. The rider wallet only ever pays EcoCharge.
2. Prices are tax-inclusive. GST (`GST_RATE_PCT`, default 18) is split at settlement.
3. Payouts use Razorpay Route linked accounts, test keys only. Only
   `razorpay_linked_account_id` is stored.
4. Partner mode is inside the same Flutter app and builds for web.
5. Roles are read from the database on every request.
6. One `authorize(action, resource)` and one permissions map in
   `backend/auth/permissions.js`. Another retailer's resource is a 404.
7. Partner views show a rider's first name, last 4 phone digits, vehicle model and plate.
8. pg-boss on Neon through `DIRECT_DATABASE_URL`. Charges come from timestamps.
9. Live screen polls every 10 seconds.
10. No idle fee.

## Identity and access

- Access token: 15 minutes (`ACCESS_TOKEN_TTL`), `{sub, phone, sid}`.
- Refresh token: random, stored as a SHA-256 hash in `refresh_tokens`, valid 30
  days from login, not rotated (the row is the "device").
- Every authenticated request checks the `sid` row is not revoked. Old 30-day
  tokens have no `sid` and are refused: riders sign in once more.
- Step-up: `POST /api/auth/step-up` with no body sends a code; with `{code}`
  stamps the device row. Valid 5 minutes.
- OTP: HMAC-SHA256 hash only. 3 codes per phone per 10 minutes, 10 per IP per
  hour, 5 wrong tries locks the phone for 15 minutes. All counted in Postgres so
  they survive restarts. The code is logged only when `SMS_PROVIDER=console`.

## Authorisation

`permissions.js` maps an action to `{roles, admin, stepUp, read}`.
`authorize(action, resource)` resolves the resource to `{orgId, stationId?,
swapPointId?}`, then: not found, no membership in that organisation, or a
manager outside their outlets → 404; role lacks the action → 403; stale
step-up → 403 `step_up_required`; suspended organisation and a write → 403.
List endpoints narrow to `req.access.outlets` (null means all).

## Money

Amounts are computed in paise. For gross G, rate r and commission c bps:
`tax = round(G*r/(100+r))`, `commission = round((G-tax)*c/10000)`,
`payable = G - tax - commission`. ₹118 → tax 18, commission 10, payable 90.

| Event | Debit | Credit |
|---|---|---|
| Top-up | gateway_clearing | rider_wallet |
| Sale (session, swap, no-show fee) | rider_wallet | tax_payable, platform_revenue, retailer_payable |
| Sale at an EcoCharge-owned outlet | rider_wallet | tax_payable, platform_revenue |
| Refund by a partner | tax_payable, platform_revenue, retailer_payable | rider_wallet |
| Automatic credit, failed session | tax_payable, platform_revenue, refunds | rider_wallet |
| Payout recovers that credit | retailer_payable | refunds |
| Payout transfer | retailer_payable | gateway_clearing |

- `ledger_journals.idempotency_key` is unique; `ledger_entries` has a deferred
  balance trigger; journals and entries are append-only.
- `users.wallet_balance` is updated inside `postJournal`. Migration 0009 posts
  an opening journal for every existing balance.
- TODO(CA): tax treatment of the retailer-to-EcoCharge supply invoice.

## Rules chosen where the request was silent

These are the calls a reviewer should check.

- **Booking hold**: a flat `BOOKING_HOLD_AMOUNT` (default ₹50), overridable per
  organisation. A hold moves no money; it reduces what the wallet can spend.
  Bookings made before this change have no hold and are never swept.
- **No-show fee**: per organisation, default 0, never more than the hold.
- **Booking price**: the price for the slot start is stored on the booking and
  used by the session. Starting a session on a connector you have booked for
  now uses that booking even if the app does not send its id.
- **Force-stop with an empty wallet**: the session still stops; what the wallet
  can cover is charged and the rest is stored as `unpaid_amount`.
- **Failed session**: ended with `fault: true` having delivered under
  `FAILED_SESSION_MAX_KWH` (0.5) → whatever was billed is credited back.
- **Refund caps**: per transaction counts all of that manager's refunds on it,
  so splitting does not work. The day is an IST calendar day.
- **Hour boundaries** and off-peak bands are IST.
- **Maintenance** cancels confirmed bookings starting before the expected
  return time, and is refused while a session is running.
- **Rating**: `rating` is now reliability ÷ 20 (0 when there is no data) and
  `reliability` (0–100 or null) and `reviewStars` are new fields.
  Reliability = 60% session success + 30% uptime + 10% incident-free, 30 days.
- **Swap returns**: the pack the rider last took from that vehicle comes back as
  `charging`. At EcoCharge-owned points, which have no operator, an unknown
  returned pack is registered and packs charge after
  `PLATFORM_PACK_CHARGE_MINUTES` (60). Existing stock is turned into pack rows
  with `LEGACY-` serials.
- **Replies, reports, money views**: owner only. Managers see outlet takings on
  the live screen.
- **Endpoints added** beyond the list because the feature needs them: swap point
  edit/submit/pack types, payout account, tariff reject, admin lists, rider
  notifications, reviews, care tickets and consent.

## Data model

Migrations 0007–0011 as given in the request, plus these columns and tables:
`otp_codes.code_hash/purpose/request_ip`, `otp_locks`,
`refresh_tokens.stepped_up_at`, `retailer_orgs.status_reason/no_show_fee/
booking_hold_amount`, `connector_status_log`, `charging_sessions.
power_kw_snapshot/unpaid_amount`, `bookings.price_per_kwh_snapshot/tariff_id`,
`tariffs.approved_at`, `ledger_journals.org_id/station_id/swap_point_id`,
`payout_items`, `refunds`, `webhook_events`, `invoices`, `export_jobs`,
`swap_stock_events`, `notifications`, `notification_preferences`,
`care_tickets`, `care_consents`, reliability columns on outlets.

## Background jobs

Sweeps (auto-stop, no-show, tariffs, platform packs, notifications, exports)
run every minute and once at start; payouts weekly (Monday, and caught up at
start); reliability nightly. Each sweep is a plain function of `now`, so it is
tested without pg-boss. Without `DIRECT_DATABASE_URL` jobs are off and a
warning is logged.

## Out of scope

Real charger telemetry, push notifications, WebSockets, idle fees, iOS build
verification (no Mac available).
