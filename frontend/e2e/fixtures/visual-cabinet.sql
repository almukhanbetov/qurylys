-- Test data for the supplier-cabinet visual tests ONLY (docs/testing/visual.md,
-- «Кабинет поставщика»). An unverified test supplier with an owner and an
-- employee, one draft offer on the test card and two draft catalogue requests.
-- Nothing here is public: the company is not verified, the offer is a draft.
-- Everything is marked «ТЕСТ». Never load into production or any shared
-- database: the script refuses to run outside the database qurylys_visual.
--
-- Load after visual-stand.sql and after the two users exist. They are created
-- by the server command with the password on stdin, so no password is stored
-- anywhere; the administrator role is removed right after:
--   printf '%s' "$VISUAL_PASSWORD" | admin create -contact cabinet-owner@visual.test -name "ТЕСТ Владелец"
--   printf '%s' "$VISUAL_PASSWORD" | admin create -contact cabinet-employee@visual.test -name "ТЕСТ Сотрудник"
--   admin revoke -contact cabinet-owner@visual.test
--   admin revoke -contact cabinet-employee@visual.test

DO $$
BEGIN
  IF current_database() <> 'qurylys_visual' THEN
    RAISE EXCEPTION 'visual-cabinet.sql runs only in qurylys_visual, not in %', current_database();
  END IF;
  IF EXISTS (SELECT 1 FROM companies WHERE slug = 'test-visual-cabinet') THEN
    RAISE EXCEPTION 'visual-cabinet.sql is already loaded';
  END IF;
  IF (SELECT count(*) FROM users WHERE email IN ('cabinet-owner@visual.test', 'cabinet-employee@visual.test')) <> 2 THEN
    RAISE EXCEPTION 'create cabinet-owner@visual.test and cabinet-employee@visual.test first (see the header)';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM products WHERE slug = 'test-visual-drywall') THEN
    RAISE EXCEPTION 'load visual-stand.sql first';
  END IF;
END $$;

BEGIN;

INSERT INTO companies (slug, name, city, is_supplier, legal_form, created_at)
VALUES ('test-visual-cabinet', 'ТЕСТ Кабинет', 'Алматы', TRUE, 'too', '2026-01-20');

INSERT INTO company_members (company_id, user_id, role, created_at)
SELECT c.id, u.id, CASE u.email WHEN 'cabinet-owner@visual.test' THEN 'owner' ELSE 'employee' END, '2026-01-20'
FROM companies c, users u
WHERE c.slug = 'test-visual-cabinet' AND u.email IN ('cabinet-owner@visual.test', 'cabinet-employee@visual.test');

-- A draft with zero stock: the dashboard counts it as a draft and as out of stock.
INSERT INTO offers (product_id, supplier_company_id, price_tiyn, stock_quantity, min_order_quantity, city,
  is_active, owner_state, seller_sku, created_at, updated_at)
SELECT p.id, c.id, 350000, 0, 1, 'Алматы', FALSE, 'draft', 'TEST-CAB-1', '2026-01-21', '2026-01-21'
FROM products p, companies c
WHERE p.slug = 'test-visual-drywall' AND c.slug = 'test-visual-cabinet';

INSERT INTO catalog_requests (company_id, author_user_id, name_kk, name_ru, unit, created_at, updated_at)
SELECT c.id, u.id, v.name, v.name, 'piece', v.at, v.at
FROM companies c, users u,
  (VALUES ('ТЕСТ цемент М500', timestamptz '2026-01-22'), ('ТЕСТ шпаклёвка', timestamptz '2026-01-23')) AS v(name, at)
WHERE c.slug = 'test-visual-cabinet' AND u.email = 'cabinet-owner@visual.test';

COMMIT;
