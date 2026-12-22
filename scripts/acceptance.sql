-- Manual acceptance of the product form (scripts/acceptance.sh): data for the
-- local stand database qurylys_visual ONLY, after the stand users exist. Never
-- for production or a shared database: refused outside qurylys_visual.
-- Everything is marked «ТЕСТ»; GTINs 020… are GS1 restricted-circulation
-- numbers that never belong to a real product. The category names are the
-- ones of the site (docs/plans/product-templates/categories.tsv), loaded by the
-- script before this file.

DO $$
BEGIN
  IF current_database() <> 'qurylys_visual' THEN
    RAISE EXCEPTION 'acceptance.sql runs only in qurylys_visual, not in %', current_database();
  END IF;
  IF (SELECT count(*) FROM users WHERE email IN ('supplier-accept@visual.test', 'buyer-accept@visual.test')) <> 2 THEN
    RAISE EXCEPTION 'create supplier-accept@visual.test and buyer-accept@visual.test first (scripts/acceptance.sh)';
  END IF;
  IF EXISTS (SELECT 1 FROM companies WHERE slug = 'test-accept-supplier') THEN
    RAISE EXCEPTION 'acceptance.sql is already loaded';
  END IF;
END $$;

BEGIN;

-- A verified supplier: only a verified one can publish an offer.
INSERT INTO companies (slug, name, commercial_name, city, is_supplier, legal_form)
VALUES ('test-accept-supplier', 'ТОО «ТЕСТ Поставщик приёмки»', 'ТЕСТ Приёмка', 'Алматы', TRUE, 'too');
INSERT INTO company_members (company_id, user_id, role)
SELECT c.id, u.id, 'owner' FROM companies c, users u
WHERE c.slug = 'test-accept-supplier' AND u.email = 'supplier-accept@visual.test';
-- The only allowed path: draft → in_review → approved, then the company points at it.
INSERT INTO verification_requests (company_id) SELECT id FROM companies WHERE slug = 'test-accept-supplier';
UPDATE verification_requests r SET status = 'in_review', submission_no = 1, submitted_at = now(),
  snapshot = jsonb_build_object('name', c.name, 'city', c.city)
FROM companies c WHERE c.id = r.company_id AND c.slug = 'test-accept-supplier';
UPDATE verification_requests r SET status = 'approved', decided_at = now()
FROM companies c WHERE c.id = r.company_id AND c.slug = 'test-accept-supplier';
UPDATE companies c SET verified_request_id = r.id
FROM verification_requests r WHERE r.company_id = c.id AND c.slug = 'test-accept-supplier';
-- The supplier may pick «ТЕСТ Бренд» (company_brands).
INSERT INTO company_brands (company_id, brand_id, granted_by)
SELECT c.id, b.id, u.id FROM companies c, brands b, users u
WHERE c.slug = 'test-accept-supplier' AND b.name = 'ТЕСТ Бренд' AND u.email = 'reviewer@visual.test';

-- A buyer: looks at the public catalogue signed in.
INSERT INTO companies (slug, name, city, is_buyer, legal_form)
VALUES ('test-accept-buyer', 'ТОО «ТЕСТ Покупатель приёмки»', 'Астана', TRUE, 'too');
INSERT INTO company_members (company_id, user_id, role)
SELECT c.id, u.id, 'owner' FROM companies c, users u
WHERE c.slug = 'test-accept-buyer' AND u.email = 'buyer-accept@visual.test';

-- An old card made before the new form: no characteristics, photos or new
-- fields, with a published offer. It must stay as it is, be shown publicly
-- and accept photos and empty fields being filled in (N3).
INSERT INTO products (category_id, slug, name_kk, name_ru, description_kk, description_ru, unit, brand_id,
  gtin, gtin_source_kind, gtin_source, gtin_confirmed_at, gtin_confirmed_by, needs_review)
SELECT cat.id, 'test-accept-old-cement', 'ТЕСТ ескі карточка: цемент', 'ТЕСТ старая карточка: цемент',
  'Приёмкаға арналған жазба.', 'Запись для приёмки.', 'bag', b.id,
  '02000000000220', 'packaging', 'ТЕСТ', now(), u.id, FALSE
FROM categories cat, brands b, users u
WHERE cat.slug = 'cement' AND b.name = 'ТЕСТ Бренд' AND u.email = 'reviewer@visual.test';
INSERT INTO offers (product_id, supplier_company_id, price_tiyn, stock_quantity, min_order_quantity, city,
  delivery_available, delivery_days_min, delivery_days_max, is_active, owner_state, seller_sku, vat_status)
SELECT p.id, c.id, 320000, 500, 1, 'Алматы', TRUE, 1, 3, FALSE, 'published', 'ACCEPT-OLD-1', 'with_vat'
FROM products p, companies c
WHERE p.slug = 'test-accept-old-cement' AND c.slug = 'test-accept-supplier';

COMMIT;
