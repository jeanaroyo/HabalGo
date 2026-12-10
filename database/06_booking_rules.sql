-- HabalGo : Booking rule for an EXISTING database
-- (New installs already get this from 01_schema.sql.)
-- Run as postgres, connected to grp00_habalgodb. Works in psql or pgAdmin.

-- Step 1. Drivers on more than one active ride. Should return 0 rows.
SELECT b.driver_id, d.name, array_agg(b.booking_id ORDER BY b.booking_id) AS active_bookings
FROM habalgo.booking b
JOIN habalgo.driver d ON d.driver_id = b.driver_id
WHERE b.booking_status IN ('Pending', 'Confirmed', 'In Progress')
GROUP BY b.driver_id, d.name
HAVING count(*) > 1;

-- Fix by moving the extra booking to another free driver (or marking it Completed/Cancelled), e.g.:
--   UPDATE habalgo.booking SET driver_id = 3 WHERE booking_id = 2;

-- Step 2. Add the rule.
CREATE UNIQUE INDEX uq_booking_driver_active
    ON habalgo.booking (driver_id)
    WHERE booking_status IN ('Pending', 'Confirmed', 'In Progress') AND driver_id IS NOT NULL;

-- Step 3. Test (should fail with a duplicate key error on uq_booking_driver_active):
--   UPDATE habalgo.booking SET driver_id = (SELECT driver_id FROM habalgo.booking WHERE booking_id = 1)
--   WHERE booking_id = 2;
