-- +goose Up
-- Stage 2 of the catalogue (docs/decisions/catalog-templates.md): cards and
-- requests filled in by the template of their category, products without a GTIN
-- (T1), the unit "set" and the kind of a pack (T13). Additive: existing cards,
-- offers and requests keep their values and need no filling in.

-- The unit "set" (комплект, набор): counted, like a piece.
ALTER TABLE products DROP CONSTRAINT products_unit_valid;
ALTER TABLE products ADD CONSTRAINT products_unit_valid CHECK (unit IN
    ('piece', 'set', 'kg', 'tonne', 'bag', 'm', 'm2', 'm3', 'litre', 'pack', 'roll', 'sheet', 'pallet'));
ALTER TABLE catalog_requests DROP CONSTRAINT catalog_requests_unit_valid;
ALTER TABLE catalog_requests ADD CONSTRAINT catalog_requests_unit_valid CHECK (unit IN
    ('', 'piece', 'set', 'kg', 'tonne', 'bag', 'm', 'm2', 'm3', 'litre', 'pack', 'roll', 'sheet', 'pallet'));
ALTER TABLE attribute_template_versions DROP CONSTRAINT attribute_template_versions_units;
ALTER TABLE attribute_template_versions
    ADD CONSTRAINT attribute_template_versions_units CHECK (cardinality(units) > 0 AND units <@ ARRAY[
        'piece', 'set', 'kg', 'tonne', 'bag', 'm', 'm2', 'm3', 'litre', 'pack', 'roll', 'sheet', 'pallet']),
    -- Kinds of packs a supplier may name in an offer; the base unit stays the unit.
    ADD COLUMN packages      TEXT[]  NOT NULL DEFAULT '{}',
    -- T1: a product of this category may have no GTIN, with a reason and a check by a moderator.
    ADD COLUMN gtin_optional BOOLEAN NOT NULL DEFAULT FALSE,
    ADD CONSTRAINT attribute_template_versions_packages CHECK (packages <@ ARRAY[
        'coil', 'reel', 'box', 'balloon', 'bucket', 'canister', 'pallet', 'bag']);

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION unit_is_discrete(unit TEXT) RETURNS BOOLEAN AS $$
    SELECT unit IN ('piece', 'set', 'bag', 'pack', 'roll', 'sheet', 'pallet')
$$ LANGUAGE sql IMMUTABLE;
-- +goose StatementEnd
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION sale_rule_ok(unit TEXT, mode TEXT, pack NUMERIC, min_qty NUMERIC, step NUMERIC) RETURNS BOOLEAN AS $$
    SELECT COALESCE(min_qty > 0 AND step > 0 AND min_qty % step = 0
        AND (unit NOT IN ('piece', 'set', 'bag', 'pack', 'roll', 'sheet', 'pallet')
            OR (min_qty = trunc(min_qty) AND step = trunc(step) AND (pack IS NULL OR pack = trunc(pack))))
        AND CASE mode
            WHEN 'pack' THEN pack IS NOT NULL AND step % pack = 0
            WHEN 'piece' THEN unit NOT IN ('piece', 'set', 'bag', 'pack', 'roll', 'sheet', 'pallet') OR step = 1
            ELSE FALSE END, FALSE)
$$ LANGUAGE sql IMMUTABLE;
-- +goose StatementEnd

-- What the pack of an offer is: a coil of 100 m, a bucket of 20 kg. pack_size
-- still carries the quantity in base units, so stock and multiples are as before.
ALTER TABLE offers
    ADD COLUMN pack_kind TEXT,
    ADD CONSTRAINT offers_pack_kind_valid CHECK (pack_kind IS NULL OR (pack_size IS NOT NULL
        AND pack_kind IN ('coil', 'reel', 'box', 'balloon', 'bucket', 'canister', 'pallet', 'bag')));

-- Characteristics of a card. products.attributes stays the text shown to
-- people (public pages, the mobile app); the server writes both together.
ALTER TABLE products
    ADD COLUMN template_version_id  BIGINT REFERENCES attribute_template_versions (id) ON DELETE RESTRICT,
    -- T1: why there is no GTIN and which moderator checked it.
    ADD COLUMN no_gtin_reason       TEXT,
    ADD COLUMN no_gtin_confirmed_at TIMESTAMPTZ,
    ADD COLUMN no_gtin_confirmed_by BIGINT,
    ADD CONSTRAINT products_no_gtin_complete CHECK (
        num_nonnulls(no_gtin_reason, no_gtin_confirmed_at, no_gtin_confirmed_by) IN (0, 3)
        AND (no_gtin_reason IS NULL OR (btrim(no_gtin_reason) <> '' AND gtin IS NULL))),
    DROP CONSTRAINT products_reviewed_has_gtin,
    ADD CONSTRAINT products_reviewed_has_gtin CHECK (needs_review OR gtin IS NOT NULL OR no_gtin_reason IS NOT NULL);

