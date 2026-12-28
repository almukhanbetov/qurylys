-- +goose Up
-- K2A, manual product management (docs/plans/catalog-2.0/kaspigoods-k-plan.md):
-- the model of a product (internal/details), and a supplier's request to change
-- an existing card, decided by a moderator like a request for a new one.
-- Additive: existing cards and requests keep their values; every existing
-- request is a request for a new card.

ALTER TABLE products
    ADD COLUMN model TEXT NOT NULL DEFAULT '',
    ADD CONSTRAINT products_model_valid CHECK (char_length(model) <= 100 AND model = btrim(model));
ALTER TABLE catalog_requests
    ADD COLUMN model TEXT NOT NULL DEFAULT '',
    ADD CONSTRAINT catalog_requests_model_valid CHECK (char_length(model) <= 100 AND model = btrim(model));

-- N3 for the model, as products_details_guard does for the other details.
-- +goose StatementBegin
CREATE FUNCTION products_model_guard() RETURNS trigger AS $$
BEGIN
    IF OLD.model <> '' AND NEW.model <> OLD.model
        AND EXISTS (SELECT 1 FROM offers WHERE product_id = OLD.id AND NOT is_demo) THEN
        RAISE EXCEPTION 'product % has linked offers: a filled-in model is locked', OLD.id USING ERRCODE = 'check_violation';
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;
-- +goose StatementEnd
CREATE TRIGGER products_model_guard BEFORE UPDATE OF model ON products
    FOR EACH ROW EXECUTE FUNCTION products_model_guard();

-- A change request names the card and the version it was written against; on
-- approval the card becomes its product. It never carries a GTIN: the GTIN of
-- a card changes only through a moderator's confirmation.
ALTER TABLE catalog_requests
    ADD COLUMN kind              TEXT    NOT NULL DEFAULT 'new',
    ADD COLUMN target_product_id BIGINT  REFERENCES products (id) ON DELETE RESTRICT,
    ADD COLUMN target_version    INTEGER,
    ADD CONSTRAINT catalog_requests_kind_valid CHECK (kind IN ('new', 'change')),
    ADD CONSTRAINT catalog_requests_target CHECK (
        (kind = 'change') = (target_product_id IS NOT NULL)
        AND (target_product_id IS NULL) = (target_version IS NULL)
        AND (kind = 'new' OR (gtin IS NULL AND no_gtin_reason = '')));
CREATE INDEX catalog_requests_target_idx ON catalog_requests (target_product_id) WHERE target_product_id IS NOT NULL;
-- One unfinished change request of a company per card.
CREATE UNIQUE INDEX catalog_requests_one_open_change ON catalog_requests (company_id, target_product_id)
    WHERE kind = 'change' AND status IN ('draft', 'in_review', 'needs_changes');

ALTER TABLE catalog_requests
    DROP CONSTRAINT catalog_requests_complete,
    ADD CONSTRAINT catalog_requests_complete CHECK (status = 'draft' OR (
        submission_no > 0 AND submitted_at IS NOT NULL AND (status = 'needs_changes' OR (
        category_id IS NOT NULL AND btrim(name_kk) <> '' AND btrim(name_ru) <> '' AND unit <> ''
        AND (kind = 'change' OR btrim(no_gtin_reason) <> '' OR (gtin IS NOT NULL AND gtin_source_kind IS NOT NULL AND btrim(gtin_source) <> '')))))),
    DROP CONSTRAINT catalog_requests_approved,
    ADD CONSTRAINT catalog_requests_approved CHECK (
        (status = 'approved') = (product_id IS NOT NULL)
        AND (status <> 'approved' OR kind = 'change' OR gtin_confirmed_at IS NOT NULL OR no_gtin_confirmed_at IS NOT NULL)
        AND (status <> 'approved' OR kind = 'new' OR product_id = target_product_id));

-- The kind and the target never change; the model is locked like the details
-- (catalog_requests_guard and catalog_requests_details_guard cover the rest).
-- +goose StatementBegin
CREATE FUNCTION catalog_requests_change_guard() RETURNS trigger AS $$
BEGIN
    IF (NEW.kind, NEW.target_product_id, NEW.target_version) IS DISTINCT FROM (OLD.kind, OLD.target_product_id, OLD.target_version) THEN
        RAISE EXCEPTION 'catalogue request %: the kind and the card cannot change', OLD.id USING ERRCODE = 'check_violation';
    END IF;
    IF OLD.status IN ('in_review', 'approved', 'rejected') AND NEW.model IS DISTINCT FROM OLD.model THEN
        RAISE EXCEPTION 'catalogue request % is locked', OLD.id USING ERRCODE = 'check_violation';
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;
-- +goose StatementEnd
CREATE TRIGGER catalog_requests_change_guard BEFORE UPDATE ON catalog_requests
    FOR EACH ROW EXECUTE FUNCTION catalog_requests_change_guard();

-- +goose Down
-- Refuses while change requests or filled-in models exist: dropping them would
-- lose people's work.
-- +goose StatementBegin
DO $$
BEGIN
    IF EXISTS (SELECT 1 FROM catalog_requests WHERE kind = 'change') THEN
        RAISE EXCEPTION 'change requests exist: remove them before rolling back 00028' USING ERRCODE = 'check_violation';
    END IF;
    IF EXISTS (SELECT 1 FROM products WHERE model <> '') OR EXISTS (SELECT 1 FROM catalog_requests WHERE model <> '') THEN
        RAISE EXCEPTION 'models are filled in: clear them before rolling back 00028' USING ERRCODE = 'check_violation';
    END IF;
END;
$$;
-- +goose StatementEnd
DROP TRIGGER catalog_requests_change_guard ON catalog_requests;
DROP FUNCTION catalog_requests_change_guard();
ALTER TABLE catalog_requests
    DROP CONSTRAINT catalog_requests_approved,
    ADD CONSTRAINT catalog_requests_approved CHECK (
        (status = 'approved') = (product_id IS NOT NULL)
        AND (status <> 'approved' OR gtin_confirmed_at IS NOT NULL OR no_gtin_confirmed_at IS NOT NULL)),
    DROP CONSTRAINT catalog_requests_complete,
    ADD CONSTRAINT catalog_requests_complete CHECK (status = 'draft' OR (
        submission_no > 0 AND submitted_at IS NOT NULL AND (status = 'needs_changes' OR (
        category_id IS NOT NULL AND btrim(name_kk) <> '' AND btrim(name_ru) <> '' AND unit <> ''
        AND (btrim(no_gtin_reason) <> '' OR (gtin IS NOT NULL AND gtin_source_kind IS NOT NULL AND btrim(gtin_source) <> '')))))),
    DROP CONSTRAINT catalog_requests_target,
    DROP CONSTRAINT catalog_requests_kind_valid,
    DROP COLUMN target_version,
    DROP COLUMN target_product_id,
    DROP COLUMN kind;
DROP TRIGGER products_model_guard ON products;
DROP FUNCTION products_model_guard();
ALTER TABLE catalog_requests DROP COLUMN model;
ALTER TABLE products DROP COLUMN model;
