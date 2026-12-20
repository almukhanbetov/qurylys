-- SA stage 2 (migrations 00021, 00022): data integrity fingerprint, READ ONLY.
--   psql -XAt -F' | ' -v ON_ERROR_STOP=1 -f sa-stage2-integrity.sql > before.txt
--   … migrate …
--   psql -XAt -F' | ' -v ON_ERROR_STOP=1 -f sa-stage2-integrity.sql > after.txt
--   diff before.txt after.txt      # only the «schema version» line may differ
--
-- Prints counts and md5 of the columns that exist before 00021 (schema 20)
-- and stay after 00022, so the output is the same before the migrations,
-- after them and after a rollback, as long as nobody uses the site in
-- between. No row contents, names, contacts or secrets: only numbers and
-- hashes (password hashes enter the md5 as well, so a changed password
-- shows up, but no hash is printed).
-- The application keeps working on the live database: run «before» and
-- «after» right around the deploy and compare the counts; on an isolated
-- copy the whole output must match.
BEGIN READ ONLY;
SELECT 'schema version', COALESCE(max(version_id), 0) FROM goose_db_version WHERE is_applied;

SELECT 'users', count(*), md5(COALESCE(string_agg(concat_ws('|', id, full_name, email, email_verified_at, phone,
    phone_verified_at, password_hash, status, created_at, updated_at), ';' ORDER BY id), '')) FROM users;
SELECT 'users by status: ' || status, count(*) FROM users GROUP BY status ORDER BY 1;
SELECT 'companies', count(*), md5(COALESCE(string_agg(concat_ws('|', id, slug, name, bin, city, is_buyer, is_supplier,
    status, is_demo, legal_form, oked, vat_payer, tax_regime, commercial_name, kato_code, verified_request_id,
    created_at, updated_at), ';' ORDER BY id), '')) FROM companies;
SELECT 'companies by status: ' || status, count(*) FROM companies GROUP BY status ORDER BY 1;
SELECT 'company members', count(*), md5(COALESCE(string_agg(concat_ws('|', company_id, user_id, role, created_at), ';'
    ORDER BY company_id, user_id), '')) FROM company_members;
SELECT 'owners', count(*) FROM company_members WHERE role = 'owner';
SELECT 'companies without an owner (not demo)', count(*) FROM companies c
  WHERE NOT c.is_demo AND NOT EXISTS (SELECT 1 FROM company_members m WHERE m.company_id = c.id AND m.role = 'owner');
SELECT 'company invitations', count(*), md5(COALESCE(string_agg(concat_ws('|', id, company_id, contact_type, contact, status,
    invited_by, expires_at, created_at), ';' ORDER BY id), '')) FROM company_invitations;
SELECT 'platform roles', count(*), md5(COALESCE(string_agg(concat_ws('|', user_id, role, granted_at), ';'
    ORDER BY user_id, role), '')) FROM platform_roles;
SELECT 'platform roles: ' || role, count(*) FROM platform_roles GROUP BY role ORDER BY 1;
SELECT 'platform permissions', count(*), md5(COALESCE(string_agg(concat_ws('|', user_id, permission, granted_at), ';'
    ORDER BY user_id, permission), '')) FROM platform_permissions;
SELECT 'verification requests', count(*), md5(COALESCE(string_agg(concat_ws('|', id, company_id, status, submission_no,
    snapshot, submitted_at, decided_at, updated_at), ';' ORDER BY id), '')) FROM verification_requests;
SELECT 'verification documents', count(*), md5(COALESCE(string_agg(concat_ws('|', id, request_id, kind, sha256, size,
    added_after, removed_after), ';' ORDER BY id), '')) FROM verification_documents;
SELECT 'categories', count(*), md5(COALESCE(string_agg(concat_ws('|', id, parent_id, slug, name_kk, name_ru, sort_order,
    is_active, version), ';' ORDER BY id), '')) FROM categories;
SELECT 'brands', count(*), md5(COALESCE(string_agg(concat_ws('|', id, name, category_id, is_published, version), ';'
    ORDER BY id), '')) FROM brands;
SELECT 'products', count(*), md5(COALESCE(string_agg(concat_ws('|', id, category_id, slug, name_kk, name_ru, brand_id, gtin,
    is_active, is_demo, needs_review, blocked_at, version, updated_at), ';' ORDER BY id), '')) FROM products;
SELECT 'offers', count(*), md5(COALESCE(string_agg(concat_ws('|', id, product_id, supplier_company_id, price_tiyn,
    stock_quantity, owner_state, is_active, is_demo, version, updated_at), ';' ORDER BY id), '')) FROM offers;
SELECT 'public offers', count(*) FROM public_offers;
SELECT 'sessions', count(*) FROM sessions;
SELECT 'audit events', count(*), COALESCE(max(id), 0) FROM audit_events;
COMMIT;