CREATE TABLE product_attribute_values (
    product_id    BIGINT NOT NULL REFERENCES products (id) ON DELETE CASCADE,
    attribute_id  BIGINT NOT NULL REFERENCES attributes (id) ON DELETE RESTRICT,
    value         TEXT   NOT NULL, -- canonical text of templates.Check
    value_number  NUMERIC,         -- integer and number attributes, for filters
    PRIMARY KEY (product_id, attribute_id),
    CONSTRAINT product_attribute_values_not_blank CHECK (btrim(value) <> '')
);
CREATE INDEX product_attribute_values_text_idx ON product_attribute_values (attribute_id, value);
CREATE INDEX product_attribute_values_number_idx ON product_attribute_values (attribute_id, value_number) WHERE value_number IS NOT NULL;

ALTER TABLE catalog_requests
    ADD COLUMN characteristics      JSONB  NOT NULL DEFAULT '{}'::jsonb, -- code -> text; a draft may be incomplete
    -- The version the request was checked against when it was submitted.
    ADD COLUMN template_version_id  BIGINT REFERENCES attribute_template_versions (id) ON DELETE RESTRICT,
    ADD COLUMN no_gtin_reason       TEXT   NOT NULL DEFAULT '',
    ADD COLUMN no_gtin_confirmed_at TIMESTAMPTZ,
    ADD COLUMN no_gtin_confirmed_by BIGINT,
    ADD CONSTRAINT catalog_requests_characteristics_object CHECK (jsonb_typeof(characteristics) = 'object'),
    ADD CONSTRAINT catalog_requests_no_gtin_confirmed CHECK (
        num_nonnulls(no_gtin_confirmed_at, no_gtin_confirmed_by) IN (0, 2)
        AND (no_gtin_confirmed_at IS NULL OR no_gtin_reason <> '')),
    ADD CONSTRAINT catalog_requests_gtin_or_reason CHECK (gtin IS NULL OR no_gtin_reason = ''),
    DROP CONSTRAINT catalog_requests_complete,
    ADD CONSTRAINT catalog_requests_complete CHECK (status = 'draft' OR (
        submission_no > 0 AND submitted_at IS NOT NULL AND (status = 'needs_changes' OR (
        category_id IS NOT NULL AND btrim(name_kk) <> '' AND btrim(name_ru) <> '' AND unit <> ''
        AND (btrim(no_gtin_reason) <> '' OR (gtin IS NOT NULL AND gtin_source_kind IS NOT NULL AND btrim(gtin_source) <> '')))))),
    DROP CONSTRAINT catalog_requests_approved,
    ADD CONSTRAINT catalog_requests_approved CHECK (
        (status = 'approved') = (product_id IS NOT NULL)
        AND (status <> 'approved' OR gtin_confirmed_at IS NOT NULL OR no_gtin_confirmed_at IS NOT NULL));

-- As in 00009, plus the new fields.
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION catalog_requests_guard() RETURNS trigger AS $$
BEGIN
    IF TG_OP = 'INSERT' THEN
        IF NEW.status <> 'draft' THEN
            RAISE EXCEPTION 'a catalogue request starts as a draft' USING ERRCODE = 'check_violation';
        END IF;
        RETURN NEW;
    END IF;
    IF NEW.company_id <> OLD.company_id OR NEW.author_user_id <> OLD.author_user_id
        OR (NEW.status <> OLD.status AND (OLD.status, NEW.status) NOT IN (
            ('draft', 'in_review'), ('needs_changes', 'in_review'),
            ('in_review', 'approved'), ('in_review', 'needs_changes'), ('in_review', 'rejected'))) THEN
        RAISE EXCEPTION 'catalogue request cannot change from % to %', OLD.status, NEW.status USING ERRCODE = 'check_violation';
    END IF;
    -- What the moderator sees cannot change under review or after the decision.
    IF OLD.status IN ('in_review', 'approved', 'rejected') AND
        (NEW.category_id, NEW.name_kk, NEW.name_ru, NEW.brand, NEW.unit, NEW.description_kk, NEW.description_ru, NEW.gtin, NEW.gtin_source_kind, NEW.gtin_source,
            NEW.characteristics, NEW.template_version_id, NEW.no_gtin_reason)
        IS DISTINCT FROM
        (OLD.category_id, OLD.name_kk, OLD.name_ru, OLD.brand, OLD.unit, OLD.description_kk, OLD.description_ru, OLD.gtin, OLD.gtin_source_kind, OLD.gtin_source,
            OLD.characteristics, OLD.template_version_id, OLD.no_gtin_reason) THEN
        RAISE EXCEPTION 'catalogue request % is locked', OLD.id USING ERRCODE = 'check_violation';
    END IF;
    -- A confirmation belongs to one exact GTIN, or to one exact reason and category.
    IF NEW.gtin IS DISTINCT FROM OLD.gtin THEN
        NEW.confirmed_source_kind := NULL;
        NEW.confirmed_source := NULL;
        NEW.gtin_confirmed_at := NULL;
        NEW.gtin_confirmed_by := NULL;
    END IF;
    IF (NEW.no_gtin_reason, NEW.category_id) IS DISTINCT FROM (OLD.no_gtin_reason, OLD.category_id) THEN
        NEW.no_gtin_confirmed_at := NULL;
        NEW.no_gtin_confirmed_by := NULL;
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;
-- +goose StatementEnd

