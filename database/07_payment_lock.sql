-- HabalGo : Lock Paid and Refunded payments, for an EXISTING database
-- (New installs already get this from 01_schema.sql.)
-- Run as postgres, connected to grp00_habalgodb. Works in psql or pgAdmin.
-- Clean up test payments BEFORE running this: afterwards Paid rows can only be refunded.

-- Paid and Refunded payments are locked: Paid can only change its status to Refunded,
-- Refunded can't change, and neither can be deleted.
CREATE OR REPLACE FUNCTION habalgo.fn_payment_lock()
RETURNS trigger
LANGUAGE plpgsql
AS $$
BEGIN
    IF OLD.status = 'Refunded' THEN
        RAISE EXCEPTION 'Payment % was refunded and is locked.', OLD.payment_id;
    END IF;

    IF OLD.status = 'Paid' THEN
        IF TG_OP = 'DELETE' THEN
            RAISE EXCEPTION 'Payment % is Paid and cannot be deleted. Refund it instead.', OLD.payment_id;
        END IF;
        IF NEW.status <> 'Refunded'
           OR NEW.booking_id IS DISTINCT FROM OLD.booking_id
           OR NEW.amount     IS DISTINCT FROM OLD.amount
           OR NEW.method     IS DISTINCT FROM OLD.method THEN
            RAISE EXCEPTION 'Payment % is Paid. The only allowed change is a refund.', OLD.payment_id;
        END IF;
    END IF;

    IF TG_OP = 'DELETE' THEN
        RETURN OLD;
    END IF;
    RETURN NEW;
END $$;

DROP TRIGGER IF EXISTS trg_payment_lock ON habalgo.payment;
CREATE TRIGGER trg_payment_lock
    BEFORE UPDATE OR DELETE ON habalgo.payment
    FOR EACH ROW EXECUTE FUNCTION habalgo.fn_payment_lock();

-- Test (each should fail with the trigger's message):
--   UPDATE habalgo.payment SET amount = 1 WHERE status = 'Paid';
--   DELETE FROM habalgo.payment WHERE status = 'Paid';
