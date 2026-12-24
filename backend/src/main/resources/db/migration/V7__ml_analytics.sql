-- Platform-owned, curated analytics. The runtime ML principal never reads public tables.
CREATE SCHEMA ml;
REVOKE ALL ON SCHEMA ml FROM PUBLIC;

DO $$
BEGIN
 IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'ml_reader') THEN
   CREATE ROLE ml_reader NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION;
 END IF;
END $$;

-- Snapshot the pre-update stock when the first post-expiry mutation occurs.
CREATE TABLE ml.offer_expiry_stock (
 offer_id uuid PRIMARY KEY,
 quantity_available integer NOT NULL CHECK (quantity_available >= 0),
 captured_at timestamptz NOT NULL DEFAULT clock_timestamp()
);
CREATE FUNCTION ml.capture_expiry_stock() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, ml AS $$
BEGIN
 IF OLD.pickup_end_at <= statement_timestamp()
    AND (OLD.deleted_at IS NULL OR OLD.deleted_at >= OLD.pickup_end_at) THEN
   INSERT INTO ml.offer_expiry_stock(offer_id, quantity_available)
   VALUES (OLD.id, OLD.quantity_available)
   ON CONFLICT (offer_id) DO NOTHING;
 END IF;
 RETURN NEW;
END $$;
CREATE TRIGGER ml_capture_expiry_stock BEFORE UPDATE ON public.offers
FOR EACH ROW EXECUTE FUNCTION ml.capture_expiry_stock();
REVOKE ALL ON FUNCTION ml.capture_expiry_stock() FROM PUBLIC;

-- Existing mature offers can be reconstructed from current stock and late
-- cancellations. The trigger preserves the outcome for future offers.
CREATE VIEW ml.v_offer_outcomes AS
SELECT o.id AS offer_id, o.business_id, c.slug AS category,
       o.price, o.original_price, o.quantity_total, o.created_at,
       o.pickup_start_at AS pickup_start, o.pickup_end_at AS pickup_end,
       units.leftover_units, units.leftover_units = 0 AS sold_out_flag,
       units.leftover_units > 0 AS unsold_flag,
       1.0 - units.leftover_units::numeric / o.quantity_total AS sell_through_ratio
FROM public.offers o
JOIN public.offer_categories c ON c.id=o.category_id
LEFT JOIN ml.offer_expiry_stock snapshot ON snapshot.offer_id=o.id
CROSS JOIN LATERAL (
 SELECT greatest(0, least(o.quantity_total,
   coalesce(snapshot.quantity_available,
      o.quantity_available - coalesce((
        SELECT sum(ord.quantity) FROM public.orders ord
        WHERE ord.offer_id=o.id AND ord.status='CANCELED'
          AND ord.canceled_at > o.pickup_end_at
          AND (o.deleted_at IS NULL OR ord.canceled_at < o.deleted_at)
      ), 0))))::integer AS leftover_units
) units
WHERE o.pickup_end_at <= CURRENT_TIMESTAMP
  AND (o.deleted_at IS NULL OR o.deleted_at >= o.pickup_end_at);

-- Aggregate order events at UTC-hour grain, without any customer identifiers.
CREATE VIEW ml.v_order_velocity AS
SELECT offer_id, date_trunc('hour', created_at, 'UTC') AS order_hour,
       count(*) AS order_count, sum(quantity) AS units_ordered
FROM public.orders
WHERE offer_id IS NOT NULL
GROUP BY offer_id, date_trunc('hour', created_at, 'UTC');

CREATE VIEW ml.v_business_sell_through AS
SELECT business_id, category,
       extract(hour FROM pickup_start AT TIME ZONE 'UTC')::integer AS pickup_hour,
       count(*) AS offer_count,
       1.0 - sum(leftover_units)::numeric / sum(quantity_total) AS sell_through_ratio
FROM ml.v_offer_outcomes
WHERE pickup_end >= CURRENT_TIMESTAMP - interval '90 days'
GROUP BY business_id, category, extract(hour FROM pickup_start AT TIME ZONE 'UTC');

GRANT USAGE ON SCHEMA ml TO ml_reader;
GRANT SELECT ON ml.v_offer_outcomes, ml.v_order_velocity, ml.v_business_sell_through TO ml_reader;