ALTER TABLE catalog_events
    DROP CONSTRAINT catalog_events_action_valid,
    ADD CONSTRAINT catalog_events_action_valid CHECK (action IN
        ('created', 'submitted', 'gtin_confirmed', 'no_gtin_confirmed', 'changes_requested', 'approved', 'rejected',
         'card_created', 'card_edited', 'card_gtin_confirmed', 'card_blocked', 'card_unblocked'));

-- As in 00013; a checked absence of a GTIN counts as a confirmed GTIN.
CREATE OR REPLACE VIEW public_offers AS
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
    AND p.is_active AND p.blocked_at IS NULL AND NOT p.is_demo AND NOT p.needs_review
    AND (p.gtin IS NOT NULL OR p.no_gtin_reason IS NOT NULL)
    AND cat.is_active;

-- +goose Down
-- The previous release works with this schema, so rolling it back does not need
-- this section. It refuses while anything only the new schema can hold exists.
-- +goose StatementBegin
DO $$
DECLARE
    n BIGINT;
BEGIN
    SELECT (SELECT count(*) FROM products WHERE template_version_id IS NOT NULL OR no_gtin_reason IS NOT NULL OR unit = 'set')
        + (SELECT count(*) FROM catalog_requests WHERE template_version_id IS NOT NULL OR characteristics <> '{}' OR no_gtin_reason <> '' OR unit = 'set')
        + (SELECT count(*) FROM offers WHERE pack_kind IS NOT NULL)
        + (SELECT count(*) FROM attribute_template_versions WHERE 'set' = ANY (units)) INTO n;
    IF n > 0 THEN
        RAISE EXCEPTION 'migration 00024 cannot be rolled back: % row(s) use characteristics, products without GTIN, the unit "set" or pack kinds', n
            USING ERRCODE = 'check_violation', HINT = 'Roll back the release only: it works with this schema (docs/deployment.md).';
    END IF;
END;
$$;
-- +goose StatementEnd

CREATE OR REPLACE VIEW public_offers AS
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

-- catalog_events keeps the wider check: history rows are never rewritten.

