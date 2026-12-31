# EcoCharge

An EV charging station finder & booking app — find nearby stations, book a
charging slot, start/stop a live charging session, and manage your wallet.

Visual identity is a light, warm "Meadow" theme (cream backgrounds, leaf
green + coral/amber accents) — deliberately different from typical dark,
industrial EV-app styling.

```
ecocharge/
├── backend/       Node.js + Express + PostgreSQL REST API
├── frontend/      Flutter app (Android, iOS and web)
├── environments/  Settings for DEV, TEST, UAT and PROD
├── deploy/        AWS template
├── docs/          Plans and specs
└── tools/         Demo on an emulated phone
```

## Features

- **Phone OTP login** — passwordless sign-in via SMS code
- **Explore** — nearby charging stations as a list or interactive map
- **Station details** — connector types, power, live availability, pricing, amenities
- **Book a slot** — pick a date/time and reserve a specific connector
- **Charge now** — start a live session with a real-time energy/cost gauge
- **Wallet** — top up balance, auto-debit on session stop, transaction history
- **History** — past charging sessions and bookings
- **Battery care** — tickets saved to your account and, if you choose, sent to a
  service desk; battery health is shared only with your permission
- **Reviews and problem reports** for any station or swap point you use

### Partner side

For businesses that run stations, swap points or a service desk. The same app
and the same sign-in: **Switch to Partner** appears once your number belongs to
an organisation, and **Become a partner** applies for one. One number can be a
rider, a manager for one business and the owner of another.

| | Owner (`retailer`) | Outlet manager (`retail_manager`) |
|---|---|---|
| Outlets | create, submit, move, pause | edit assigned outlets, connector status and maintenance |
| Operations | live view, force stop, check-in, stock | the same, on assigned outlets |
| Prices | set and approve | propose |
| Refunds | up to the full amount | ₹200 per transaction and ₹1,000 a day by default |
| Money, reports, team, audit log | yes | outlet takings only |

EcoCharge staff (`platform_admin`) approve retailers and outlets and flag stolen
battery packs. Managers only ever see a rider's first name, the last 4 digits of
the phone number and the vehicle's model and plate.

**Money.** EcoCharge is the merchant of record: a rider's wallet pays EcoCharge
and nobody else, and the retailer is paid as a supplier. Prices include GST.
Every movement is a balanced double-entry journal. Retailers are paid weekly
(weeks end Monday 00:00 India time) through Razorpay Route, **test mode only**;
bank details are held by Razorpay and never stored here.

## Environments

Work moves one way: `dev` → `test` → `uat` → `master` (PROD). See
[environments](environments/README.md).

## Backend setup

```bash
cd backend
cp .env.example .env      # then edit DATABASE_URL, JWT_SECRET, etc.
npm install

# Create the Postgres database first, e.g.:
#   createdb ecocharge
npm run migrate            # applies versioned migrations in backend/db/migrations
npm run db:seed            # optional: demo Bhopal stations (dev convenience, not run in prod)

npm run dev                # http://localhost:4000
npm test                   # starts its own throwaway PostgreSQL

# Give someone EcoCharge staff access (they must have signed in once):
npm run db:make-admin -- <phone number as they sign in with it>
```

Set `DIRECT_DATABASE_URL` or the background jobs stay off. See
`.env.example` for every setting.

Health check: `GET http://localhost:4000/health`

### Wiring up real SMS

OTP delivery goes through `utils/sms.js`. By default (`SMS_PROVIDER=console`,
or unset) it logs the code to the console instead of sending SMS, so you can
test without an SMS account — codes are also returned in the API response
when `EXPOSE_OTP_IN_RESPONSE=true` (off by default; never turn it on where real
people sign in). The code is also written to the server log whichever provider
is used.

