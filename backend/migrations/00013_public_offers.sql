-- +goose Up
-- Step 3.4: the single definition of a publicly shown real offer (D1).
-- Additive only: no rows change.
--
-- An offer is shown when all of these hold at once (decisions C8, C10, R6):
--   the owner chose "published";
--   the company is active, real, a supplier and currently verified;
--   the card is active, real, not blocked, reviewed and has a confirmed GTIN,
--   and its category is active;
--   the offer is complete (price, seller article, VAT status).
-- Losing any condition stops the display at once; regaining it brings the
-- display back only for offers whose owner still chose "published". Stock does
-- not decide the display, only whether a price level can be ordered (C6).
--
-- Closed prices are not here: offer_price_tiers is read only by the
-- /companies/:id/prices route. Demo offers are shown separately (C5, R7).
CREATE VIEW public_offers AS
SELECT o.id, o.product_id, o.supplier_company_id,
    o.price_tiyn, o.currency, o.retail_sale_mode, o.min_order_quantity, o.retail_step,
    o.pack_size, o.stock_quantity, o.vat_status, o.seller_sku, o.city,
    o.delivery_available, o.delivery_days_min, o.delivery_days_max, o.delivery_terms_kk, o.delivery_terms_ru,
    o.updated_at
FROM offers o
JOIN companies c ON c.id = o.supplier_company_id
JOIN products p ON p.id = o.product_id
JOIN categories cat ON cat.id = p.category_id
WHERE NOT o.is_demo AND o.owner_state = 'published'
    AND o.price_tiyn IS NOT NULL AND o.seller_sku IS NOT NULL AND o.vat_status IS NOT NULL
    AND c.status = 'active' AND c.is_supplier AND c.verified_request_id IS NOT NULL AND NOT c.is_demo
    AND p.is_active AND p.blocked_at IS NULL AND NOT p.is_demo AND NOT p.needs_review AND p.gtin IS NOT NULL
    AND cat.is_active;

-- C10 + C8: removing the supplier direction resets "published" to "hidden",
-- so a later verification does not publish the offers again. The owner
-- publishes them explicitly. The API writes the history before the update;
-- this trigger is the last line of defence for any other path.
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION companies_supplier_removed() RETURNS trigger AS $$
BEGIN
    UPDATE offers SET owner_state = 'hidden', version = version + 1
    WHERE supplier_company_id = NEW.id AND owner_state = 'published';
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;
-- +goose StatementEnd

CREATE TRIGGER companies_supplier_removed
    AFTER UPDATE OF is_supplier ON companies
    FOR EACH ROW WHEN (OLD.is_supplier AND NOT NEW.is_supplier)
    EXECUTE FUNCTION companies_supplier_removed();

-- The history records why the offer was hidden by the system.
ALTER TABLE offer_events DROP CONSTRAINT offer_events_action_valid;
ALTER TABLE offer_events ADD CONSTRAINT offer_events_action_valid
    CHECK (action IN ('created', 'updated', 'published', 'hidden', 'hidden_supplier_removed'));

-- +goose Down
-- Real offers become invisible again (the previous release reads is_active).
-- The wider offer_events check stays: history rows are never rewritten.
DROP TRIGGER IF EXISTS companies_supplier_removed ON companies;
DROP FUNCTION IF EXISTS companies_supplier_removed();
DROP VIEW IF EXISTS public_offers;
