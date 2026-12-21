-- Partner side: organisations, members, sessions/devices, outlet ownership,
-- audit log and in-app notifications. Safe to re-run.

CREATE TABLE IF NOT EXISTS retailer_orgs (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    legal_name VARCHAR(200) NOT NULL,
    display_name VARCHAR(120) NOT NULL,
    gst_number VARCHAR(15),
    address VARCHAR(300),
    outlet_kinds TEXT[] NOT NULL DEFAULT '{}',
    status VARCHAR(20) NOT NULL DEFAULT 'applied',
    status_reason TEXT,
    commission_bps INT NOT NULL DEFAULT 1000,
    razorpay_linked_account_id VARCHAR(64),
    payouts_on_hold BOOLEAN NOT NULL DEFAULT FALSE,
    manager_refund_cap_txn NUMERIC(10,2) NOT NULL DEFAULT 200,
    manager_refund_cap_day NUMERIC(10,2) NOT NULL DEFAULT 1000,
    no_show_fee NUMERIC(10,2) NOT NULL DEFAULT 0,
    booking_hold_amount NUMERIC(10,2),
    verified_by UUID REFERENCES users(id),
    verified_at TIMESTAMPTZ,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

DO $$ BEGIN
  ALTER TABLE retailer_orgs ADD CONSTRAINT retailer_orgs_valid CHECK (
    status IN ('applied', 'verified', 'active', 'suspended')
    AND commission_bps BETWEEN 0 AND 10000
    AND outlet_kinds <@ ARRAY['charging', 'swap', 'service_desk']::text[]
    AND manager_refund_cap_txn >= 0 AND manager_refund_cap_day >= 0 AND no_show_fee >= 0);
EXCEPTION WHEN duplicate_object THEN NULL; END $$;

CREATE TABLE IF NOT EXISTS org_members (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    org_id UUID NOT NULL REFERENCES retailer_orgs(id) ON DELETE CASCADE,
    user_id UUID REFERENCES users(id) ON DELETE CASCADE,
    invited_phone VARCHAR(20) NOT NULL,
    role VARCHAR(20) NOT NULL,
    status VARCHAR(20) NOT NULL DEFAULT 'invited',
    invited_by UUID REFERENCES users(id),
    joined_at TIMESTAMPTZ,
    removed_at TIMESTAMPTZ,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

DO $$ BEGIN
  ALTER TABLE org_members ADD CONSTRAINT org_members_valid CHECK (
    role IN ('retailer', 'retail_manager') AND status IN ('invited', 'active', 'removed'));
EXCEPTION WHEN duplicate_object THEN NULL; END $$;

CREATE UNIQUE INDEX IF NOT EXISTS idx_org_members_phone ON org_members(org_id, invited_phone) WHERE status <> 'removed';
CREATE UNIQUE INDEX IF NOT EXISTS idx_org_members_user ON org_members(org_id, user_id) WHERE status <> 'removed';
CREATE INDEX IF NOT EXISTS idx_org_members_by_user ON org_members(user_id);
CREATE INDEX IF NOT EXISTS idx_org_members_by_phone ON org_members(invited_phone);

ALTER TABLE stations ADD COLUMN IF NOT EXISTS org_id UUID REFERENCES retailer_orgs(id);
ALTER TABLE stations ADD COLUMN IF NOT EXISTS status VARCHAR(20) NOT NULL DEFAULT 'live';
ALTER TABLE stations ADD COLUMN IF NOT EXISTS opening_hours JSONB;
ALTER TABLE stations ALTER COLUMN rating DROP DEFAULT;
ALTER TABLE swap_points ADD COLUMN IF NOT EXISTS org_id UUID REFERENCES retailer_orgs(id);
ALTER TABLE swap_points ADD COLUMN IF NOT EXISTS status VARCHAR(20) NOT NULL DEFAULT 'live';
ALTER TABLE swap_points ADD COLUMN IF NOT EXISTS opening_hours JSONB;
ALTER TABLE swap_points ALTER COLUMN rating DROP DEFAULT;

DO $$ BEGIN
  ALTER TABLE stations ADD CONSTRAINT stations_status_valid
    CHECK (status IN ('draft', 'pending_review', 'live', 'paused', 'closed'));
EXCEPTION WHEN duplicate_object THEN NULL; END $$;
DO $$ BEGIN
  ALTER TABLE swap_points ADD CONSTRAINT swap_points_status_valid
    CHECK (status IN ('draft', 'pending_review', 'live', 'paused', 'closed'));
EXCEPTION WHEN duplicate_object THEN NULL; END $$;

CREATE INDEX IF NOT EXISTS idx_stations_org ON stations(org_id);
CREATE INDEX IF NOT EXISTS idx_swap_points_org ON swap_points(org_id);

CREATE TABLE IF NOT EXISTS member_outlets (
    member_id UUID NOT NULL REFERENCES org_members(id) ON DELETE CASCADE,
    station_id UUID REFERENCES stations(id) ON DELETE CASCADE,
    swap_point_id UUID REFERENCES swap_points(id) ON DELETE CASCADE,
    CONSTRAINT member_outlets_one_outlet CHECK (num_nonnulls(station_id, swap_point_id) = 1)
);
CREATE UNIQUE INDEX IF NOT EXISTS idx_member_outlets_station ON member_outlets(member_id, station_id) WHERE station_id IS NOT NULL;
CREATE UNIQUE INDEX IF NOT EXISTS idx_member_outlets_swap ON member_outlets(member_id, swap_point_id) WHERE swap_point_id IS NOT NULL;

CREATE TABLE IF NOT EXISTS platform_admins (
    user_id UUID PRIMARY KEY REFERENCES users(id) ON DELETE CASCADE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- One row per signed-in device. The refresh token itself is never stored.
CREATE TABLE IF NOT EXISTS refresh_tokens (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    user_id UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    device_label VARCHAR(120),
    token_hash CHAR(64) NOT NULL UNIQUE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    last_used_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    revoked_at TIMESTAMPTZ,
    stepped_up_at TIMESTAMPTZ
);
CREATE INDEX IF NOT EXISTS idx_refresh_tokens_user ON refresh_tokens(user_id);

-- Login codes are stored as keyed hashes from now on.
ALTER TABLE otp_codes ADD COLUMN IF NOT EXISTS code_hash CHAR(64);
ALTER TABLE otp_codes ADD COLUMN IF NOT EXISTS purpose VARCHAR(10) NOT NULL DEFAULT 'login';
ALTER TABLE otp_codes ADD COLUMN IF NOT EXISTS request_ip VARCHAR(64);
ALTER TABLE otp_codes ALTER COLUMN code DROP NOT NULL;
UPDATE otp_codes SET code = NULL, consumed = TRUE WHERE code IS NOT NULL;
CREATE INDEX IF NOT EXISTS idx_otp_codes_ip ON otp_codes(request_ip, created_at);

CREATE TABLE IF NOT EXISTS otp_locks (
    phone VARCHAR(20) PRIMARY KEY,
    failed_attempts INT NOT NULL DEFAULT 0,
    locked_until TIMESTAMPTZ
);

-- Connector maintenance.
ALTER TABLE connectors ADD COLUMN IF NOT EXISTS status_reason TEXT;
ALTER TABLE connectors ADD COLUMN IF NOT EXISTS status_until TIMESTAMPTZ;
ALTER TABLE connectors ADD COLUMN IF NOT EXISTS last_heartbeat_at TIMESTAMPTZ;
ALTER TABLE connectors DROP CONSTRAINT IF EXISTS connectors_status_valid;
DO $$ BEGIN
  ALTER TABLE connectors ADD CONSTRAINT connectors_status_valid
    CHECK (status IN ('available', 'occupied', 'offline', 'maintenance'));
EXCEPTION WHEN duplicate_object THEN NULL; END $$;

-- When a connector goes out of service and comes back, for uptime figures.
CREATE TABLE IF NOT EXISTS connector_status_log (
    id BIGSERIAL PRIMARY KEY,
    connector_id UUID NOT NULL REFERENCES connectors(id) ON DELETE CASCADE,
    is_down BOOLEAN NOT NULL,
    at TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS idx_connector_status_log ON connector_status_log(connector_id, at);

CREATE OR REPLACE FUNCTION log_connector_downtime() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE was_down BOOLEAN := FALSE;
BEGIN
  IF TG_OP = 'UPDATE' THEN was_down := OLD.status IN ('offline', 'maintenance'); END IF;
  IF was_down IS DISTINCT FROM (NEW.status IN ('offline', 'maintenance')) THEN
    INSERT INTO connector_status_log (connector_id, is_down)
    VALUES (NEW.id, NEW.status IN ('offline', 'maintenance'));
  END IF;
  RETURN NEW;
END $$;
DROP TRIGGER IF EXISTS connectors_downtime ON connectors;
CREATE TRIGGER connectors_downtime AFTER INSERT OR UPDATE OF status ON connectors
  FOR EACH ROW EXECUTE FUNCTION log_connector_downtime();

-- Append-only: rows can be added, never changed or removed.
CREATE TABLE IF NOT EXISTS audit_log (
    id BIGSERIAL PRIMARY KEY,
    actor_user_id UUID,
    org_id UUID,
    action VARCHAR(60) NOT NULL,
    entity VARCHAR(40) NOT NULL,
    entity_id VARCHAR(64),
    before JSONB,
    after JSONB,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS idx_audit_org ON audit_log(org_id, id DESC);

CREATE OR REPLACE FUNCTION refuse_change() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  RAISE EXCEPTION '% is append-only', TG_TABLE_NAME;
END $$;
DROP TRIGGER IF EXISTS audit_log_append_only ON audit_log;
CREATE TRIGGER audit_log_append_only BEFORE UPDATE OR DELETE OR TRUNCATE ON audit_log
  FOR EACH STATEMENT EXECUTE FUNCTION refuse_change();

CREATE TABLE IF NOT EXISTS notifications (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    user_id UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    kind VARCHAR(30) NOT NULL,
    title VARCHAR(150) NOT NULL,
    body TEXT NOT NULL,
    send_sms BOOLEAN NOT NULL DEFAULT FALSE,
    sms_sent_at TIMESTAMPTZ,
    read_at TIMESTAMPTZ,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS idx_notifications_user ON notifications(user_id, created_at DESC);

CREATE TABLE IF NOT EXISTS notification_preferences (
    user_id UUID PRIMARY KEY REFERENCES users(id) ON DELETE CASCADE,
    sms BOOLEAN NOT NULL DEFAULT TRUE,
    booking_updates BOOLEAN NOT NULL DEFAULT TRUE,
    low_stock BOOLEAN NOT NULL DEFAULT TRUE,
    payouts BOOLEAN NOT NULL DEFAULT TRUE,
    reviews BOOLEAN NOT NULL DEFAULT TRUE
);
