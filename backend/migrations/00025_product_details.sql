-- +goose Up
-- The product form by the PDF (docs/plans/product-form-compliance.md):
-- manufacturer, country of origin, manufacturer's article, weight and size of
-- the package, photos, the barcode of a supplier's pack and an offer drafted
-- together with a request. Additive: existing cards, requests and offers keep
-- their values and need no filling in; what is required is decided on
-- submission by the application, not here.

ALTER TABLE products
    ADD COLUMN manufacturer      TEXT NOT NULL DEFAULT '',
    ADD COLUMN country_code      TEXT, -- ISO 3166-1 alpha-2, where the product is made
    ADD COLUMN mpn               TEXT NOT NULL DEFAULT '', -- the manufacturer's article, not a seller's SKU
    ADD COLUMN net_weight_g      BIGINT,
    ADD COLUMN gross_weight_g    BIGINT,
    ADD COLUMN package_length_mm INTEGER,
    ADD COLUMN package_width_mm  INTEGER,
    ADD COLUMN package_height_mm INTEGER,
    ADD CONSTRAINT products_manufacturer_valid CHECK (char_length(manufacturer) <= 200 AND manufacturer = btrim(manufacturer)),
    ADD CONSTRAINT products_country_valid CHECK (country_code ~ '^[A-Z]{2}$'),
    ADD CONSTRAINT products_mpn_valid CHECK (char_length(mpn) <= 64 AND mpn = btrim(mpn)),
    ADD CONSTRAINT products_weight_valid CHECK (net_weight_g BETWEEN 1 AND 100000000 AND gross_weight_g BETWEEN 1 AND 100000000
        AND gross_weight_g >= net_weight_g),
    ADD CONSTRAINT products_package_valid CHECK (package_length_mm BETWEEN 1 AND 100000 AND package_width_mm BETWEEN 1 AND 100000
        AND package_height_mm BETWEEN 1 AND 100000);
CREATE INDEX products_mpn_trgm_idx ON products USING gin (mpn gin_trgm_ops);

ALTER TABLE catalog_requests
    ADD COLUMN manufacturer      TEXT NOT NULL DEFAULT '',
    ADD COLUMN country_code      TEXT,
    ADD COLUMN mpn               TEXT NOT NULL DEFAULT '',
    ADD COLUMN net_weight_g      BIGINT,
    ADD COLUMN gross_weight_g    BIGINT,
    ADD COLUMN package_length_mm INTEGER,
    ADD COLUMN package_width_mm  INTEGER,
    ADD COLUMN package_height_mm INTEGER,
    ADD CONSTRAINT catalog_requests_manufacturer_valid CHECK (char_length(manufacturer) <= 200 AND manufacturer = btrim(manufacturer)),
    ADD CONSTRAINT catalog_requests_country_valid CHECK (country_code ~ '^[A-Z]{2}$'),
    ADD CONSTRAINT catalog_requests_mpn_valid CHECK (char_length(mpn) <= 64 AND mpn = btrim(mpn)),
    ADD CONSTRAINT catalog_requests_weight_valid CHECK (net_weight_g BETWEEN 1 AND 100000000 AND gross_weight_g BETWEEN 1 AND 100000000
        AND gross_weight_g >= net_weight_g),
    ADD CONSTRAINT catalog_requests_package_valid CHECK (package_length_mm BETWEEN 1 AND 100000 AND package_width_mm BETWEEN 1 AND 100000
        AND package_height_mm BETWEEN 1 AND 100000);

-- N3 for the new fields: while suppliers offer the card, an empty field may be
-- filled in, a filled one does not change.
-- +goose StatementBegin
CREATE FUNCTION products_details_guard() RETURNS trigger AS $$
BEGIN
    IF ((OLD.manufacturer <> '' AND NEW.manufacturer <> OLD.manufacturer)
        OR (OLD.mpn <> '' AND NEW.mpn <> OLD.mpn)
        OR (OLD.country_code IS NOT NULL AND NEW.country_code IS DISTINCT FROM OLD.country_code)
        OR (OLD.net_weight_g IS NOT NULL AND NEW.net_weight_g IS DISTINCT FROM OLD.net_weight_g)
        OR (OLD.gross_weight_g IS NOT NULL AND NEW.gross_weight_g IS DISTINCT FROM OLD.gross_weight_g)
        OR (OLD.package_length_mm IS NOT NULL AND NEW.package_length_mm IS DISTINCT FROM OLD.package_length_mm)
        OR (OLD.package_width_mm IS NOT NULL AND NEW.package_width_mm IS DISTINCT FROM OLD.package_width_mm)
        OR (OLD.package_height_mm IS NOT NULL AND NEW.package_height_mm IS DISTINCT FROM OLD.package_height_mm))
        AND EXISTS (SELECT 1 FROM offers WHERE product_id = OLD.id AND NOT is_demo) THEN
        RAISE EXCEPTION 'product % has linked offers: filled-in details are locked', OLD.id USING ERRCODE = 'check_violation';
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;
-- +goose StatementEnd
CREATE TRIGGER products_details_guard BEFORE UPDATE OF manufacturer, country_code, mpn, net_weight_g, gross_weight_g,
    package_length_mm, package_width_mm, package_height_mm ON products
    FOR EACH ROW EXECUTE FUNCTION products_details_guard();

