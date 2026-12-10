-- HabalGo : Database Roles and Access Control (Least Privilege)
-- Run as postgres, connected to grp00_habalgodb, AFTER 01_schema.sql.
-- Passwords are passed on the command line, never stored in this file:
--
--   psql -U postgres -d grp00_habalgodb -v app_password=YOUR_APP_PASSWORD -v readonly_password=YOUR_READONLY_PASSWORD -f database/03_roles_and_privileges.sql

\set ON_ERROR_STOP on
\if :{?app_password}
\else
  \echo 'Missing -v app_password=...  (see the header of this file)'
  \quit
\endif
\if :{?readonly_password}
\else
  \echo 'Missing -v readonly_password=...  (see the header of this file)'
  \quit
\endif

-- 1. Group roles (NOLOGIN) that bundle permissions. Safe to re-run.
DO $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'app_runtime_grp') THEN
        CREATE ROLE app_runtime_grp NOLOGIN;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'app_readonly_grp') THEN
        CREATE ROLE app_readonly_grp NOLOGIN;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'habalgo_app_user') THEN
        CREATE ROLE habalgo_app_user LOGIN;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'habalgo_readonly_user') THEN
        CREATE ROLE habalgo_readonly_user LOGIN;
    END IF;
END $$;

-- 2. Login passwords, taken from the psql variables above.
ALTER ROLE habalgo_app_user      PASSWORD :'app_password';
ALTER ROLE habalgo_readonly_user PASSWORD :'readonly_password';

-- 3. Login accounts inherit their group's permissions.
GRANT app_runtime_grp  TO habalgo_app_user;
GRANT app_readonly_grp TO habalgo_readonly_user;

-- 4. Connect to the database and use the schema.
GRANT CONNECT ON DATABASE grp00_habalgodb TO app_runtime_grp, app_readonly_grp;
GRANT USAGE ON SCHEMA habalgo TO app_runtime_grp, app_readonly_grp;

-- 5. Runtime app: full CRUD on tables, plus sequences so SERIAL inserts work.
GRANT SELECT, INSERT, UPDATE, DELETE ON ALL TABLES IN SCHEMA habalgo TO app_runtime_grp;
GRANT USAGE, SELECT ON ALL SEQUENCES IN SCHEMA habalgo TO app_runtime_grp;

-- 6. Read-only / auditor accounts: SELECT only.
GRANT SELECT ON ALL TABLES IN SCHEMA habalgo TO app_readonly_grp;

-- 7. Tables and sequences created later by postgres get the same permissions.
ALTER DEFAULT PRIVILEGES IN SCHEMA habalgo
    GRANT SELECT, INSERT, UPDATE, DELETE ON TABLES TO app_runtime_grp;
ALTER DEFAULT PRIVILEGES IN SCHEMA habalgo
    GRANT USAGE, SELECT ON SEQUENCES TO app_runtime_grp;
ALTER DEFAULT PRIVILEGES IN SCHEMA habalgo
    GRANT SELECT ON TABLES TO app_readonly_grp;

-- 8. Check:  \du habalgo*   and   \dp habalgo.*
