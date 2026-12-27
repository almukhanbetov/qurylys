-- +goose Up
-- Catalogue search (Catalog 2.0, stage 7; docs/plans/catalog-2.0/performance.md):
-- trigram indexes for the parts of products.buildWhere that had none, so each
-- part of the search is its own indexed set of cards instead of a check of
-- every card. Additive: only indexes, no data changes.
CREATE INDEX product_attribute_values_value_trgm_idx ON product_attribute_values USING gin (value gin_trgm_ops);
CREATE INDEX offers_seller_sku_trgm_idx ON offers USING gin (seller_sku gin_trgm_ops);
CREATE INDEX products_catalog_no_trgm_idx ON products USING gin (catalog_no gin_trgm_ops);

-- +goose Down
DROP INDEX products_catalog_no_trgm_idx;
DROP INDEX offers_seller_sku_trgm_idx;
DROP INDEX product_attribute_values_value_trgm_idx;
