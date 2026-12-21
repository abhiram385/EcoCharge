-- Double-entry ledger. users.wallet_balance stays as a cached copy of each
-- rider_wallet account, updated in the same transaction as the post.

CREATE TABLE IF NOT EXISTS ledger_accounts (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    kind VARCHAR(20) NOT NULL,
    owner_id UUID,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
DO $$ BEGIN
  ALTER TABLE ledger_accounts ADD CONSTRAINT ledger_accounts_kind_valid CHECK (
    kind IN ('rider_wallet', 'retailer_payable', 'platform_revenue', 'tax_payable', 'gateway_clearing', 'refunds'));
EXCEPTION WHEN duplicate_object THEN NULL; END $$;
CREATE UNIQUE INDEX IF NOT EXISTS idx_ledger_accounts_unique
  ON ledger_accounts(kind, COALESCE(owner_id, '00000000-0000-0000-0000-000000000000'::uuid));

CREATE TABLE IF NOT EXISTS ledger_journals (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    kind VARCHAR(30) NOT NULL,
    reference_type VARCHAR(30),
    reference_id VARCHAR(64),
    idempotency_key VARCHAR(160) NOT NULL UNIQUE,
    org_id UUID REFERENCES retailer_orgs(id),
    station_id UUID,
    swap_point_id UUID,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS idx_journals_org ON ledger_journals(org_id, created_at);
CREATE INDEX IF NOT EXISTS idx_journals_reference ON ledger_journals(reference_type, reference_id);

CREATE TABLE IF NOT EXISTS ledger_entries (
    id BIGSERIAL PRIMARY KEY,
    journal_id UUID NOT NULL REFERENCES ledger_journals(id),
    account_id UUID NOT NULL REFERENCES ledger_accounts(id),
    debit NUMERIC(12,2) NOT NULL DEFAULT 0,
    credit NUMERIC(12,2) NOT NULL DEFAULT 0
);
DO $$ BEGIN
  ALTER TABLE ledger_entries ADD CONSTRAINT ledger_entries_one_side
    CHECK (debit >= 0 AND credit >= 0 AND (debit = 0) <> (credit = 0));
EXCEPTION WHEN duplicate_object THEN NULL; END $$;
CREATE INDEX IF NOT EXISTS idx_entries_journal ON ledger_entries(journal_id);
CREATE INDEX IF NOT EXISTS idx_entries_account ON ledger_entries(account_id);

CREATE OR REPLACE FUNCTION check_journal_balanced() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  IF (SELECT SUM(debit) <> SUM(credit) FROM ledger_entries WHERE journal_id = NEW.journal_id) THEN
    RAISE EXCEPTION 'journal % does not balance', NEW.journal_id USING ERRCODE = 'check_violation';
  END IF;
  RETURN NULL;
END $$;
DROP TRIGGER IF EXISTS ledger_entries_balanced ON ledger_entries;
CREATE CONSTRAINT TRIGGER ledger_entries_balanced AFTER INSERT ON ledger_entries
  DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION check_journal_balanced();

DROP TRIGGER IF EXISTS ledger_journals_append_only ON ledger_journals;
CREATE TRIGGER ledger_journals_append_only BEFORE UPDATE OR DELETE OR TRUNCATE ON ledger_journals
  FOR EACH STATEMENT EXECUTE FUNCTION refuse_change();
DROP TRIGGER IF EXISTS ledger_entries_append_only ON ledger_entries;
CREATE TRIGGER ledger_entries_append_only BEFORE UPDATE OR DELETE OR TRUNCATE ON ledger_entries
  FOR EACH STATEMENT EXECUTE FUNCTION refuse_change();

CREATE TABLE IF NOT EXISTS payouts (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    org_id UUID NOT NULL REFERENCES retailer_orgs(id),
    period_start TIMESTAMPTZ NOT NULL,
    period_end TIMESTAMPTZ NOT NULL,
    gross NUMERIC(12,2) NOT NULL,
    tax NUMERIC(12,2) NOT NULL,
    commission NUMERIC(12,2) NOT NULL,
    refunds NUMERIC(12,2) NOT NULL,
    net NUMERIC(12,2) NOT NULL,
    status VARCHAR(20) NOT NULL DEFAULT 'pending',
    razorpay_transfer_id VARCHAR(64),
    attempts INT NOT NULL DEFAULT 0,
    last_error TEXT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    UNIQUE (org_id, period_end)
);
DO $$ BEGIN
  ALTER TABLE payouts ADD CONSTRAINT payouts_status_valid
    CHECK (status IN ('pending', 'transferred', 'settled', 'failed'));
EXCEPTION WHEN duplicate_object THEN NULL; END $$;

-- transfer_key is the idempotency key of the current attempt: kept while the
-- outcome is unknown, replaced only after a definite failure.
ALTER TABLE payouts ADD COLUMN IF NOT EXISTS transfer_key UUID NOT NULL DEFAULT uuid_generate_v4();
ALTER TABLE payouts ADD COLUMN IF NOT EXISTS transfer_account VARCHAR(40);
ALTER TABLE payouts ADD COLUMN IF NOT EXISTS recovered NUMERIC(12,2) NOT NULL DEFAULT 0;

-- A journal can be paid out once, whatever happens to the job.
CREATE TABLE IF NOT EXISTS payout_items (
    journal_id UUID PRIMARY KEY REFERENCES ledger_journals(id),
    payout_id UUID NOT NULL REFERENCES payouts(id)
);
CREATE INDEX IF NOT EXISTS idx_payout_items_payout ON payout_items(payout_id);

CREATE TABLE IF NOT EXISTS refunds (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    org_id UUID REFERENCES retailer_orgs(id),
    user_id UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    session_id UUID REFERENCES charging_sessions(id),
    swap_id UUID REFERENCES swap_transactions(id),
    amount NUMERIC(10,2) NOT NULL CHECK (amount > 0),
    reason TEXT NOT NULL,
    created_by UUID REFERENCES users(id),
    automatic BOOLEAN NOT NULL DEFAULT FALSE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
-- Sent by the app with each refund, so a double tap refunds once.
ALTER TABLE refunds ADD COLUMN IF NOT EXISTS request_key VARCHAR(64);
CREATE UNIQUE INDEX IF NOT EXISTS idx_refunds_request ON refunds(org_id, request_key);
CREATE INDEX IF NOT EXISTS idx_refunds_org ON refunds(org_id, created_at);
CREATE INDEX IF NOT EXISTS idx_refunds_session ON refunds(session_id);
CREATE INDEX IF NOT EXISTS idx_refunds_swap ON refunds(swap_id);

CREATE TABLE IF NOT EXISTS webhook_events (
    event_id VARCHAR(100) PRIMARY KEY,
    received_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS invoices (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    org_id UUID NOT NULL REFERENCES retailer_orgs(id),
    month CHAR(7) NOT NULL,
    number VARCHAR(40) NOT NULL UNIQUE,
    data JSONB NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    UNIQUE (org_id, month)
);

CREATE TABLE IF NOT EXISTS export_jobs (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    org_id UUID NOT NULL REFERENCES retailer_orgs(id),
    requested_by UUID NOT NULL REFERENCES users(id),
    kind VARCHAR(40) NOT NULL,
    params JSONB NOT NULL DEFAULT '{}',
    status VARCHAR(20) NOT NULL DEFAULT 'pending',
    content TEXT,
    token_hash CHAR(64) NOT NULL,
    expires_at TIMESTAMPTZ NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

ALTER TABLE wallet_transactions DROP CONSTRAINT IF EXISTS wallet_transactions_type_valid;
DO $$ BEGIN
  ALTER TABLE wallet_transactions ADD CONSTRAINT wallet_transactions_type_valid
    CHECK (type IN ('topup', 'charge_debit', 'refund', 'battery_swap', 'no_show_fee'));
EXCEPTION WHEN duplicate_object THEN NULL; END $$;

-- Money riders already hold enters the ledger as an opening balance.
INSERT INTO ledger_accounts (kind) VALUES ('gateway_clearing') ON CONFLICT DO NOTHING;
INSERT INTO ledger_accounts (kind, owner_id)
  SELECT 'rider_wallet', id FROM users WHERE wallet_balance > 0 ON CONFLICT DO NOTHING;
INSERT INTO ledger_journals (kind, reference_type, reference_id, idempotency_key)
  SELECT 'opening_balance', 'user', id::text, 'opening:' || id FROM users WHERE wallet_balance > 0
  ON CONFLICT DO NOTHING;
INSERT INTO ledger_entries (journal_id, account_id, debit, credit)
  SELECT j.id, a.id, CASE WHEN a.kind = 'gateway_clearing' THEN u.wallet_balance ELSE 0 END,
                     CASE WHEN a.kind = 'rider_wallet' THEN u.wallet_balance ELSE 0 END
    FROM ledger_journals j
    JOIN users u ON j.idempotency_key = 'opening:' || u.id
    JOIN ledger_accounts a ON (a.kind = 'gateway_clearing' AND a.owner_id IS NULL)
                           OR (a.kind = 'rider_wallet' AND a.owner_id = u.id)
   WHERE NOT EXISTS (SELECT 1 FROM ledger_entries e WHERE e.journal_id = j.id);
