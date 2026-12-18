-- Test data for the visual-test stand ONLY (docs/testing/visual.md): one
-- verified supplier, one published brand and one published offer, so the
-- supplier and brand pages have something to show. Everything is marked
-- «ТЕСТ». Never load into production or any shared database: the script
-- refuses to run outside the database qurylys_visual.
-- Load once into a fresh database, after `migrate up` and `seed`.

DO $$
BEGIN
  IF current_database() <> 'qurylys_visual' THEN
    RAISE EXCEPTION 'visual-stand.sql runs only in qurylys_visual, not in %', current_database();
  END IF;
  IF EXISTS (SELECT 1 FROM companies WHERE slug = 'test-visual-supplier') THEN
    RAISE EXCEPTION 'visual-stand.sql is already loaded';
  END IF;
END $$;

BEGIN;

-- Fixed dates keep the snapshots stable: nothing here is «new».
INSERT INTO users (full_name, email, email_verified_at, password_hash, created_at)
VALUES ('ТЕСТ Проверяющий', 'reviewer@visual.test', '2026-01-10', '!no-login', '2026-01-10');

INSERT INTO brands (name, country, official_distributor, is_published, created_at)
VALUES ('ТЕСТ Бренд', 'Қазақстан', 'ТЕСТ Дистрибьютор', TRUE, '2026-01-10');

INSERT INTO companies (slug, name, commercial_name, city, is_supplier, legal_form, created_at)
VALUES ('test-visual-supplier', 'ТОО «ТЕСТ Поставщик»', 'ТЕСТ Құрылыс', 'Алматы', TRUE, 'too', '2026-01-10');

-- The only allowed path: draft → in_review → approved, then the company points at it.
INSERT INTO verification_requests (company_id, created_at)
SELECT id, '2026-01-12' FROM companies WHERE slug = 'test-visual-supplier';
UPDATE verification_requests r SET status = 'in_review', submission_no = 1, submitted_at = '2026-01-12',
  snapshot = jsonb_build_object('name', c.name, 'city', c.city)
FROM companies c WHERE c.id = r.company_id AND c.slug = 'test-visual-supplier';
UPDATE verification_requests r SET status = 'approved', decided_at = '2026-01-15'
FROM companies c WHERE c.id = r.company_id AND c.slug = 'test-visual-supplier';
UPDATE companies c SET verified_request_id = r.id
FROM verification_requests r WHERE r.company_id = c.id AND c.slug = 'test-visual-supplier';

INSERT INTO company_brands (company_id, brand_id, granted_by, granted_at)
SELECT c.id, b.id, u.id, '2026-01-15'
FROM companies c, brands b, users u
WHERE c.slug = 'test-visual-supplier' AND b.name = 'ТЕСТ Бренд' AND u.email = 'reviewer@visual.test';

-- 020… is a GS1 restricted-circulation number: it never belongs to a real product.
INSERT INTO products (category_id, slug, name_kk, name_ru, description_kk, description_ru, unit, brand_id,
  gtin, gtin_source_kind, gtin_source, gtin_confirmed_at, gtin_confirmed_by, needs_review, created_at)
SELECT cat.id, 'test-visual-drywall', 'ТЕСТ гипсокартон 12,5 мм', 'ТЕСТ гипсокартон 12,5 мм',
  'Визуалды тестке арналған жазба.', 'Запись для визуального теста.', 'piece', b.id,
  '02000000000015', 'packaging', 'ТЕСТ', '2026-01-15', u.id, FALSE, '2026-01-15'
FROM categories cat, brands b, users u
WHERE cat.slug = 'drywall' AND b.name = 'ТЕСТ Бренд' AND u.email = 'reviewer@visual.test';

INSERT INTO offers (product_id, supplier_company_id, price_tiyn, stock_quantity, min_order_quantity, city,
  delivery_available, delivery_days_min, delivery_days_max, is_active, owner_state, seller_sku, vat_status,
  created_at, updated_at)
SELECT p.id, c.id, 259000, 120, 1, 'Алматы', TRUE, 1, 3, FALSE, 'published', 'TEST-001', 'with_vat',
  '2026-01-15', '2026-01-15'
FROM products p, companies c
WHERE p.slug = 'test-visual-drywall' AND c.slug = 'test-visual-supplier';

COMMIT;
