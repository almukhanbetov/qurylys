-- Read-only export of the category tree for extract.py (categories.tsv).
--   psql -X -q -v ON_ERROR_STOP=1 -f export-categories.sql > categories.tsv
BEGIN READ ONLY;
\copy (WITH RECURSIVE t AS (SELECT id,parent_id,slug,name_kk,name_ru,is_active,sort_order,1 depth,name_ru::text path FROM categories WHERE parent_id IS NULL UNION ALL SELECT c.id,c.parent_id,c.slug,c.name_kk,c.name_ru,c.is_active,c.sort_order,t.depth+1,t.path||' > '||c.name_ru FROM categories c JOIN t ON c.parent_id=t.id) SELECT t.id,t.parent_id,t.slug,t.name_ru,t.name_kk,t.is_active,t.depth,NOT EXISTS(SELECT 1 FROM categories x WHERE x.parent_id=t.id) leaf,(SELECT count(*) FROM products p WHERE p.category_id=t.id AND NOT is_demo) real_products,(SELECT count(*) FROM products p WHERE p.category_id=t.id AND is_demo) demo_products,(SELECT count(*) FROM catalog_requests r WHERE r.category_id=t.id) requests,t.path FROM t ORDER BY t.path) TO STDOUT WITH (FORMAT csv, DELIMITER E'\t', HEADER)
COMMIT;