ALTER TABLE catalog_requests
    DROP CONSTRAINT catalog_requests_approved,
    DROP CONSTRAINT catalog_requests_complete,
    DROP CONSTRAINT catalog_requests_gtin_or_reason,
    DROP CONSTRAINT catalog_requests_no_gtin_confirmed,
    DROP CONSTRAINT catalog_requests_characteristics_object;
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION catalog_requests_guard() RETURNS trigger AS $$
BEGIN
    IF TG_OP = 'INSERT' THEN
        IF NEW.status <> 'draft' THEN
            RAISE EXCEPTION 'a catalogue request starts as a draft' USING ERRCODE = 'check_violation';
        END IF;
        RETURN NEW;
    END IF;
    IF NEW.company_id <> OLD.company_id OR NEW.author_user_id <> OLD.author_user_id
        OR (NEW.status <> OLD.status AND (OLD.status, NEW.status) NOT IN (
            ('draft', 'in_review'), ('needs_changes', 'in_review'),
            ('in_review', 'approved'), ('in_review', 'needs_changes'), ('in_review', 'rejected'))) THEN
        RAISE EXCEPTION 'catalogue request cannot change from % to %', OLD.status, NEW.status USING ERRCODE = 'check_violation';
    END IF;
    -- What the moderator sees cannot change under review or after the decision.
    IF OLD.status IN ('in_review', 'approved', 'rejected') AND
        (NEW.category_id, NEW.name_kk, NEW.name_ru, NEW.brand, NEW.unit, NEW.description_kk, NEW.description_ru, NEW.gtin, NEW.gtin_source_kind, NEW.gtin_source)
        IS DISTINCT FROM
        (OLD.category_id, OLD.name_kk, OLD.name_ru, OLD.brand, OLD.unit, OLD.description_kk, OLD.description_ru, OLD.gtin, OLD.gtin_source_kind, OLD.gtin_source) THEN
        RAISE EXCEPTION 'catalogue request % is locked', OLD.id USING ERRCODE = 'check_violation';
    END IF;
    -- A confirmation belongs to one exact GTIN.
    IF NEW.gtin IS DISTINCT FROM OLD.gtin THEN
        NEW.confirmed_source_kind := NULL;
        NEW.confirmed_source := NULL;
        NEW.gtin_confirmed_at := NULL;
        NEW.gtin_confirmed_by := NULL;
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;
-- +goose StatementEnd
ALTER TABLE catalog_requests
    DROP COLUMN no_gtin_confirmed_by,
    DROP COLUMN no_gtin_confirmed_at,
    DROP COLUMN no_gtin_reason,
    DROP COLUMN template_version_id,
    DROP COLUMN characteristics,
    DROP CONSTRAINT catalog_requests_unit_valid,
    ADD CONSTRAINT catalog_requests_unit_valid CHECK (unit IN ('', 'piece', 'kg', 'tonne', 'bag', 'm', 'm2', 'm3', 'litre', 'pack', 'roll', 'sheet', 'pallet')),
    ADD CONSTRAINT catalog_requests_complete CHECK (status = 'draft' OR (
        submission_no > 0 AND submitted_at IS NOT NULL AND (status = 'needs_changes' OR (
        category_id IS NOT NULL AND btrim(name_kk) <> '' AND btrim(name_ru) <> '' AND unit <> ''
        AND gtin IS NOT NULL AND gtin_source_kind IS NOT NULL AND btrim(gtin_source) <> '')))),
    ADD CONSTRAINT catalog_requests_approved CHECK (
        (status = 'approved') = (product_id IS NOT NULL) AND (status <> 'approved' OR gtin_confirmed_at IS NOT NULL));

DROP TABLE product_attribute_values;
ALTER TABLE products
    DROP CONSTRAINT products_reviewed_has_gtin,
    DROP CONSTRAINT products_no_gtin_complete,
    DROP COLUMN no_gtin_confirmed_by,
    DROP COLUMN no_gtin_confirmed_at,
    DROP COLUMN no_gtin_reason,
    DROP COLUMN template_version_id,
    ADD CONSTRAINT products_reviewed_has_gtin CHECK (needs_review OR gtin IS NOT NULL),
    DROP CONSTRAINT products_unit_valid,
    ADD CONSTRAINT products_unit_valid CHECK (unit IN ('piece', 'kg', 'tonne', 'bag', 'm', 'm2', 'm3', 'litre', 'pack', 'roll', 'sheet', 'pallet'));

ALTER TABLE offers DROP CONSTRAINT offers_pack_kind_valid, DROP COLUMN pack_kind;
ALTER TABLE attribute_template_versions
    DROP CONSTRAINT attribute_template_versions_packages,
    DROP COLUMN gtin_optional,
    DROP COLUMN packages,
    DROP CONSTRAINT attribute_template_versions_units,
    ADD CONSTRAINT attribute_template_versions_units CHECK (cardinality(units) > 0 AND units <@ ARRAY[
        'piece', 'kg', 'tonne', 'bag', 'm', 'm2', 'm3', 'litre', 'pack', 'roll', 'sheet', 'pallet']);

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION unit_is_discrete(unit TEXT) RETURNS BOOLEAN AS $$
    SELECT unit IN ('piece', 'bag', 'pack', 'roll', 'sheet', 'pallet')
$$ LANGUAGE sql IMMUTABLE;
-- +goose StatementEnd
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION sale_rule_ok(unit TEXT, mode TEXT, pack NUMERIC, min_qty NUMERIC, step NUMERIC) RETURNS BOOLEAN AS $$
    SELECT COALESCE(min_qty > 0 AND step > 0 AND min_qty % step = 0
        AND (unit NOT IN ('piece', 'bag', 'pack', 'roll', 'sheet', 'pallet')
            OR (min_qty = trunc(min_qty) AND step = trunc(step) AND (pack IS NULL OR pack = trunc(pack))))
        AND CASE mode
            WHEN 'pack' THEN pack IS NOT NULL AND step % pack = 0
            WHEN 'piece' THEN unit NOT IN ('piece', 'bag', 'pack', 'roll', 'sheet', 'pallet') OR step = 1
            ELSE FALSE END, FALSE)
$$ LANGUAGE sql IMMUTABLE;
-- +goose StatementEnd
