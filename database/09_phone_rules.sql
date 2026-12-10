-- HabalGo : Phone numbers must be 11 digits (09XXXXXXXXX), for an EXISTING database
-- (New installs already get this from 01_schema.sql.)
-- Run as postgres, connected to grp00_habalgodb. Works in psql or pgAdmin. Safe to run again.

-- Step 1. Phone numbers that break the rule. Both queries should return 0 rows.
SELECT customer_id, name, phone FROM habalgo.customer WHERE phone !~ '^09[0-9]{9}$';
SELECT driver_id,   name, phone FROM habalgo.driver   WHERE phone !~ '^09[0-9]{9}$';

-- Fix them first, for example:
--   UPDATE habalgo.customer SET phone = '09123423534' WHERE customer_id = 2;

-- Step 2. Add the rule.
BEGIN;
ALTER TABLE habalgo.customer DROP CONSTRAINT IF EXISTS ck_customer_phone_format;
ALTER TABLE habalgo.customer ADD CONSTRAINT ck_customer_phone_format CHECK (phone ~ '^09[0-9]{9}$');
ALTER TABLE habalgo.driver   DROP CONSTRAINT IF EXISTS ck_driver_phone_format;
ALTER TABLE habalgo.driver   ADD CONSTRAINT ck_driver_phone_format CHECK (phone ~ '^09[0-9]{9}$');
COMMIT;

-- Step 3. Test (should fail with ck_customer_phone_format):
--   INSERT INTO habalgo.customer (name, phone, email) VALUES ('Test', '091234235346', 'test@example.com');
