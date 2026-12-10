-- HabalGo : Sample Data (fictional people only, safe to re-run)
-- Run after 01_schema.sql:  psql -U postgres -d grp00_habalgodb -f database/02_seed.sql

SET search_path TO habalgo;

-- Drivers
INSERT INTO habalgo.driver (name, phone, license_no) VALUES
('Juan Bautista',      '09175550101', 'N01-23-000001'),
('Carlos Gomez',       '09175550102', 'N01-23-000002'),
('Miguel Santos',      '09175550103', 'N01-23-000003'),
('Antonio Reyes',      '09175550104', 'N01-23-000004'),
('Jose Rizal Aquino',  '09175550105', 'N01-23-000005'),
('Andres Bonifacio',   '09175550106', 'N01-23-000006'),
('Emilio Jacinto',     '09175550107', 'N01-23-000007'),
('Apolinario Mabini',  '09175550108', 'N01-23-000008'),
('Francisco Baltazar', '09175550109', 'N01-23-000009'),
('Melchora Aquino',    '09175550110', 'N01-23-000010')
ON CONFLICT (license_no) DO NOTHING;

-- Customers
INSERT INTO habalgo.customer (name, phone, email) VALUES
('Maria Santos',   '09181112233', 'maria@example.com'),
('Juan Dela Cruz', '09184445566', 'juan@example.com')
ON CONFLICT (email) DO NOTHING;
