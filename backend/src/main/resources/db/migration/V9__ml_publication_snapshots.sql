-- Capture the inputs known when an offer is first published. The current offer
-- row cannot establish what an already-published offer looked like.
CREATE TABLE ml.offer_publication (
 offer_id uuid PRIMARY KEY,
 business_id uuid NOT NULL,
 category text NOT NULL,
 price numeric NOT NULL,
 original_price numeric NOT NULL,
 quantity_total integer NOT NULL,
 quantity_available integer NOT NULL,
 created_at timestamptz NOT NULL,
 published_at timestamptz NOT NULL,
 pickup_start timestamptz NOT NULL,
 pickup_end timestamptz NOT NULL,
 eligible boolean NOT NULL DEFAULT true
);

CREATE FUNCTION ml.capture_publication() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, ml AS $$
BEGIN
 IF TG_OP = 'UPDATE' THEN
   IF OLD.published_at IS NOT NULL THEN
     IF (OLD.pickup_start_at, OLD.pickup_end_at, OLD.quantity_total)
          IS DISTINCT FROM
        (NEW.pickup_start_at, NEW.pickup_end_at, NEW.quantity_total) THEN
       UPDATE ml.offer_publication SET eligible = false WHERE offer_id = NEW.id;
     END IF;
     RETURN NEW;
   END IF;
 END IF;

 IF NEW.published_at IS NOT NULL THEN
   INSERT INTO ml.offer_publication (
     offer_id, business_id, category, price, original_price, quantity_total,
     quantity_available, created_at, published_at, pickup_start, pickup_end
   )
   SELECT NEW.id, NEW.business_id,
          CASE WHEN c.slug = 'fruitAndVeg' THEN 'fruit-and-veg' ELSE c.slug END,
          NEW.price, NEW.original_price,
          NEW.quantity_total, NEW.quantity_available, NEW.created_at,
          NEW.published_at, NEW.pickup_start_at, NEW.pickup_end_at
   FROM public.offer_categories c WHERE c.id = NEW.category_id
   ON CONFLICT (offer_id) DO NOTHING;
 END IF;
 RETURN NEW;
END $$;

CREATE TRIGGER ml_capture_publication
AFTER INSERT OR UPDATE OF published_at, pickup_start_at, pickup_end_at, quantity_total
ON public.offers FOR EACH ROW EXECUTE FUNCTION ml.capture_publication();
REVOKE ALL ON FUNCTION ml.capture_publication() FROM PUBLIC;

CREATE VIEW ml.v_offer_publication_outcomes AS
SELECT p.offer_id, p.business_id, p.category, p.price, p.original_price,
       p.quantity_total, p.quantity_available, p.created_at,
       greatest(p.created_at, p.published_at) AS scored_at,
       p.pickup_start, p.pickup_end, o.leftover_units
FROM ml.offer_publication p
JOIN ml.v_offer_outcomes o ON o.offer_id = p.offer_id
WHERE p.eligible AND greatest(p.created_at, p.published_at) < p.pickup_end;

GRANT SELECT ON ml.v_offer_publication_outcomes TO ml_reader;
