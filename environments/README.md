# Environments

One codebase, four stages. Only the settings differ.

| | Branch | Runs on | Data | Purpose |
|---|---|---|---|---|
| DEV | `dev` | your computer | made up | building things |
| TEST | `test` | GitHub Actions | a throwaway database per run | automated tests |
| UAT | `uat` | a hosted server | made up | people try it before release |
| PROD | `master` | Render | real | customers |

TEST has no server or settings file: the tests set up everything they need.
PROD stays on `master` because Render and the AWS template already use it.

## Moving a change to PROD

Open a pull request for each step and merge it once the checks are green:

    dev  →  test  →  uat  →  master

Use **Create a merge commit**, not squash, or the branches drift apart.
`.github/workflows/ci.yml` runs the backend and app tests at every step and
fails a pull request that skips a stage.

For an urgent fix, branch from `master` as `hotfix/<name>` and open the pull
request straight to `master`. Then merge `master` back into `dev`.

## Running each one

**DEV**

    cp environments/dev/backend.env.example backend/.env
    cd backend && npm install && npm run migrate && npm run db:seed && npm run dev
    cd frontend && flutter run --dart-define-from-file=../environments/dev/app.json

`10.0.2.2` is how the Android emulator reaches your computer. On a real phone,
use your computer's Wi-Fi address instead.

**UAT** needs its own server and its own empty database:

1. Create a server that deploys the `uat` branch, with `backend` as its folder.
2. Enter the settings from `uat/backend.env.example`.
3. Run `npm run migrate` and `npm run db:seed` against the UAT database.
4. Put the server's address in `uat/app.json`, then build the app:

       flutter build apk --release --dart-define-from-file=../environments/uat/app.json

UAT and PROD builds share an app ID, so one replaces the other on a phone.
UAT builds carry a corner ribbon.

On Render's free plan, put UAT in a separate workspace. A workspace gets 750 free
hours a month and the keep-awake job uses up to 744 of them for PROD. If they run
out, every free service in that workspace stops, PROD included.

**PROD**

    flutter build apk --release --dart-define-from-file=../environments/prod/app.json

## Safety checks

`APP_ENV` tells the server which environment it is; `/health` reports it.

- UAT and PROD refuse to start if sign-in codes would be shown in replies, if
  `JWT_SECRET` is missing, or if `NODE_ENV` is not `production`.
- PROD refuses to start if sign-in codes would only be logged, and refuses demo data.
- Only PROD accepts a live Razorpay key.

A server without `APP_ENV` skips these checks, so set it on the running PROD
server only after its other settings match `prod/backend.env.example`.

Never commit a filled-in settings file.
