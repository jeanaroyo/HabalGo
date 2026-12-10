# Changelog

## Cleanup and fixes

### Organization
- One set of database scripts in `database/`, run in order 01 → 02 → 03.
- Removed the root `schema.sql` and `sample data.sql` (duplicates that disagreed with `database/`).
- Moved `ACT 3 Progress Documentation.pdf` into `docs/`.
- Removed the empty `Activity 3_Access Control/Group 2` placeholder file.
- Added `.gitignore` so `.env` is never committed.

### Database
- `01_schema.sql`: `customer.email` is now `VARCHAR(254)` (the maximum email length, and what `api.php` validates). The old root `schema.sql` used 254; `database/01_schema.sql` used 100. The leftover `ALTER TABLE ... TYPE VARCHAR(254)` is no longer needed.
- `02_seed.sql`: merged both seed files: 10 drivers and 2 customers, with `ON CONFLICT DO NOTHING` so it can be re-run.
- `03_roles_and_privileges.sql`:
  - Removed the two hardcoded passwords; they are now passed with `psql -v`.
  - Role creation is idempotent (`IF NOT EXISTS`), so the script can be re-run.
  - Stops with a clear message if a password variable is missing.

### App configuration
- `config.php` now actually reads `.env`. Before, PHP's `getenv()` never saw the `.env` file, so the app fell back to database `habalgo`, which does not exist.
- Default database name is now `grp00_habalgodb`.
- Variable name unified as `DB_PASS` (`.env.example` used `DB_PASSWORD`, `config.php` read `DB_PASS`).
- The app connects as `habalgo_app_user` (least privilege) instead of `postgres`.

### README
- Clone URL fixed (was broken Markdown), steps renumbered, and setup now runs the `database/` scripts including roles.

## Payment and review rules
- A booking can have only one active payment (Pending or Paid). Enforced in the database by the partial unique index `uq_payment_one_active`, and checked in `api.php` for a clear error message. Failed and Refunded payments are kept as history.
- Cancelled bookings cannot be paid.
- `payment.method` and `payment.status` now have CHECK constraints matching the values the app offers.
- `database/04_payment_rules.sql` adds these rules to an existing database (with checks for conflicting rows first).
- Add payment only lists bookings that can still be paid; Add review only lists completed bookings that have not been reviewed yet. When the list is empty, the form explains why instead of showing an empty dropdown.
- Unknown database errors now show their SQLSTATE code.
- The add/edit form now uses the app font (it was falling back to Times).

## Vehicle and driver rules
- Plate numbers have exactly 3 capital letters and 3 digits, in any order (ABC123, 534SDS, A1B2C3), checked by `ck_vehicle_plate_format`. Spaces and dashes are removed before saving, so `534 sds` becomes `534SDS` and duplicates can't hide behind a space.
- `vehicle_type` limited to Motorcycle, Tricycle, Car, Van (`ck_vehicle_type`).
- Driver's license numbers must look like `N01-23-000001` (`ck_driver_license_format`).
- Every vehicle must have an assigned driver: deferred constraint triggers `trg_vehicle_requires_driver` (on vehicle) and `trg_assignment_keeps_driver` (on driver_vehicle) check at COMMIT, so a vehicle can't be saved, or left, without a current driver.
- One driver per vehicle (`uq_vehicle_one_active_driver`) and one vehicle per driver (`uq_driver_one_active_vehicle`). A driver keeps editing their own vehicle but can't be given a second one; the vehicle form only lists drivers without a vehicle.
- The vehicle form now requires a driver; the API shows trigger messages as-is.
- `database/05_vehicle_rules.sql` adds these rules to an existing database.

## Bookings and totals
- New bookings always get a random available driver: one who currently has a vehicle and is not on another active (Pending, Confirmed, In Progress) ride. The driver field only appears when editing, where "Random driver" picks again.
- A driver can be on only one active ride at a time, enforced by the partial unique index `uq_booking_driver_active` (`database/06_booking_rules.sql` for existing databases).
- Fixed the Cancel button on bookings (it failed with "Customer name is required").
- Fixed totals that joined numbers as text (₱500 + ₱150 showed as ₱500,150): payment totals, average rating, and the dashboard status bars now add numbers.

## Payment lock
- Paid payments can't be edited or deleted; the only allowed change is Refund. Refunded payments are fully locked. Enforced by the BEFORE UPDATE OR DELETE trigger `trg_payment_lock` (`database/07_payment_lock.sql` for existing databases) and checked in `api.php`.
- Payments page shows a Refund button for Paid rows and "Locked" for Refunded rows instead of Edit/Delete.

## Completed bookings and star display
- Completed bookings are locked: no edit or delete. Enforced by the BEFORE UPDATE OR DELETE trigger `trg_booking_lock` (`database/08_booking_lock.sql` for existing databases) and checked in `api.php`; the Bookings page shows "Locked" instead of Edit/Delete.
- Average rating (Ratings page and Dashboard) now shows five stars filled to match the value (3.0 = three of five), instead of a single star.

## Phone numbers
- Customer and driver phone numbers must be 11 digits starting with 09 (e.g. 09171234567), enforced by `ck_customer_phone_format` and `ck_driver_phone_format` (`database/09_phone_rules.sql` for existing databases). The app turns `+63 917 123 4567` or `9171234567` into `09171234567` before saving.

## Customers page
- Replaced "+ Add customer" with "+ New booking". A customer added on their own never showed up, because the list only shows customers who have bookings; customers are now created through a booking (existing name = same customer). The API also refuses a direct customer POST. Edit and Delete stay for fixing a customer's details.

## Known open issue
- The Activity 3 documentation plans four roles (`app_admin_grp`, `app_operations_grp`, `app_customer_grp`, `app_driver_grp`), but the roles script creates two (`app_runtime_grp`, `app_readonly_grp`). Not changed here; the group needs to decide which design is final.
