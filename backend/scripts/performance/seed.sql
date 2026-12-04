\set ON_ERROR_STOP on
BEGIN;
CREATE TEMP TABLE load_users ON COMMIT DROP AS
SELECT i, gen_random_uuid() AS id FROM generate_series(1, 50000) i;
INSERT INTO users (id, email, password_hash)
SELECT id, 'load-fixture-' || i || '@example.test', '!fixture' FROM load_users;

CREATE TEMP TABLE load_catalog ON COMMIT DROP AS
SELECT b.id AS business_id, c.id AS category_id
FROM businesses b CROSS JOIN offer_categories c
WHERE b.slug = 'fresh-bakery' AND c.slug = 'bakery';

CREATE TEMP TABLE load_locations ON COMMIT DROP AS
SELECT i, gen_random_uuid() AS id FROM generate_series(1, 1000) i;
INSERT INTO business_locations
  (id, business_id, address_line1, city, country_code, latitude, longitude)
SELECT l.id, c.business_id, 'Fixture ' || l.i, 'Workload', 'RO',
       CASE WHEN l.i <= 15 THEN 44.4268 + l.i * 0.0007 ELSE 45 + l.i * 0.001 END,
       CASE WHEN l.i <= 15 THEN 26.1025 ELSE 22 + l.i * 0.006 END
FROM load_locations l CROSS JOIN load_catalog c;

CREATE TEMP TABLE load_offers ON COMMIT DROP AS
SELECT i, gen_random_uuid() AS id FROM generate_series(1, 10000) i;
INSERT INTO offers
  (id, business_id, location_id, category_id, title, original_price, price,
   quantity_total, quantity_available, pickup_start_at, pickup_end_at)
SELECT o.id, c.business_id, l.id, c.category_id, 'Performance fixture ' || o.i,
       12, 4, 20, 10, now() + interval '1 hour', now() + interval '3 hours'
FROM load_offers o JOIN load_locations l ON l.i = (o.i - 1) % 1000 + 1
CROSS JOIN load_catalog c;

INSERT INTO orders
  (reference, customer_user_id, business_id, business_location_id, offer_id, status,
   quantity, unit_price, original_unit_price, total_price, item_name, business_name,
   pickup_start_at, pickup_end_at, pickup_code, created_at, completed_at)
SELECT 'LOAD' || g, u.id, o.business_id, o.location_id, o.id, 'COMPLETED',
       1, 4, 12, 4, o.title, 'Fresh Bakery',
       now() - interval '1 day', now() - interval '22 hours', '1000',
       now() - interval '2 days', now() - interval '23 hours'
FROM generate_series(1, 100000) g
JOIN load_users u ON u.i = (g - 1) % 50000 + 1
JOIN load_offers f ON f.i = (g - 1) % 10000 + 1
JOIN offers o ON o.id = f.id;

DO $$
BEGIN
    IF (SELECT count(*) FROM orders WHERE reference LIKE 'LOAD%') <> 100000 THEN
        RAISE EXCEPTION 'Missing seeded business and bakery category or incomplete workload';
    END IF;
END;
$$;

COMMIT;
ANALYZE users;
ANALYZE offers;
ANALYZE business_locations;
ANALYZE orders;
