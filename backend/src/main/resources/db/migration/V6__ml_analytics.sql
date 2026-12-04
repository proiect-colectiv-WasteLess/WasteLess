DO $migration$
BEGIN
    IF NOT EXISTS (SELECT FROM pg_roles WHERE rolname = 'ml_reader') THEN
        CREATE ROLE ml_reader NOLOGIN;
    END IF;
EXCEPTION WHEN duplicate_object THEN
    NULL; -- Concurrent migrations in different databases can create the group.
END
$migration$;

CREATE SCHEMA ${mlSchema};
REVOKE ALL ON SCHEMA ${mlSchema} FROM PUBLIC;
GRANT USAGE ON SCHEMA ${mlSchema} TO ml_reader;

CREATE VIEW ${mlSchema}.v_offer_outcomes AS
SELECT o.id AS offer_id, o.business_id, c.slug AS category,
       o.price, o.original_price, o.quantity_total, o.quantity_available,
       o.created_at, o.pickup_start_at AS pickup_start, o.pickup_end_at AS pickup_end,
       o.quantity_available AS leftover_units,
       o.quantity_available = 0 AS sold_out, o.quantity_available > 0 AS unsold
FROM offers o
JOIN offer_categories c ON c.id = o.category_id
WHERE o.pickup_end_at <= CURRENT_TIMESTAMP
  AND o.status IN ('EXPIRED', 'SOLD_OUT')
  AND o.deleted_at IS NULL;

CREATE VIEW ${mlSchema}.v_order_velocity AS
SELECT offer_id, date_trunc('hour', created_at, 'UTC') AS order_hour,
       count(*) AS order_count, sum(quantity) AS units_ordered
FROM orders
WHERE offer_id IS NOT NULL AND status IN ('ACTIVE', 'COMPLETED')
GROUP BY offer_id, date_trunc('hour', created_at, 'UTC');

CREATE VIEW ${mlSchema}.v_business_sell_through AS
SELECT business_id, category, extract(hour FROM pickup_start AT TIME ZONE 'UTC')::int AS pickup_hour,
       count(*) AS offer_count,
       1 - sum(leftover_units)::numeric / NULLIF(sum(quantity_total), 0) AS sell_through
FROM ${mlSchema}.v_offer_outcomes
WHERE pickup_end >= CURRENT_TIMESTAMP - interval '90 days'
GROUP BY business_id, category, extract(hour FROM pickup_start AT TIME ZONE 'UTC');

REVOKE ALL ON ALL TABLES IN SCHEMA ${mlSchema} FROM PUBLIC;
GRANT SELECT ON ALL TABLES IN SCHEMA ${mlSchema} TO ml_reader;
