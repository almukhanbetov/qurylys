-- +goose Up
-- Brand details for «Администрирование → Бренды» (task 11.12.2026, decision A9).
-- Additive only: ids, names, versions and card links of existing brands stay as
-- they are; every new column has a default, so the previous release (which only
-- inserts and renames brands) keeps working with this schema.

ALTER TABLE brands
    -- Main catalogue category of the brand: a hint for administrators. Deleting
    -- the category clears it; it never blocks category administration.
    ADD COLUMN category_id          BIGINT REFERENCES categories (id) ON DELETE SET NULL,
    ADD COLUMN country              TEXT    NOT NULL DEFAULT '',
    ADD COLUMN official_distributor TEXT    NOT NULL DEFAULT '',
    -- Other spellings, for administrators only: never used to match or merge
    -- brand texts (A3).
    ADD COLUMN aliases              TEXT[]  NOT NULL DEFAULT '{}',
    ADD COLUMN certificates         TEXT[]  NOT NULL DEFAULT '{}',
    -- FALSE hides the brand from public pages even when public cards use it.
    -- TRUE keeps the rule A8: shown only with at least one public card.
    ADD COLUMN is_published         BOOLEAN NOT NULL DEFAULT TRUE,
    -- SHA-256 (hex) of the current logo; changing it bumps the brand version.
    ADD COLUMN logo_sha256          TEXT,
    ADD CONSTRAINT brands_country_valid CHECK (char_length(country) <= 100 AND country = btrim(country)),
    ADD CONSTRAINT brands_distributor_valid CHECK (char_length(official_distributor) <= 200
        AND official_distributor = btrim(official_distributor)),
    ADD CONSTRAINT brands_aliases_valid CHECK (cardinality(aliases) <= 30 AND array_position(aliases, NULL) IS NULL),
    ADD CONSTRAINT brands_certificates_valid CHECK (cardinality(certificates) <= 30
        AND array_position(certificates, NULL) IS NULL),
    ADD CONSTRAINT brands_logo_sha_valid CHECK (logo_sha256 IS NULL OR logo_sha256 ~ '^[0-9a-f]{64}$');

CREATE INDEX brands_category_idx ON brands (category_id) WHERE category_id IS NOT NULL;

-- One logo per brand, stored like verification documents: in PostgreSQL, so it
-- is part of every pg_dump. The type is decided on the server by content.
CREATE TABLE brand_logos (
    brand_id     BIGINT      PRIMARY KEY REFERENCES brands (id) ON DELETE CASCADE,
    content_type TEXT        NOT NULL,
    size         INTEGER     NOT NULL,
    sha256       TEXT        NOT NULL,
    data         BYTEA       NOT NULL,
    uploaded_by  BIGINT      REFERENCES users (id) ON DELETE SET NULL,
    uploaded_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT brand_logos_type_valid CHECK (content_type IN ('image/jpeg', 'image/png', 'image/webp')),
    CONSTRAINT brand_logos_size_valid CHECK (size = octet_length(data) AND size BETWEEN 1 AND 3145728),
    CONSTRAINT brand_logos_sha_valid CHECK (sha256 ~ '^[0-9a-f]{64}$')
);

-- +goose Down
DROP TABLE IF EXISTS brand_logos;
DROP INDEX IF EXISTS brands_category_idx;
ALTER TABLE brands
    DROP CONSTRAINT IF EXISTS brands_logo_sha_valid,
    DROP CONSTRAINT IF EXISTS brands_certificates_valid,
    DROP CONSTRAINT IF EXISTS brands_aliases_valid,
    DROP CONSTRAINT IF EXISTS brands_distributor_valid,
    DROP CONSTRAINT IF EXISTS brands_country_valid,
    DROP COLUMN IF EXISTS logo_sha256,
    DROP COLUMN IF EXISTS is_published,
    DROP COLUMN IF EXISTS certificates,
    DROP COLUMN IF EXISTS aliases,
    DROP COLUMN IF EXISTS official_distributor,
    DROP COLUMN IF EXISTS country,
    DROP COLUMN IF EXISTS category_id;
