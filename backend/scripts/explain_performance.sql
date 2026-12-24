\set ON_ERROR_STOP on
DO $$ BEGIN
 IF current_database() NOT LIKE 'wasteless_perf%' THEN
   RAISE EXCEPTION 'EXPLAIN drill requires a dedicated performance database';
 END IF;
END $$;
\echo DISCOVERY
EXPLAIN (ANALYZE, BUFFERS)
WITH nearby_locations AS MATERIALIZED (
 SELECT id,business_id,
 ST_Distance(location,ST_SetSRID(ST_MakePoint(26.1025,44.4268),4326)::geography) AS distance_m
 FROM business_locations
 WHERE ST_DWithin(location,ST_SetSRID(ST_MakePoint(26.1025,44.4268),4326)::geography,1000)
)
SELECT o.id, b.name, c.slug, l.distance_m
FROM offers o JOIN businesses b ON b.id=o.business_id
JOIN nearby_locations l ON l.id=o.location_id AND l.business_id=o.business_id
JOIN offer_categories c ON c.id=o.category_id
WHERE o.status='ACTIVE' AND o.deleted_at IS NULL AND o.quantity_available>0
  AND o.pickup_end_at>now() AND b.deleted_at IS NULL AND b.status='ACTIVE'
  AND c.is_active AND c.slug='bakery'
ORDER BY distance_m, o.id LIMIT 20;
\echo CUSTOMER_ORDERS
EXPLAIN (ANALYZE, BUFFERS)
SELECT * FROM orders WHERE customer_user_id=(SELECT id FROM users WHERE email='perf-1@example.invalid')
ORDER BY created_at DESC,id LIMIT 20;
\echo BUSINESS_ORDERS
EXPLAIN (ANALYZE, BUFFERS)
SELECT * FROM orders WHERE business_id=(SELECT id FROM businesses WHERE slug='fresh-bakery')
ORDER BY created_at DESC,id LIMIT 20;
\echo BUSINESS_DASHBOARD
EXPLAIN (ANALYZE, BUFFERS)
SELECT count(*) FILTER(WHERE status='ACTIVE'),
  coalesce(sum(total_price) FILTER(WHERE status='COMPLETED'),0)
FROM orders WHERE business_id=(SELECT id FROM businesses WHERE slug='fresh-bakery') AND currency='EUR';
