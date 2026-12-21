-- Scheduled tariffs, and the price each session, swap and booking was sold at.

CREATE TABLE IF NOT EXISTS tariffs (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    connector_id UUID REFERENCES connectors(id) ON DELETE CASCADE,
    swap_pack_id UUID REFERENCES swap_packs(id) ON DELETE CASCADE,
    price NUMERIC(8,2) NOT NULL,
    effective_at TIMESTAMPTZ NOT NULL,
    time_bands JSONB NOT NULL DEFAULT '[]',
    proposed_by UUID REFERENCES users(id),
    approved_by UUID REFERENCES users(id),
    approved_at TIMESTAMPTZ,
    status VARCHAR(20) NOT NULL DEFAULT 'proposed',
    created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

DO $$ BEGIN
  ALTER TABLE tariffs ADD CONSTRAINT tariffs_valid CHECK (
    num_nonnulls(connector_id, swap_pack_id) = 1 AND price > 0
    AND status IN ('proposed', 'scheduled', 'active', 'superseded'));
EXCEPTION WHEN duplicate_object THEN NULL; END $$;

CREATE INDEX IF NOT EXISTS idx_tariffs_connector ON tariffs(connector_id, effective_at DESC);
CREATE INDEX IF NOT EXISTS idx_tariffs_swap_pack ON tariffs(swap_pack_id, effective_at DESC);

ALTER TABLE charging_sessions ADD COLUMN IF NOT EXISTS org_id UUID REFERENCES retailer_orgs(id);
ALTER TABLE charging_sessions ADD COLUMN IF NOT EXISTS price_per_kwh_snapshot NUMERIC(8,2);
ALTER TABLE charging_sessions ADD COLUMN IF NOT EXISTS power_kw_snapshot NUMERIC(6,2);
ALTER TABLE charging_sessions ADD COLUMN IF NOT EXISTS tariff_id UUID REFERENCES tariffs(id);
ALTER TABLE charging_sessions ADD COLUMN IF NOT EXISTS stop_reason TEXT;
ALTER TABLE charging_sessions ADD COLUMN IF NOT EXISTS stopped_by UUID REFERENCES users(id);
ALTER TABLE charging_sessions ADD COLUMN IF NOT EXISTS unpaid_amount NUMERIC(10,2) NOT NULL DEFAULT 0;
CREATE INDEX IF NOT EXISTS idx_sessions_org ON charging_sessions(org_id, started_at);
CREATE INDEX IF NOT EXISTS idx_sessions_station ON charging_sessions(station_id, started_at);

-- Sessions already running keep the price they can see now.
UPDATE charging_sessions cs
   SET price_per_kwh_snapshot = c.price_per_kwh, power_kw_snapshot = c.power_kw
  FROM connectors c
 WHERE c.id = cs.connector_id AND cs.status = 'active' AND cs.price_per_kwh_snapshot IS NULL;

ALTER TABLE swap_transactions ADD COLUMN IF NOT EXISTS org_id UUID REFERENCES retailer_orgs(id);
ALTER TABLE swap_transactions ADD COLUMN IF NOT EXISTS price_snapshot NUMERIC(8,2);
ALTER TABLE swap_transactions ADD COLUMN IF NOT EXISTS pack_out_id UUID;
ALTER TABLE swap_transactions ADD COLUMN IF NOT EXISTS pack_in_id UUID;
CREATE INDEX IF NOT EXISTS idx_swap_transactions_point ON swap_transactions(swap_point_id, created_at);

-- hold_amount is NULL on bookings made before holds existed; they are left alone.
ALTER TABLE bookings ADD COLUMN IF NOT EXISTS hold_amount NUMERIC(10,2);
ALTER TABLE bookings ADD COLUMN IF NOT EXISTS checked_in_at TIMESTAMPTZ;
ALTER TABLE bookings ADD COLUMN IF NOT EXISTS price_per_kwh_snapshot NUMERIC(8,2);
ALTER TABLE bookings ADD COLUMN IF NOT EXISTS tariff_id UUID REFERENCES tariffs(id);
CREATE INDEX IF NOT EXISTS idx_bookings_station ON bookings(station_id, slot_start);
CREATE INDEX IF NOT EXISTS idx_bookings_held ON bookings(user_id) WHERE hold_amount > 0;
