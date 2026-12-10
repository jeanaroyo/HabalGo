-- HabalGo : Database Structure
-- Run while connected to grp00_habalgodb:  psql -U postgres -d grp00_habalgodb -f database/01_schema.sql

CREATE SCHEMA IF NOT EXISTS habalgo;

CREATE TABLE IF NOT EXISTS habalgo.customer (
    customer_id SERIAL PRIMARY KEY,
    name VARCHAR(100) NOT NULL,
    phone VARCHAR(20) NOT NULL,
    email VARCHAR(254) NOT NULL UNIQUE,
    -- Philippine mobile number: 11 digits starting with 09
    CONSTRAINT ck_customer_phone_format CHECK (phone ~ '^09[0-9]{9}$')
);

CREATE TABLE IF NOT EXISTS habalgo.driver (
    driver_id SERIAL PRIMARY KEY,
    name VARCHAR(100) NOT NULL,
    phone VARCHAR(20) NOT NULL,
    CONSTRAINT ck_driver_phone_format CHECK (phone ~ '^09[0-9]{9}$'),
    license_no VARCHAR(50) NOT NULL UNIQUE,
    -- LTO driver's license number, e.g. N01-23-000001
    CONSTRAINT ck_driver_license_format CHECK (license_no ~ '^[A-Z][0-9]{2}-[0-9]{2}-[0-9]{6}$')
);

CREATE TABLE IF NOT EXISTS habalgo.vehicle (
    vehicle_id SERIAL PRIMARY KEY,
    plate_no VARCHAR(20) NOT NULL UNIQUE,
    vehicle_type VARCHAR(50) NOT NULL,
    model VARCHAR(50) NOT NULL,
    CONSTRAINT ck_vehicle_type CHECK (vehicle_type IN ('Motorcycle', 'Tricycle', 'Car', 'Van')),
    -- Plate: 6 characters, exactly 3 capital letters and 3 digits in any order (e.g. ABC123, 534SDS, A1B2C3).
    -- Stored without spaces so '534 SDS' and '534SDS' can't both exist.
    CONSTRAINT ck_vehicle_plate_format CHECK (
        plate_no ~ '^[A-Z0-9]{6}$'
        AND length(regexp_replace(plate_no, '[^A-Z]', '', 'g')) = 3
    )
);

CREATE TABLE IF NOT EXISTS habalgo.driver_vehicle (
    driver_id INT NOT NULL REFERENCES habalgo.driver(driver_id) ON UPDATE CASCADE ON DELETE RESTRICT,
    vehicle_id INT NOT NULL REFERENCES habalgo.vehicle(vehicle_id) ON UPDATE CASCADE ON DELETE RESTRICT,
    assigned_from TIMESTAMP NOT NULL,
    assigned_to TIMESTAMP NULL,
    PRIMARY KEY (driver_id, vehicle_id),
    CONSTRAINT ck_assignment_dates CHECK (assigned_to IS NULL OR assigned_to >= assigned_from)
);

CREATE TABLE IF NOT EXISTS habalgo.location (
    location_id SERIAL PRIMARY KEY,
    address VARCHAR(255) NOT NULL,
    city VARCHAR(100) NOT NULL
);

CREATE TABLE IF NOT EXISTS habalgo.booking (
    booking_id SERIAL PRIMARY KEY,
    customer_id INT NOT NULL REFERENCES habalgo.customer(customer_id) ON UPDATE CASCADE ON DELETE RESTRICT,
    driver_id INT NULL REFERENCES habalgo.driver(driver_id) ON UPDATE CASCADE ON DELETE SET NULL,
    pickup_location_id INT NOT NULL REFERENCES habalgo.location(location_id) ON UPDATE CASCADE ON DELETE RESTRICT,
    dropoff_location_id INT NOT NULL REFERENCES habalgo.location(location_id) ON UPDATE CASCADE ON DELETE RESTRICT,
    booking_date TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    booking_status VARCHAR(50) NOT NULL DEFAULT 'Pending',
    CONSTRAINT ck_booking_status CHECK (booking_status IN ('Pending', 'Confirmed', 'In Progress', 'Completed', 'Cancelled'))
);

CREATE TABLE IF NOT EXISTS habalgo.payment (
    payment_id SERIAL PRIMARY KEY,
    booking_id INT NOT NULL REFERENCES habalgo.booking(booking_id) ON UPDATE CASCADE ON DELETE RESTRICT,
    amount NUMERIC(10,2) NOT NULL CHECK (amount > 0),
    method VARCHAR(50) NOT NULL,
    status VARCHAR(50) NOT NULL DEFAULT 'Pending',
    CONSTRAINT ck_payment_method CHECK (method IN ('Cash', 'GCash', 'Maya', 'Card')),
    CONSTRAINT ck_payment_status CHECK (status IN ('Pending', 'Paid', 'Failed', 'Refunded'))
);

-- A booking can have only one active payment (Pending or Paid).
-- Failed and Refunded rows stay as history, so a booking can be retried or refunded and paid again.
CREATE UNIQUE INDEX IF NOT EXISTS uq_payment_one_active
    ON habalgo.payment (booking_id) WHERE status IN ('Pending', 'Paid');

CREATE TABLE IF NOT EXISTS habalgo.rating_feedback (
    rating_id SERIAL PRIMARY KEY,
    booking_id INT NOT NULL REFERENCES habalgo.booking(booking_id) ON UPDATE CASCADE ON DELETE RESTRICT,
    customer_id INT NOT NULL REFERENCES habalgo.customer(customer_id) ON UPDATE CASCADE ON DELETE RESTRICT,
    rating INT NOT NULL CHECK (rating BETWEEN 1 AND 5),
    feedback TEXT NULL,
    CONSTRAINT uq_rating_booking_customer UNIQUE (booking_id, customer_id)
);

CREATE INDEX IF NOT EXISTS idx_booking_customer ON habalgo.booking(customer_id);
CREATE INDEX IF NOT EXISTS idx_booking_driver ON habalgo.booking(driver_id);
CREATE INDEX IF NOT EXISTS idx_booking_date ON habalgo.booking(booking_date);
CREATE INDEX IF NOT EXISTS idx_payment_booking ON habalgo.payment(booking_id);
CREATE INDEX IF NOT EXISTS idx_rating_booking ON habalgo.rating_feedback(booking_id);

-- A driver can be on only one active ride at a time.
CREATE UNIQUE INDEX IF NOT EXISTS uq_booking_driver_active
    ON habalgo.booking (driver_id)
    WHERE booking_status IN ('Pending', 'Confirmed', 'In Progress') AND driver_id IS NOT NULL;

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

-- ---------- Vehicle rules ----------

-- One driver per vehicle at a time (only one open assignment).
CREATE UNIQUE INDEX IF NOT EXISTS uq_vehicle_one_active_driver
    ON habalgo.driver_vehicle (vehicle_id) WHERE assigned_to IS NULL;

-- One vehicle per driver at a time: a driver with a vehicle can't be assigned another.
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
