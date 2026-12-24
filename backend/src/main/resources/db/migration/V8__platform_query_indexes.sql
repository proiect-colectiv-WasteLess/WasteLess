-- All-status history queries sort by creation time and id within one owner.
CREATE INDEX ix_orders_customer_created ON orders(customer_user_id, created_at DESC, id);
CREATE INDEX ix_orders_business_created ON orders(business_id, created_at DESC, id);
-- Discovery first limits nearby locations, then live offers for those locations.
CREATE INDEX ix_offer_live_location_category_end
 ON offers(location_id, category_id, pickup_end_at)
 WHERE status='ACTIVE' AND deleted_at IS NULL AND quantity_available>0;
-- The failure alert counts only outstanding failed refunds.
CREATE INDEX ix_refunds_failed ON refunds(id) WHERE status='FAILED';
