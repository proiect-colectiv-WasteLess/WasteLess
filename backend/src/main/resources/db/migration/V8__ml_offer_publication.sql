CREATE TABLE offer_publication_snapshots (
    offer_id uuid PRIMARY KEY REFERENCES offers(id) ON DELETE CASCADE,
    business_id uuid NOT NULL,
    category text NOT NULL,
    price numeric(10,2) NOT NULL,
    original_price numeric(10,2) NOT NULL,
    quantity_total int NOT NULL,
    pickup_start timestamptz NOT NULL,
    pickup_end timestamptz NOT NULL,
    published_at timestamptz NOT NULL
);

CREATE FUNCTION capture_offer_publication() RETURNS trigger
LANGUAGE plpgsql SET search_path FROM CURRENT AS $$
BEGIN
    IF NEW.published_at IS NULL THEN
        RETURN NULL;
    END IF;
    IF TG_OP = 'UPDATE' THEN
        IF OLD.published_at IS NOT NULL THEN
            RETURN NULL;
        END IF;
    END IF;
    INSERT INTO offer_publication_snapshots
    SELECT NEW.id, NEW.business_id, c.slug, NEW.price, NEW.original_price,
           NEW.quantity_total, NEW.pickup_start_at, NEW.pickup_end_at, NEW.published_at
    FROM offer_categories c WHERE c.id = NEW.category_id
    ON CONFLICT (offer_id) DO NOTHING;
    RETURN NULL;
END;
$$;

CREATE TRIGGER capture_offer_publication
AFTER INSERT OR UPDATE OF published_at ON offers
FOR EACH ROW EXECUTE FUNCTION capture_offer_publication();

CREATE VIEW ${mlSchema}.v_training_outcomes AS
SELECT p.offer_id, p.business_id, p.category, p.price, p.original_price,
       p.quantity_total, p.pickup_start, p.pickup_end, p.published_at,
       o.leftover_units
FROM offer_publication_snapshots p
JOIN ${mlSchema}.v_offer_outcomes o ON o.offer_id = p.offer_id
WHERE o.pickup_start = p.pickup_start AND o.pickup_end = p.pickup_end
  AND o.quantity_total = p.quantity_total;

GRANT SELECT ON ${mlSchema}.v_training_outcomes TO ml_reader;
