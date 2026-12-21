-- Swap stock pack by pack. swap_packs.available_count and total_count are now
-- derived from these rows, kept in step by trigger, so the rider app still reads
-- the same columns.

CREATE TABLE IF NOT EXISTS packs (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    serial VARCHAR(64) NOT NULL UNIQUE,
    swap_point_id UUID NOT NULL REFERENCES swap_points(id) ON DELETE CASCADE,
    swap_pack_id UUID NOT NULL REFERENCES swap_packs(id) ON DELETE CASCADE,
    state VARCHAR(20) NOT NULL DEFAULT 'charging',
    state_of_health_pct SMALLINT NOT NULL DEFAULT 100,
    flagged_stolen BOOLEAN NOT NULL DEFAULT FALSE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
DO $$ BEGIN
  ALTER TABLE packs ADD CONSTRAINT packs_valid CHECK (
    state IN ('charged', 'charging', 'quarantined', 'in_vehicle', 'retired')
    AND state_of_health_pct BETWEEN 0 AND 100);
EXCEPTION WHEN duplicate_object THEN NULL; END $$;
CREATE INDEX IF NOT EXISTS idx_packs_type_state ON packs(swap_pack_id, state);
CREATE INDEX IF NOT EXISTS idx_packs_point ON packs(swap_point_id);

CREATE TABLE IF NOT EXISTS pack_movements (
    id BIGSERIAL PRIMARY KEY,
    pack_id UUID NOT NULL REFERENCES packs(id) ON DELETE CASCADE,
    from_state VARCHAR(20),
    to_state VARCHAR(20) NOT NULL,
    actor_user_id UUID,
    at TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS idx_pack_movements_pack ON pack_movements(pack_id, at);

-- Every change of available stock, for stock-out time.
CREATE TABLE IF NOT EXISTS swap_stock_events (
    id BIGSERIAL PRIMARY KEY,
    swap_pack_id UUID NOT NULL REFERENCES swap_packs(id) ON DELETE CASCADE,
    available_count SMALLINT NOT NULL,
    at TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS idx_stock_events ON swap_stock_events(swap_pack_id, at);

-- A pack flagged stolen can never be handed out, and the flag can't be lifted.
CREATE OR REPLACE FUNCTION guard_stolen_pack() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  IF TG_OP = 'UPDATE' AND OLD.flagged_stolen AND NOT NEW.flagged_stolen THEN
    RAISE EXCEPTION 'a stolen flag cannot be removed' USING ERRCODE = 'check_violation';
  END IF;
  IF NEW.flagged_stolen AND (
       NEW.state = 'charged'
       OR (NEW.state = 'in_vehicle' AND (TG_OP = 'INSERT' OR OLD.state <> 'in_vehicle'))) THEN
    RAISE EXCEPTION 'pack % is flagged stolen', NEW.serial USING ERRCODE = 'check_violation';
  END IF;
  RETURN NEW;
END $$;
DROP TRIGGER IF EXISTS packs_guard_stolen ON packs;
CREATE TRIGGER packs_guard_stolen BEFORE INSERT OR UPDATE ON packs
  FOR EACH ROW EXECUTE FUNCTION guard_stolen_pack();

CREATE OR REPLACE FUNCTION sync_swap_pack(target UUID) RETURNS void LANGUAGE plpgsql AS $$
DECLARE available INT; here INT;
BEGIN
  -- Lock first: the count below must see what other transactions committed.
  PERFORM 1 FROM swap_packs WHERE id = target FOR UPDATE;
  SELECT count(*) FILTER (WHERE state = 'charged' AND NOT flagged_stolen),
         count(*) FILTER (WHERE state NOT IN ('retired', 'in_vehicle'))
    INTO available, here FROM packs WHERE swap_pack_id = target;
  UPDATE swap_packs SET available_count = available, total_count = here
   WHERE id = target AND (available_count, total_count) IS DISTINCT FROM (available, here);
  IF FOUND THEN
    INSERT INTO swap_stock_events (swap_pack_id, available_count) VALUES (target, available);
  END IF;
END $$;

CREATE OR REPLACE FUNCTION packs_changed() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  IF TG_OP <> 'INSERT' THEN PERFORM sync_swap_pack(OLD.swap_pack_id); END IF;
  IF TG_OP <> 'DELETE' THEN
    IF TG_OP = 'INSERT' OR NEW.swap_pack_id <> OLD.swap_pack_id THEN
      PERFORM sync_swap_pack(NEW.swap_pack_id);
    END IF;
  END IF;
  RETURN NULL;
END $$;

-- Turns the old bare counts into pack rows with placeholder serials.
CREATE OR REPLACE FUNCTION materialize_packs(target UUID) RETURNS void LANGUAGE plpgsql AS $$
DECLARE kind swap_packs%ROWTYPE;
BEGIN
  SELECT * INTO kind FROM swap_packs WHERE id = target;
  INSERT INTO packs (serial, swap_point_id, swap_pack_id, state)
  SELECT 'LEGACY-' || upper(substr(replace(kind.id::text, '-', ''), 1, 8)) || '-' || n,
         kind.swap_point_id, kind.id,
         CASE WHEN n <= kind.available_count THEN 'charged' ELSE 'charging' END
    FROM generate_series(1, kind.total_count) AS n
  ON CONFLICT (serial) DO NOTHING;
END $$;

SELECT materialize_packs(sp.id) FROM swap_packs sp
 WHERE sp.total_count > 0 AND NOT EXISTS (SELECT 1 FROM packs p WHERE p.swap_pack_id = sp.id);

DROP TRIGGER IF EXISTS packs_sync_counts ON packs;
CREATE TRIGGER packs_sync_counts AFTER INSERT OR UPDATE OR DELETE ON packs
  FOR EACH ROW EXECUTE FUNCTION packs_changed();
SELECT sync_swap_pack(id) FROM swap_packs sp WHERE EXISTS (SELECT 1 FROM packs p WHERE p.swap_pack_id = sp.id);

CREATE OR REPLACE FUNCTION swap_pack_created() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  PERFORM materialize_packs(NEW.id);
  RETURN NULL;
END $$;
DROP TRIGGER IF EXISTS swap_packs_materialize ON swap_packs;
CREATE TRIGGER swap_packs_materialize AFTER INSERT ON swap_packs
  FOR EACH ROW WHEN (NEW.total_count > 0) EXECUTE FUNCTION swap_pack_created();

DO $$ BEGIN
  ALTER TABLE swap_transactions ADD CONSTRAINT swap_transactions_pack_out FOREIGN KEY (pack_out_id) REFERENCES packs(id);
EXCEPTION WHEN duplicate_object THEN NULL; END $$;
DO $$ BEGIN
  ALTER TABLE swap_transactions ADD CONSTRAINT swap_transactions_pack_in FOREIGN KEY (pack_in_id) REFERENCES packs(id);
EXCEPTION WHEN duplicate_object THEN NULL; END $$;