-- What the moderator sees does not change under review or after the decision
-- (catalog_requests_guard covers the older fields).
-- +goose StatementBegin
CREATE FUNCTION catalog_requests_details_guard() RETURNS trigger AS $$
BEGIN
    IF OLD.status IN ('in_review', 'approved', 'rejected') AND
        (NEW.manufacturer, NEW.country_code, NEW.mpn, NEW.net_weight_g, NEW.gross_weight_g, NEW.package_length_mm, NEW.package_width_mm, NEW.package_height_mm)
        IS DISTINCT FROM
        (OLD.manufacturer, OLD.country_code, OLD.mpn, OLD.net_weight_g, OLD.gross_weight_g, OLD.package_length_mm, OLD.package_width_mm, OLD.package_height_mm) THEN
        RAISE EXCEPTION 'catalogue request % is locked', OLD.id USING ERRCODE = 'check_violation';
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;
-- +goose StatementEnd
CREATE TRIGGER catalog_requests_details_guard BEFORE UPDATE OF manufacturer, country_code, mpn, net_weight_g, gross_weight_g,
    package_length_mm, package_width_mm, package_height_mm ON catalog_requests
    FOR EACH ROW EXECUTE FUNCTION catalog_requests_details_guard();

-- Photos (N5). The server stores its own JPEG, never the uploaded bytes: no
-- EXIF, no foreign content. A photo is uploaded first and linked when the form
-- is saved; unlinked ones are removed a day later.
CREATE TABLE product_images (
    id          BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    uploaded_by BIGINT      NOT NULL REFERENCES users (id) ON DELETE RESTRICT,
    sha256      TEXT        NOT NULL,
    width       INTEGER     NOT NULL,
    height      INTEGER     NOT NULL,
    data        BYTEA       NOT NULL,
    thumb       BYTEA       NOT NULL,
    created_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT product_images_size CHECK (width BETWEEN 1 AND 1600 AND height BETWEEN 1 AND 1600
        AND octet_length(data) BETWEEN 1 AND 5242880 AND octet_length(thumb) BETWEEN 1 AND 1048576),
    CONSTRAINT product_images_sha CHECK (sha256 ~ '^[0-9a-f]{64}$')
);
CREATE INDEX product_images_uploader_idx ON product_images (uploaded_by, created_at);

CREATE TABLE product_image_links (
    product_id BIGINT   NOT NULL REFERENCES products (id) ON DELETE CASCADE,
    image_id   BIGINT   NOT NULL REFERENCES product_images (id) ON DELETE RESTRICT,
    position   SMALLINT NOT NULL, -- 1 is the main photo
    PRIMARY KEY (product_id, position),
    CONSTRAINT product_image_links_once UNIQUE (product_id, image_id),
    CONSTRAINT product_image_links_position CHECK (position BETWEEN 1 AND 5)
);
CREATE INDEX product_image_links_image_idx ON product_image_links (image_id);

CREATE TABLE catalog_request_images (
    request_id BIGINT   NOT NULL REFERENCES catalog_requests (id) ON DELETE CASCADE,
    image_id   BIGINT   NOT NULL REFERENCES product_images (id) ON DELETE RESTRICT,
    position   SMALLINT NOT NULL,
    PRIMARY KEY (request_id, position),
    CONSTRAINT catalog_request_images_once UNIQUE (request_id, image_id),
    CONSTRAINT catalog_request_images_position CHECK (position BETWEEN 1 AND 5)
);
CREATE INDEX catalog_request_images_image_idx ON catalog_request_images (image_id);

