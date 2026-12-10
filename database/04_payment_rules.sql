-- HabalGo : Payment rules for an EXISTING database
-- (New installs already get these from 01_schema.sql.)
-- Run as postgres, connected to grp00_habalgodb. Works in psql or pgAdmin.

-- Step 1. Look for data that breaks the new rules. Both queries should return 0 rows.
--   Bookings with more than one Pending/Paid payment:
SELECT booking_id, count(*) AS active_payments
FROM habalgo.payment
WHERE status IN ('Pending', 'Paid')
GROUP BY booking_id
HAVING count(*) > 1;

--   Payments with an unknown method or status:
SELECT payment_id, method, status
FROM habalgo.payment
WHERE method NOT IN ('Cash', 'GCash', 'Maya', 'Card')
   OR status NOT IN ('Pending', 'Paid', 'Failed', 'Refunded');

-- If rows appear, fix them first (for example, mark the extra payment 'Refunded' or 'Failed'),
-- otherwise Step 2 will stop with an error and change nothing.

-- Step 2. Add the rules.
BEGIN;

ALTER TABLE habalgo.payment
    ADD CONSTRAINT ck_payment_method CHECK (method IN ('Cash', 'GCash', 'Maya', 'Card'));

ALTER TABLE habalgo.payment
    ADD CONSTRAINT ck_payment_status CHECK (status IN ('Pending', 'Paid', 'Failed', 'Refunded'));

-- Only one active (Pending or Paid) payment per booking.
CREATE UNIQUE INDEX uq_payment_one_active
    ON habalgo.payment (booking_id) WHERE status IN ('Pending', 'Paid');

COMMIT;

-- Step 3. Check:  \d habalgo.payment   (the two CHECKs and the unique index are listed)
