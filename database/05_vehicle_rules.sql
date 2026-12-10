-- HabalGo : Vehicle and driver rules for an EXISTING database
-- (New installs already get these from 01_schema.sql.)
-- Run as postgres, connected to grp00_habalgodb. Works in psql or pgAdmin.
-- Safe to run again, including if you ran an older version of this file.

-- Rules:
--   * Plate: exactly 3 capital letters and 3 digits, any order, no spaces (ABC123, 534SDS, A1B2C3).
--   * Vehicle type: Motorcycle, Tricycle, Car or Van.
--   * Driver's license: N01-23-000001.
--   * Every vehicle has a current driver; one driver per vehicle and one vehicle per driver.

-- Step 1. Find rows that break the rules. All queries should return 0 rows.

--   Plates that won't fit even after removing spaces and dashes:
SELECT vehicle_id, plate_no
FROM habalgo.vehicle
WHERE NOT (upper(regexp_replace(plate_no, '[^A-Za-z0-9]', '', 'g')) ~ '^[A-Z0-9]{6}$'
       AND length(regexp_replace(upper(plate_no), '[^A-Z]', '', 'g')) = 3);

--   Plates that would become duplicates after cleanup (e.g. '534 SDS' and '534SDS'):
SELECT upper(regexp_replace(plate_no, '[^A-Za-z0-9]', '', 'g')) AS plate, count(*)
FROM habalgo.vehicle GROUP BY 1 HAVING count(*) > 1;

--   Unknown vehicle types:
SELECT vehicle_id, vehicle_type FROM habalgo.vehicle
WHERE vehicle_type NOT IN ('Motorcycle', 'Tricycle', 'Car', 'Van');

--   Driver's license numbers that don't match N01-23-000001:
SELECT driver_id, name, license_no FROM habalgo.driver
WHERE license_no !~ '^[A-Z][0-9]{2}-[0-9]{2}-[0-9]{6}$';

--   Vehicles with no current driver:
SELECT v.vehicle_id, v.plate_no FROM habalgo.vehicle v
WHERE NOT EXISTS (SELECT 1 FROM habalgo.driver_vehicle dv
                  WHERE dv.vehicle_id = v.vehicle_id AND dv.assigned_to IS NULL);

--   Drivers with more than one current vehicle:
SELECT d.name, array_agg(v.plate_no) AS vehicles
FROM habalgo.driver_vehicle dv
JOIN habalgo.driver d  ON d.driver_id  = dv.driver_id
JOIN habalgo.vehicle v ON v.vehicle_id = dv.vehicle_id
WHERE dv.assigned_to IS NULL
GROUP BY d.name HAVING count(*) > 1;

-- Fix examples:
--   Fix a plate:            UPDATE habalgo.vehicle SET plate_no = 'ABC123' WHERE vehicle_id = 3;
--   Delete a test vehicle:  DELETE FROM habalgo.driver_vehicle WHERE vehicle_id = 3;
--                           DELETE FROM habalgo.vehicle WHERE vehicle_id = 3;
--   Give a vehicle a driver: INSERT INTO habalgo.driver_vehicle (driver_id, vehicle_id, assigned_from) VALUES (4, 3, now());

-- Step 2. Apply the rules (all or nothing).
BEGIN;

ALTER TABLE habalgo.vehicle DROP CONSTRAINT IF EXISTS ck_vehicle_plate_format;
ALTER TABLE habalgo.vehicle DROP CONSTRAINT IF EXISTS ck_vehicle_type;
ALTER TABLE habalgo.driver  DROP CONSTRAINT IF EXISTS ck_driver_license_format;

-- Store plates without spaces or dashes: '534 SDS' -> '534SDS'.
UPDATE habalgo.vehicle
SET plate_no = upper(regexp_replace(plate_no, '[^A-Za-z0-9]', '', 'g'))
WHERE plate_no <> upper(regexp_replace(plate_no, '[^A-Za-z0-9]', '', 'g'));

ALTER TABLE habalgo.vehicle
    ADD CONSTRAINT ck_vehicle_type CHECK (vehicle_type IN ('Motorcycle', 'Tricycle', 'Car', 'Van'));

