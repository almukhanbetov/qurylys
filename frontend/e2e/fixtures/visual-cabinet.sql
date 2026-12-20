-- Test data for the cabinet visual tests ONLY (docs/testing/visual.md,
-- «Кабинет поставщика» and «Кабинет SA»). An unverified test supplier with an
-- owner and an employee, one draft offer on the test card and two draft
-- catalogue requests. For the SA cabinet: one test buyer under review (decision
-- 7 of SA stage 3) with a one-page test PDF; its applicant cannot sign in.
-- Nothing here is public: the companies are not verified, the offer is a draft.
-- Everything is marked «ТЕСТ». Never load into production or any shared
-- database: the script refuses to run outside the database qurylys_visual.
--
-- Load after visual-stand.sql and after the two users exist. They are created
-- by the server command with the password on stdin, so no password is stored
-- anywhere; -plain creates them without any platform role:
--   printf '%s' "$VISUAL_PASSWORD" | admin create -plain -contact cabinet-owner@visual.test -name "ТЕСТ Владелец"
--   printf '%s' "$VISUAL_PASSWORD" | admin create -plain -contact cabinet-employee@visual.test -name "ТЕСТ Сотрудник"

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

-- SA stage 3: one request under review, read-only for SA. BIN of zeros is not
-- a real company. The applicant has no password ('!no-login'), like the reviewer.
INSERT INTO users (full_name, email, email_verified_at, password_hash, created_at)
VALUES ('ТЕСТ Заявитель', 'applicant@visual.test', '2026-01-24', '!no-login', '2026-01-24');

INSERT INTO companies (slug, name, bin, city, is_buyer, legal_form, legal_address, actual_address, work_phone,
  representative_name, created_at, updated_at)
VALUES ('test-visual-verification', 'ТОО «ТЕСТ Проверка»', '000000000000', 'Астана', TRUE, 'too',
  'ТЕСТ, ул. 1', 'ТЕСТ, ул. 2', '+77000000000', 'ТЕСТ Директор', '2026-01-24', '2026-01-24');

INSERT INTO company_members (company_id, user_id, role, created_at)
SELECT c.id, u.id, 'owner', '2026-01-24'
FROM companies c, users u WHERE c.slug = 'test-visual-verification' AND u.email = 'applicant@visual.test';

INSERT INTO verification_requests (company_id, created_at)
SELECT id, '2026-01-25' FROM companies WHERE slug = 'test-visual-verification';

INSERT INTO verification_documents (request_id, kind, filename, content_type, size, sha256, data, added_after, created_at)
SELECT r.id, 'registration', 'ТЕСТ справка.pdf', 'application/pdf', octet_length(f.data), sha256(f.data), f.data, 0, '2026-01-25'
FROM verification_requests r JOIN companies c ON c.id = r.company_id,
  (SELECT convert_to(E'%PDF-1.7\n1 0 obj\n<<>>\nendobj\n%%EOF\n', 'UTF8') AS data) f
WHERE c.slug = 'test-visual-verification';

UPDATE verification_requests r SET status = 'in_review', submission_no = 1, submitted_at = '2026-01-25 10:00+05',
  snapshot = jsonb_build_object('name', c.name, 'bin', c.bin, 'city', c.city, 'legal_address', c.legal_address,
    'actual_address', c.actual_address, 'work_phone', c.work_phone, 'representative_name', c.representative_name,
    'is_buyer', TRUE, 'is_supplier', FALSE, 'legal_form', 'too')
FROM companies c WHERE c.id = r.company_id AND c.slug = 'test-visual-verification';

INSERT INTO verification_events (request_id, company_id, submission_no, actor_user_id, actor_name, action, from_status, to_status, created_at)
SELECT r.id, r.company_id, v.n, u.id, u.full_name, v.action, v.from_status, v.to_status, v.at
FROM verification_requests r JOIN companies c ON c.id = r.company_id, users u,
  (VALUES (0, 'created', NULL, 'draft', timestamptz '2026-01-25 09:50+05'),
          (1, 'submitted', 'draft', 'in_review', timestamptz '2026-01-25 10:00+05')) AS v(n, action, from_status, to_status, at)
WHERE c.slug = 'test-visual-verification' AND u.email = 'applicant@visual.test';

COMMIT;
