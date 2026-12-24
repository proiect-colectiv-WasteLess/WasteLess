\set ON_ERROR_STOP on
BEGIN;
DO $$
BEGIN
 IF current_database() NOT LIKE 'wasteless_perf%' THEN
   RAISE EXCEPTION 'Performance seeds require a dedicated wasteless_perf database';
 END IF;
END $$;
CREATE TEMP TABLE perf_business AS
SELECT b.id AS business_id, l.id AS location_id, c.id AS category_id
FROM businesses b JOIN business_locations l ON l.business_id=b.id
CROSS JOIN offer_categories c
WHERE b.slug='fresh-bakery' AND c.slug='bakery' AND l.is_primary;
DO $$ BEGIN
 IF (SELECT count(*) FROM perf_business) <> 1 THEN
   RAISE EXCEPTION 'Start the dev backend with the demo seeds before loading performance data';
 END IF;
END $$;
INSERT INTO users(email,password_hash,first_name,last_name)
SELECT 'perf-'||g||'@example.invalid','test-only','Synthetic','Load'
FROM generate_series(1,50000) g;
INSERT INTO offers(business_id,location_id,category_id,title,original_price,price,
                  quantity_total,quantity_available,pickup_start_at,pickup_end_at)
SELECT business_id,location_id,category_id,'Perf bag '||g,12,4,1000,990,
       now()+interval '2 hours',now()+interval '5 hours'
FROM perf_business CROSS JOIN generate_series(1,10000) g;
CREATE TEMP TABLE perf_users AS SELECT array_agg(id ORDER BY email) AS ids
 FROM users WHERE email::text LIKE 'perf-%@example.invalid';
CREATE TEMP TABLE perf_offers AS SELECT array_agg(id ORDER BY title) AS ids
 FROM offers WHERE title LIKE 'Perf bag %';
INSERT INTO orders(reference,customer_user_id,business_id,business_location_id,offer_id,status,
 currency,quantity,unit_price,original_unit_price,total_price,item_name,business_name,
 pickup_start_at,pickup_end_at,pickup_code,created_at,updated_at,completed_at,canceled_at)
SELECT 'PERF-'||lpad(g::text,10,'0'),u.ids[1+(g%50000)],b.business_id,b.location_id,
 o.ids[1+(g%10000)],CASE WHEN g<=1000 THEN 'ACTIVE' WHEN g%4=0 THEN 'CANCELED' ELSE 'COMPLETED' END,
 'EUR',1,4,12,4,'Synthetic bag','Fresh Bakery',
 now()-interval '2 days',now()-interval '1 day',lpad((g%10000)::text,4,'0'),
 now()-make_interval(mins=>g%86400),now(),
 CASE WHEN g>1000 AND g%4<>0 THEN now()-interval '1 day' END,
 CASE WHEN g>1000 AND g%4=0 THEN now()-interval '2 days' END
FROM generate_series(1,100000) g CROSS JOIN perf_business b
CROSS JOIN perf_users u CROSS JOIN perf_offers o;
COMMIT;
ANALYZE users;
ANALYZE offers;
ANALYZE orders;