-- The moderator decides on the photos that were submitted.
-- +goose StatementBegin
CREATE FUNCTION catalog_request_images_guard() RETURNS trigger AS $$
DECLARE
    request BIGINT := CASE WHEN TG_OP = 'DELETE' THEN OLD.request_id ELSE NEW.request_id END;
BEGIN
    IF EXISTS (SELECT 1 FROM catalog_requests WHERE id = request AND status IN ('in_review', 'approved', 'rejected')) THEN
        RAISE EXCEPTION 'catalogue request % is locked', request USING ERRCODE = 'check_violation';
    END IF;
    RETURN CASE WHEN TG_OP = 'DELETE' THEN OLD ELSE NEW END;
END;
$$ LANGUAGE plpgsql;
-- +goose StatementEnd
CREATE TRIGGER catalog_request_images_guard BEFORE INSERT OR UPDATE OR DELETE ON catalog_request_images
    FOR EACH ROW EXECUTE FUNCTION catalog_request_images_guard();

-- The barcode of the supplier's pack (a carton of 12). Not unique: several
-- suppliers sell the same carton.
ALTER TABLE offers
    ADD COLUMN pack_gtin TEXT,
    ADD CONSTRAINT offers_pack_gtin_valid CHECK (pack_gtin IS NULL OR (pack_size IS NOT NULL AND gtin14_valid(pack_gtin)));

-- The offer a supplier fills in together with a request. It becomes a draft in
-- offers when the card is approved; the moderator does not see it. input is
-- the body of POST /companies/:id/offers.
CREATE TABLE catalog_request_offers (
    request_id BIGINT      PRIMARY KEY REFERENCES catalog_requests (id) ON DELETE CASCADE,
    input      JSONB       NOT NULL,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT catalog_request_offers_object CHECK (jsonb_typeof(input) = 'object')
);

-- +goose Down
-- The previous release works with this schema, so rolling it back does not need
-- this section. It refuses while anything only the new schema can hold exists.
-- +goose StatementBegin
DO $$
DECLARE
    n BIGINT;
BEGIN
    SELECT (SELECT count(*) FROM products WHERE manufacturer <> '' OR mpn <> ''
            OR num_nonnulls(country_code, net_weight_g, gross_weight_g, package_length_mm, package_width_mm, package_height_mm) > 0)
        + (SELECT count(*) FROM catalog_requests WHERE manufacturer <> '' OR mpn <> ''
            OR num_nonnulls(country_code, net_weight_g, gross_weight_g, package_length_mm, package_width_mm, package_height_mm) > 0)
        + (SELECT count(*) FROM product_images) + (SELECT count(*) FROM catalog_request_offers)
        + (SELECT count(*) FROM offers WHERE pack_gtin IS NOT NULL) INTO n;
    IF n > 0 THEN
        RAISE EXCEPTION 'migration 00025 cannot be rolled back: % row(s) use details, photos, drafted offers or pack barcodes', n
            USING ERRCODE = 'check_violation', HINT = 'Roll back the release only: it works with this schema (docs/deployment.md).';
    END IF;
END;
$$;
-- +goose StatementEnd
DROP TABLE catalog_request_offers;
ALTER TABLE offers DROP CONSTRAINT offers_pack_gtin_valid, DROP COLUMN pack_gtin;
DROP TABLE catalog_request_images;
DROP FUNCTION catalog_request_images_guard();
DROP TABLE product_image_links;
DROP TABLE product_images;
DROP TRIGGER catalog_requests_details_guard ON catalog_requests;
DROP FUNCTION catalog_requests_details_guard();
DROP TRIGGER products_details_guard ON products;
DROP FUNCTION products_details_guard();
ALTER TABLE catalog_requests
    DROP COLUMN package_height_mm, DROP COLUMN package_width_mm, DROP COLUMN package_length_mm,
    DROP COLUMN gross_weight_g, DROP COLUMN net_weight_g, DROP COLUMN mpn, DROP COLUMN country_code, DROP COLUMN manufacturer;
DROP INDEX products_mpn_trgm_idx;
ALTER TABLE products
    DROP COLUMN package_height_mm, DROP COLUMN package_width_mm, DROP COLUMN package_length_mm,
    DROP COLUMN gross_weight_g, DROP COLUMN net_weight_g, DROP COLUMN mpn, DROP COLUMN country_code, DROP COLUMN manufacturer;