To send real texts, use [SMS Gateway for Android](https://sms-gate.app) — no
DLT, no KYC, sends from a phone's own SIM:

1. Install the app on an Android phone that stays powered on with signal
   (Play Store, F-Droid, or the GitHub APK).
2. Enable **Cloud Server**, tap **Online**. The Cloud Server section then shows
   a username and password.
3. Set these in `.env` and deploy config:

   ```bash
   SMS_PROVIDER=smsgateway
   SMS_GATEWAY_USER=<from the app>
   SMS_GATEWAY_PASSWORD=<from the app>
   ```

Numbers are normalized to E.164 (`+91` is added to bare 10-digit numbers). In
cloud mode the message passes through the sms-gate.app relay before the phone
sends it; for a stricter setup run the app in local mode and set
`SMS_GATEWAY_URL=http://<phone-ip>:8080/3rdparty/v1` (backend must reach that
address).

No code changes needed to switch — `request-otp` returns `502` if the SMS
provider fails to send, so a failed delivery isn't reported to the client as
success.

### API summary

All routes need `Authorization: Bearer <access token>` except sign-in, the
Razorpay webhook (signed) and export links (the link's own token).

| Method | Path | Description |
|---|---|---|
| POST | /api/auth/request-otp | Send a code to a phone number |
| POST | /api/auth/verify-otp | Verify it; returns an access token and a refresh token |
| POST | /api/auth/refresh | New access token from a refresh token |
| POST | /api/auth/logout | Revoke a refresh token |
| GET | /api/auth/me | The signed-in user |
| POST | /api/auth/step-up | Send, then confirm, a fresh code for sensitive actions |
| GET, DELETE | /api/auth/devices, /api/auth/devices/:id | Signed-in devices; revoke one |
| GET | /api/stations/nearby, /api/stations/:id | Stations; detail has operator, GST split, coming prices, reliability |
| GET | /api/swap/nearby, /api/swap/:id | Swap points and their packs |
| POST | /api/swap/:id/redeem | Swap a battery |
| GET | /api/swap/history/me | Past swaps |
| GET, POST, PATCH, DELETE | /api/vehicles, /api/vehicles/:id | Your vehicles |
| GET, POST | /api/bookings | Your bookings; book a slot (holds wallet money) |
| POST | /api/bookings/:id/cancel | Cancel a booking |
| POST | /api/sessions/start, /api/sessions/:id/stop | Start and stop charging |
| PATCH | /api/sessions/:id/auto-stop | Set when charging stops on its own |
| GET | /api/sessions/active, /api/sessions/history | Current and past sessions |
| GET | /api/wallet | Balance, held amount and transactions |
| POST | /api/wallet/topup/order, /api/wallet/topup/verify | Add money through Razorpay |
| GET | /api/history/export | Your history as CSV |
| GET | /api/dashboard | Home screen summary |
| POST, GET | /api/tracker/ingest, /api/tracker/sms-hook, /api/tracker/:deviceId/latest | Vehicle tracker feed |
| GET, POST | /api/reviews | Read and write reviews |
| POST | /api/incidents | Report a problem |
| GET, PUT | /api/care/desks, /api/care/tickets, /api/care/tickets/:id, /api/care/consents | Care tickets and sharing |
| GET, POST, PATCH | /api/notifications, /api/notifications/:id/read, /api/notifications/preferences | Messages and what to be told |
| POST | /api/webhooks/razorpay | Transfer and settlement events |
| GET | /api/exports/:id?token= | Download a large export |

Partner routes, under `/api/partner`. Another organisation's records answer 404.

| Method | Path | Description |
|---|---|---|
| POST | /apply | Apply as a retailer |
| GET | /me | Your memberships and what each role may do |
| GET, PATCH | /orgs/:orgId | Business profile, refund limits, booking rules |
| GET, POST | /orgs/:orgId/members | The team; invite a manager by phone |
| PATCH, DELETE | /members/:id | Assign outlets; remove |
| POST | /invites/:id/accept | Accept an invitation |
| GET, POST | /orgs/:orgId/stations, /orgs/:orgId/swap-points | Outlets |
| PATCH | /stations/:id, /swap-points/:id | Edit, pause or close |
| POST | /stations/:id/submit, /swap-points/:id/submit | Send for review |
| POST | /connectors, /swap-points/:id/pack-types | Add equipment |
| PATCH, POST | /connectors/:id, /connectors/:id/status | Edit; maintenance and offline |
| GET | /stations/:id/live | Live operations (the app polls every 10 seconds) |
| POST | /sessions/:id/force-stop | Stop a session, with a reason |
| POST | /bookings/:id/check-in, /bookings/:id/no-show | Arrivals |
| GET | /swap-points/:id/inventory | Packs, stock and recent swaps |
| POST | /packs/scan | Receive, mark charged, quarantine or retire a pack |
| GET, POST | /tariffs | Prices; set or propose a change |
| POST | /tariffs/:id/approve, /tariffs/:id/reject | Decide a proposal |
| POST | /orgs/:orgId/payout-account | Attach or open a Razorpay linked account |
| GET | /orgs/:orgId/earnings, /orgs/:orgId/payouts | Money |
| GET | /orgs/:orgId/statements/:month, /orgs/:orgId/invoices/:month | Statements and draft invoices |
| GET, POST | /refunds | Refund history; give a refund |
| GET | /orgs/:orgId/audit | Activity log |
| GET | /orgs/:orgId/reports/:kind | usage-heatmap, energy, sessions, no-show-rate, swaps-per-day, stockout-minutes, outlet-comparison |
| GET, POST | /reviews, /reviews/:id/reply | Reviews and one reply each |
| GET, PATCH | /incidents, /incidents/:id | Reported problems |
| GET, PATCH | /care/tickets, /care/tickets/:id | Service desk queue |

Add `?format=csv` to statements, reports and the audit log to download them.
Exports over 500 rows come back as a link.

Staff routes, under `/api/admin`: `applications` (+ `/:id/approve`, `/:id/reject`),
`outlets` (+ `/:id/approve`, `/:id/reject`), `packs` (+ `/:id/flag-stolen`),
`orgs/:id/payouts-hold`, `payouts` (+ `/:id/retry`).

To try everything on an emulated phone with made-up data, see
[tools/demo](tools/demo/README.md).

## Frontend setup

Requires Flutter 3.x installed.

```bash
cd frontend
flutter create .            # generates platform folders (android/ios/etc.) matching this pubspec
flutter pub get
```

Then:
1. Add a Google Maps API key:
   - Android: replace `YOUR_GOOGLE_MAPS_API_KEY` in `android/app/src/main/AndroidManifest.xml`
   - iOS: add your key in `AppDelegate.swift` per the `google_maps_flutter` docs
2. Add the location usage description from `ios/Runner/Info.plist.snippet.xml`
   into the generated `ios/Runner/Info.plist`.
3. Point the app at your backend:
   ```bash
   flutter run --dart-define-from-file=../environments/dev/app.json
   ```
   Without this flag the app talks to **PROD** — see
   `lib/services/api_service.dart`.

## Project structure (frontend)

```
lib/
├── main.dart
├── theme/app_theme.dart        # colors, typography, component themes
├── models/                     # Station, Vehicle, Booking, Session, Wallet
├── services/api_service.dart   # single HTTP client for the whole app
├── providers/                  # Provider/ChangeNotifier state
└── screens/
    ├── splash_screen.dart
    ├── auth/                   # phone entry + OTP verify
    ├── home/                   # bottom-nav shell + explore (map/list)
    ├── station/                # station detail + connectors
    ├── booking/                # slot booking flow
    ├── session/                # live charging session screen
    ├── wallet/                 # balance + top-up + transactions
    ├── history/                # past sessions & bookings
    └── profile/                # vehicles + logout
```

## Notes for production

- Deploy the backend and the app together: older app builds cannot renew the new
  15-minute access tokens.
- TODO(CA): a chartered accountant has to confirm the GST treatment and the
  retailer-to-EcoCharge invoice before invoices are used as tax documents.
- TODO(Razorpay Route): Route must be enabled and each linked account activated;
  payouts refuse any key that is not `rzp_test_`.
- Swap the demo energy-delivery simulation (`utils/sessionMath.js`) for real
  OCPP/charger telemetry once you integrate with real chargers.
- Replace the demo stations in `db/seed.sql` with your real network.