ALTER TABLE habalgo.vehicle
    ADD CONSTRAINT ck_vehicle_plate_format CHECK (
        plate_no ~ '^[A-Z0-9]{6}$'
        AND length(regexp_replace(plate_no, '[^A-Z]', '', 'g')) = 3
    );

ALTER TABLE habalgo.driver
    ADD CONSTRAINT ck_driver_license_format CHECK (license_no ~ '^[A-Z][0-9]{2}-[0-9]{2}-[0-9]{6}$');

-- One driver per vehicle, and one vehicle per driver.
CREATE UNIQUE INDEX IF NOT EXISTS uq_vehicle_one_active_driver
    ON habalgo.driver_vehicle (vehicle_id) WHERE assigned_to IS NULL;
CREATE UNIQUE INDEX IF NOT EXISTS uq_driver_one_active_vehicle
    ON habalgo.driver_vehicle (driver_id) WHERE assigned_to IS NULL;

-- Every vehicle must have an assigned driver.
-- A constraint trigger that waits until COMMIT (DEFERRABLE INITIALLY DEFERRED), because the app
-- saves the vehicle first and its driver_vehicle row right after, in the same transaction.
CREATE OR REPLACE FUNCTION habalgo.fn_vehicle_requires_driver()
RETURNS trigger
LANGUAGE plpgsql
AS $$
DECLARE
    v_id    INT;
    v_plate VARCHAR(20);
BEGIN
    IF TG_TABLE_NAME = 'vehicle' THEN
        v_id := NEW.vehicle_id;
    ELSE
        v_id := OLD.vehicle_id;          -- driver_vehicle row was ended or deleted
    END IF;

    SELECT plate_no INTO v_plate FROM habalgo.vehicle WHERE vehicle_id = v_id;
    IF NOT FOUND THEN
        RETURN NULL;                     -- the vehicle itself was deleted: nothing to check
    END IF;

    IF NOT EXISTS (SELECT 1 FROM habalgo.driver_vehicle
                   WHERE vehicle_id = v_id AND assigned_to IS NULL) THEN
        RAISE EXCEPTION 'Vehicle % must have an assigned driver.', v_plate
            USING HINT = 'Assign a driver in the same transaction that saves the vehicle.';
    END IF;
    RETURN NULL;
END $$;

DROP TRIGGER IF EXISTS trg_vehicle_requires_driver ON habalgo.vehicle;
CREATE CONSTRAINT TRIGGER trg_vehicle_requires_driver
    AFTER INSERT OR UPDATE ON habalgo.vehicle
    DEFERRABLE INITIALLY DEFERRED
    FOR EACH ROW EXECUTE FUNCTION habalgo.fn_vehicle_requires_driver();

DROP TRIGGER IF EXISTS trg_assignment_keeps_driver ON habalgo.driver_vehicle;
CREATE CONSTRAINT TRIGGER trg_assignment_keeps_driver
    AFTER UPDATE OR DELETE ON habalgo.driver_vehicle
    DEFERRABLE INITIALLY DEFERRED
    FOR EACH ROW EXECUTE FUNCTION habalgo.fn_vehicle_requires_driver();

COMMIT;

-- Step 3. Test (each should fail):
--   INSERT INTO habalgo.vehicle (plate_no, vehicle_type, model) VALUES ('XYZ789', 'Car', 'Vios');
--     -> Vehicle XYZ789 must have an assigned driver.
--   INSERT INTO habalgo.vehicle (plate_no, vehicle_type, model) VALUES ('AB12345', 'Car', 'Vios');
--     -> violates check constraint "ck_vehicle_plate_format"
--   Give a driver who already has a vehicle a second one:
--   INSERT INTO habalgo.driver_vehicle (driver_id, vehicle_id, assigned_from)
--   SELECT dv.driver_id, v.vehicle_id, now()
--   FROM habalgo.driver_vehicle dv, habalgo.vehicle v
--   WHERE dv.assigned_to IS NULL AND v.vehicle_id <> dv.vehicle_id LIMIT 1;
--     -> duplicate key value violates unique constraint "uq_driver_one_active_vehicle"
