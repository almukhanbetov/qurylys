-- Step 3.4 pre-deploy check on the LIVE database (read only, aggregates only).
--   psql -XAt -F' | ' -v ON_ERROR_STOP=1 -f stage-3.4-precheck.sql
-- Prints numbers only: no names, contacts, prices or other row contents.
BEGIN READ ONLY;
SELECT 'database size', pg_size_pretty(pg_database_size(current_database()));
SELECT 'schema version', COALESCE(max(version_id), 0) FROM goose_db_version WHERE is_applied;
SELECT 'real offers: ' || owner_state, count(*) FROM offers WHERE NOT is_demo GROUP BY owner_state ORDER BY 1;
-- Exactly the condition of the public_offers view (migration 00013).
SELECT 'WILL BE PUBLIC right after the deploy', count(*)
FROM offers o
JOIN companies c ON c.id = o.supplier_company_id
JOIN products p ON p.id = o.product_id
JOIN categories cat ON cat.id = p.category_id
WHERE NOT o.is_demo AND o.owner_state = 'published'
  AND o.price_tiyn IS NOT NULL AND o.seller_sku IS NOT NULL AND o.vat_status IS NOT NULL
  AND c.status = 'active' AND c.is_supplier AND c.verified_request_id IS NOT NULL AND NOT c.is_demo
  AND p.is_active AND p.blocked_at IS NULL AND NOT p.is_demo AND NOT p.needs_review AND p.gtin IS NOT NULL
  AND cat.is_active;
-- Published by the owner but not shown, by the first unmet condition.
SELECT 'published, not public: ' || CASE
    WHEN c.status <> 'active' THEN 'company suspended'
    WHEN NOT c.is_supplier THEN 'not a supplier'
    WHEN c.verified_request_id IS NULL THEN 'company not verified'
    WHEN p.blocked_at IS NOT NULL THEN 'card blocked'
    WHEN NOT (p.is_active AND cat.is_active) THEN 'card inactive'
    WHEN p.needs_review OR p.gtin IS NULL THEN 'card not reviewed / no GTIN'
    ELSE 'other' END, count(*)
FROM offers o
JOIN companies c ON c.id = o.supplier_company_id
JOIN products p ON p.id = o.product_id
JOIN categories cat ON cat.id = p.category_id
WHERE NOT o.is_demo AND o.owner_state = 'published'
  AND NOT (c.status = 'active' AND c.is_supplier AND c.verified_request_id IS NOT NULL AND NOT c.is_demo
    AND p.is_active AND p.blocked_at IS NULL AND NOT p.is_demo AND NOT p.needs_review AND p.gtin IS NOT NULL AND cat.is_active)
GROUP BY 1 ORDER BY 1;
SELECT 'verified buyer companies (will see wholesale)', count(*) FROM companies
WHERE status = 'active' AND is_buyer AND verified_request_id IS NOT NULL AND NOT is_demo;
SELECT 'demo offers (shown apart as demo)', count(*) FROM offers WHERE is_demo AND is_active;
ROLLBACK;
