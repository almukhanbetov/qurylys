-- +goose Up
-- Brands a supplier may choose (task 12.12.2026, docs/registration/company-brands.md).
-- A reviewer (MRX) allows brands from the directory while processing the
-- company's verification request. Additive only: existing requests and cards
-- keep their brand texts and links; the public visibility of a brand does not
-- depend on these rows.
CREATE TABLE company_brands (
    company_id BIGINT      NOT NULL REFERENCES companies (id) ON DELETE CASCADE,
    -- A brand with permissions is in use and is not deleted (brands.remove).
    brand_id   BIGINT      NOT NULL REFERENCES brands (id) ON DELETE RESTRICT,
    -- No foreign key: the record outlives the account, as products.blocked_by.
    granted_by BIGINT      NOT NULL,
    granted_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    PRIMARY KEY (company_id, brand_id)
);
CREATE INDEX company_brands_brand_idx ON company_brands (brand_id);

-- The brand a supplier chose from its permitted brands. NULL for requests made
-- before (their text stays as it was) and for requests without a brand.
ALTER TABLE catalog_requests ADD COLUMN brand_id BIGINT REFERENCES brands (id) ON DELETE RESTRICT;
CREATE INDEX catalog_requests_brand_idx ON catalog_requests (brand_id) WHERE brand_id IS NOT NULL;

-- +goose Down
DROP INDEX IF EXISTS catalog_requests_brand_idx;
ALTER TABLE catalog_requests DROP COLUMN IF EXISTS brand_id;
DROP TABLE IF EXISTS company_brands;
