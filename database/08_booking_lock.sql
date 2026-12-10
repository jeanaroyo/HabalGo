-- HabalGo : Lock Completed bookings, for an EXISTING database
-- (New installs already get this from 01_schema.sql.)
-- Run as postgres, connected to grp00_habalgodb. Works in psql or pgAdmin. Safe to run again.

-- Completed bookings are locked: no edits and no deletes.
CREATE OR REPLACE FUNCTION habalgo.fn_booking_lock()
RETURNS trigger
LANGUAGE plpgsql
AS $$
BEGIN
    IF OLD.booking_status = 'Completed' THEN
        RAISE EXCEPTION 'Booking % is Completed and locked.', OLD.booking_id;
    END IF;
    IF TG_OP = 'DELETE' THEN
        RETURN OLD;
    END IF;
    RETURN NEW;
END $$;

DROP TRIGGER IF EXISTS trg_booking_lock ON habalgo.booking;
CREATE TRIGGER trg_booking_lock
    BEFORE UPDATE OR DELETE ON habalgo.booking
    FOR EACH ROW EXECUTE FUNCTION habalgo.fn_booking_lock();

-- Test (each should fail with "Booking 1 is Completed and locked."):
--   UPDATE habalgo.booking SET booking_status = 'Pending' WHERE booking_id = 1;
--   DELETE FROM habalgo.booking WHERE booking_id = 1;
