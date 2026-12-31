# Moving the backend to AWS

`ecocharge.yaml` creates a small server (Node, automatic HTTPS) and a managed
Postgres database. You do everything on the AWS website; no access keys needed.

Render and Neon keep running until the last step.

These steps are for prod. For another environment, see
[Other environments](#other-environments).

## Before you start

- The server downloads its code from GitHub `master`, so push first.
- Have Render's **Environment** page open. Use those values, not your local ones.

## With your boss

1. Sign in at <https://console.aws.amazon.com> and choose the region
   **Asia Pacific (Mumbai)** at the top right.
2. Set a spending alert: **Billing → Budgets → Create budget**.
3. **Systems Manager → Parameter Store → Create parameter**, twice.
   Both are type **SecureString**.
   - `/ecocharge/db-password`: a new password, 24 or more letters and numbers.
   - `/ecocharge/env`: all of Render's variables, one `NAME=value` per line.
     Include `DATABASE_URL` (the Neon address): the server copies your data
     from it. Keep the same `JWT_SECRET`, or everyone is logged out.
4. **CloudFormation → Create stack → Upload a template file** →
   `ecocharge.yaml`. Name it `ecocharge`. Pick the default VPC, one subnet for
   the server and two or more for the database. Leave the domain empty unless
   you have one. Tick the box about IAM resources and create it. Allow about
   15 minutes.
5. Open the **Outputs** tab, then open `ServerAddress` + `/health`. The server
   needs a few more minutes after the stack says complete.
6. **EC2 → Instances → ecocharge-server → Connect → Session Manager**, then:

       sudo ecocharge-copy-data

   It should end with `Copy complete.`

The server sets `DIRECT_DATABASE_URL` itself, so background jobs run. Do not
include `EXPOSE_OTP_IN_RESPONSE=true` in `/ecocharge/env`: with it, anyone who
knows a phone number can sign in as it.

## Switching over

Do this in one sitting: anything saved on Render after the last copy is lost.

1. In Render, **Suspend** the service.
2. On the AWS server: `sudo ecocharge-copy-data --replace`
3. In the SMS Gateway phone app, change the webhook address to
   `ServerAddress` + `/api/tracker/sms-hook`.
4. In `frontend/lib/services/api_service.dart`, change the default
   `API_BASE_URL` to `ServerAddress`, then build and install a new APK.
5. Delete `.github/workflows/keep-render-awake.yml`.

To go back before you delete anything: resume the Render service and reinstall
the old APK. Data saved on AWS in the meantime stays on AWS.

Delete Neon and Render only after a week or so without problems.

## Later

| Task | On the server |
|---|---|
| Deploy new code (after pushing) | `sudo ecocharge-update` |
| Apply changed settings | `sudo ecocharge-configure` |
| Read app logs | `sudo journalctl -u ecocharge -n 100` |
| First-boot problems | `sudo cat /var/log/ecocharge-setup.log` |

## Other environments

Create a second stack from the same file, with these changes:

- Name it `ecocharge-uat` and set **Environment** to `uat`. It then runs the
  `uat` branch. `dev` and `test` work the same way.
- Name the two Parameter Store values `/ecocharge-uat/db-password` and
  `/ecocharge-uat/env`.
- Fill in `/ecocharge-uat/env` from `environments/uat/backend.env.example`, with
  a new `JWT_SECRET`. Leave out `DATABASE_URL`, and skip `ecocharge-copy-data`:
  prod's customers must not end up in a test database.

Each stack is billed separately.

## If creating the stack fails

- **Backup retention error:** set `BackupRetentionDays` to 1.
- **Not authorised:** your login needs rights for CloudFormation, EC2, RDS, IAM
  roles and Parameter Store.
- A failed stack can be deleted and created again. A finished one has deletion
  protection on the database: turn that off in RDS before deleting.
