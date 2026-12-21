-- Incidents, reviews, server-side Care tickets and the reliability score.

CREATE TABLE IF NOT EXISTS incidents (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    org_id UUID REFERENCES retailer_orgs(id),
    station_id UUID REFERENCES stations(id) ON DELETE CASCADE,
    swap_point_id UUID REFERENCES swap_points(id) ON DELETE CASCADE,
    session_id UUID REFERENCES charging_sessions(id) ON DELETE SET NULL,
    reported_by UUID REFERENCES users(id) ON DELETE SET NULL,
    kind VARCHAR(30) NOT NULL,
    status VARCHAR(20) NOT NULL DEFAULT 'open',
    notes TEXT NOT NULL,
    resolution TEXT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
DO $$ BEGIN
  ALTER TABLE incidents ADD CONSTRAINT incidents_valid CHECK (
    num_nonnulls(station_id, swap_point_id) = 1
    AND kind IN ('charger_fault', 'payment', 'safety', 'blocked', 'other')
    AND status IN ('open', 'investigating', 'resolved'));
EXCEPTION WHEN duplicate_object THEN NULL; END $$;
CREATE INDEX IF NOT EXISTS idx_incidents_org ON incidents(org_id, created_at);

CREATE TABLE IF NOT EXISTS reviews (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    user_id UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    station_id UUID REFERENCES stations(id) ON DELETE CASCADE,
    swap_point_id UUID REFERENCES swap_points(id) ON DELETE CASCADE,
    stars SMALLINT NOT NULL,
    body TEXT,
    retailer_reply TEXT,
    replied_at TIMESTAMPTZ,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
DO $$ BEGIN
  ALTER TABLE reviews ADD CONSTRAINT reviews_valid
    CHECK (num_nonnulls(station_id, swap_point_id) = 1 AND stars BETWEEN 1 AND 5);
EXCEPTION WHEN duplicate_object THEN NULL; END $$;
CREATE UNIQUE INDEX IF NOT EXISTS idx_reviews_station ON reviews(user_id, station_id) WHERE station_id IS NOT NULL;
CREATE UNIQUE INDEX IF NOT EXISTS idx_reviews_swap ON reviews(user_id, swap_point_id) WHERE swap_point_id IS NOT NULL;

-- client_id is the id the phone gave the ticket, so resending adds nothing.
-- org_id is the service desk it was sent to; NULL stays private to the rider.
CREATE TABLE IF NOT EXISTS care_tickets (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    client_id VARCHAR(64) NOT NULL,
    user_id UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    vehicle_id UUID NOT NULL REFERENCES vehicles(id) ON DELETE CASCADE,
    org_id UUID REFERENCES retailer_orgs(id),
    description TEXT NOT NULL,
    alert_grade VARCHAR(20),
    status VARCHAR(20) NOT NULL DEFAULT 'open',
    desk_note TEXT,
    opened_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    closed_at TIMESTAMPTZ,
    UNIQUE (user_id, client_id)
);
DO $$ BEGIN
  ALTER TABLE care_tickets ADD CONSTRAINT care_tickets_status_valid CHECK (status IN ('open', 'in_progress', 'closed'));
EXCEPTION WHEN duplicate_object THEN NULL; END $$;
CREATE INDEX IF NOT EXISTS idx_care_tickets_org ON care_tickets(org_id, status);

-- The vehicle owner's permission for one desk to see one vehicle's health.
CREATE TABLE IF NOT EXISTS care_consents (
    vehicle_id UUID NOT NULL REFERENCES vehicles(id) ON DELETE CASCADE,
    org_id UUID NOT NULL REFERENCES retailer_orgs(id) ON DELETE CASCADE,
    granted_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    revoked_at TIMESTAMPTZ,
    PRIMARY KEY (vehicle_id, org_id)
);

-- 0 to 100, recalculated nightly; NULL until there is something to judge.
ALTER TABLE stations ADD COLUMN IF NOT EXISTS reliability_score SMALLINT;
ALTER TABLE swap_points ADD COLUMN IF NOT EXISTS reliability_score SMALLINT;
