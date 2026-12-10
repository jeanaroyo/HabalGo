# HabalGo - Ride and Booking Management System

![PostgreSQL](https://img.shields.io/badge/PostgreSQL-15%2B-blue.svg)
![PHP](https://img.shields.io/badge/PHP-8.x-777BB4.svg)
![License](https://img.shields.io/badge/License-MIT-green.svg)

## Project Overview

**HabalGo** is a centralized relational database-driven ride-hailing and delivery management system designed to streamline customer bookings, driver assignments, vehicle operations, locations, payments, and customer feedback. Inspired by popular local ride-booking applications in the Philippines (such as Joyride, Angkas, and Move It), HabalGo enforces strong relational data integrity and real-world business rules using PostgreSQL.

- Eliminate record duplication and booking assignment conflicts.
- Centralize transactional data across customers, drivers, vehicles, locations, and payments.
- Enforce strict relational constraints and database-level validation using PostgreSQL.
- Provide an interactive 3-tier architecture with CRUD capabilities.

## Project Structure

```
HabalGo/
├── database/
│   ├── 01_schema.sql                 # schema habalgo, 8 tables, constraints, indexes
│   ├── 02_seed.sql                   # fictional sample data (safe to re-run)
│   ├── 03_roles_and_privileges.sql   # least-privilege roles and login accounts
│   ├── 04_payment_rules.sql          # adds payment rules to an existing database
│   ├── 05_vehicle_rules.sql          # adds plate/driver rules to an existing database
│   ├── 06_booking_rules.sql          # one active ride per driver, for an existing database
│   ├── 07_payment_lock.sql           # locks Paid/Refunded payments, for an existing database
│   ├── 08_booking_lock.sql           # locks Completed bookings, for an existing database
│   └── 09_phone_rules.sql            # 11-digit phone numbers, for an existing database
├── docs/
│   └── ACT 3 Progress Documentation.pdf
├── css/  js/  index.html             # frontend
├── api.php                           # JSON CRUD API (prepared statements)
├── randomize_drivers.php             # generates fictional drivers for testing
├── config.php                        # reads .env
└── .env.example
```

## Prerequisites
1. **PostgreSQL 15 or higher**, running locally on port 5432 (psql 10+ is needed for the roles script).
2. **PHP 8.0 or higher** with the `pdo_pgsql` extension enabled.
3. **Web server:** Apache (XAMPP/WAMP) or the PHP built-in server.
4. **Git**.

## Installation Guide

### Step 1: Clone the Repository
```bash
git clone https://github.com/jeanaroyo/HabalGo.git
cd HabalGo
```

### Step 2: Create the Database
As the `postgres` superuser:
```sql
CREATE DATABASE grp00_habalgodb;
```

### Step 3: Build the Schema, Sample Data, and Roles
Run the three scripts in order (choose your own passwords in the last command):
```bash
psql -U postgres -d grp00_habalgodb -f database/01_schema.sql
psql -U postgres -d grp00_habalgodb -f database/02_seed.sql
psql -U postgres -d grp00_habalgodb -v app_password=YOUR_APP_PASSWORD -v readonly_password=YOUR_READONLY_PASSWORD -f database/03_roles_and_privileges.sql
```

Check the result:
```sql
\dt habalgo.*
\du habalgo*
SELECT count(*) FROM habalgo.driver;   -- 10
SELECT count(*) FROM habalgo.customer; -- 2
```

### Step 4: Configure the App Connection
```bash
cp .env.example .env
```
Edit `.env` and set `DB_PASS` to the `app_password` you chose in Step 3. The app connects as `habalgo_app_user`, not `postgres`.

```
DB_HOST=localhost
DB_PORT=5432
DB_NAME=grp00_habalgodb
DB_USER=habalgo_app_user
DB_PASS=your_app_password
```

Enable `pdo_pgsql` if needed (XAMPP): Apache Config → PHP (php.ini) → remove the `;` before `extension=pdo_pgsql` and `extension=pgsql` → save and restart Apache.

### Step 5: Run the Application

**Option A: PHP built-in server (easiest)**
```bash
php -S localhost:8000
```
Open `http://localhost:8000`.

**Option B: XAMPP / htdocs**
1. Move the HabalGo folder into `xampp/htdocs/`.
2. Start Apache in the XAMPP Control Panel.
3. Open `http://localhost/HabalGo`.
