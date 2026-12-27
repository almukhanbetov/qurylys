-- Synthetic catalogue for the load check (scripts/perf.sh load N): database
-- qurylys_perf ONLY, refused anywhere else. Everything is marked «ПЕРФ».
-- Reproducible: setseed. psql variable n — the number of cards.
--
-- Shape, close to a real B2B catalogue:
--   * cards spread over the leaf categories with an active template by Zipf
--     (rank^-1): the largest category gets ~16 %, the tail a few hundred;
--   * every required characteristic filled, an optional one in 70 % of cards;
--     numbers take ~30 typical values of the attribute range, lists favour
--     the first options (popular values), multi_enum 1–3 options;
--   * 40 % of cards have 1–3 published offers of 20 verified suppliers,
--     one in ten offers out of stock.

DO $$
BEGIN
  IF current_database() <> 'qurylys_perf' THEN
    RAISE EXCEPTION 'synth.sql runs only in qurylys_perf, not in %', current_database();
  END IF;
END $$;

SELECT setseed(0.42);

BEGIN;

-- Verified suppliers by the only allowed path (as scripts/acceptance.sql).
INSERT INTO companies (slug, name, commercial_name, city, is_supplier, legal_form)
SELECT 'perf-supplier-' || i, 'ТОО «ПЕРФ Поставщик ' || i || '»', 'ПЕРФ ' || i, 'Алматы', TRUE, 'too'
FROM generate_series(1, 20) i;
INSERT INTO verification_requests (company_id) SELECT id FROM companies WHERE slug LIKE 'perf-supplier-%';
UPDATE verification_requests r SET status = 'in_review', submission_no = 1, submitted_at = now(),
  snapshot = jsonb_build_object('name', c.name, 'city', c.city)
FROM companies c WHERE c.id = r.company_id AND c.slug LIKE 'perf-supplier-%';
UPDATE verification_requests r SET status = 'approved', decided_at = now()
FROM companies c WHERE c.id = r.company_id AND c.slug LIKE 'perf-supplier-%';
UPDATE companies c SET verified_request_id = r.id
FROM verification_requests r WHERE r.company_id = c.id AND c.slug LIKE 'perf-supplier-%';

-- Leaf categories with an active template, ranked in a fixed random order;
-- [lo, hi) is the share of the category on the 0..1 line.
CREATE TEMP TABLE perf_cats AS
WITH c AS (
  SELECT cat.id, cat.name_ru, cat.name_kk, tv.id AS version_id, tv.units[1] AS unit,
    row_number() OVER (ORDER BY md5(cat.slug)) AS rank
  FROM categories cat
  JOIN category_templates ct ON ct.category_id = cat.id
  JOIN attribute_template_versions tv ON tv.template_id = ct.template_id AND tv.status = 'active'
  WHERE cat.is_active AND NOT EXISTS (SELECT 1 FROM categories ch WHERE ch.parent_id = cat.id)
), w AS (SELECT *, 1.0 / rank AS w FROM c)
SELECT id, name_ru, name_kk, version_id, unit, rank,
  (sum(w) OVER (ORDER BY rank) - w) / sum(w) OVER () AS lo,
  sum(w) OVER (ORDER BY rank) / sum(w) OVER () AS hi
FROM w;

CREATE TEMP TABLE perf_words (i int, ru text, kk text);
INSERT INTO perf_words VALUES
  (0, 'профессиональный', 'кәсіби'), (1, 'усиленный', 'күшейтілген'), (2, 'универсальный', 'әмбебап'),
  (3, 'строительный', 'құрылыс'), (4, 'морозостойкий', 'аязға төзімді'), (5, 'облегчённый', 'жеңілдетілген'),
  (6, 'влагостойкий', 'ылғалға төзімді'), (7, 'промышленный', 'өнеркәсіптік'), (8, 'экономичный', 'үнемді'),
  (9, 'премиальный', 'премиум');

INSERT INTO products (category_id, slug, name_kk, name_ru, description_kk, description_ru, unit, brand,
  needs_review, no_gtin_reason, no_gtin_confirmed_at, no_gtin_confirmed_by, template_version_id,
  manufacturer, mpn, created_at)
SELECT c.id, 'perf-' || g.i,
  'ПЕРФ ' || c.name_kk || ' ' || w.kk || ' ' || g.i,
  'ПЕРФ ' || c.name_ru || ' ' || w.ru || ' ' || g.i,
  'Синтетикалық карточка.', 'Синтетическая карточка.', COALESCE(c.unit, 'piece'),
  'ПЕРФ-Бренд ' || (1 + floor(200 * random() ^ 2))::int,
  FALSE, 'ПЕРФ синтетика', now(), 0, c.version_id,
  'ПЕРФ Завод ' || (1 + floor(50 * random()))::int, 'PF-' || to_hex(g.i::bigint * 7919),
  now() - (random() * interval '730 days')
FROM (SELECT i, random() AS r FROM generate_series(1, :n) i) g
JOIN perf_cats c ON g.r >= c.lo AND g.r < c.hi
JOIN perf_words w ON w.i = g.i % 10;

-- Options of every list attribute in template order.
CREATE TEMP TABLE perf_opts AS
SELECT attribute_id, array_agg(id ORDER BY position) AS ids, array_agg(code ORDER BY position) AS codes, count(*)::int AS n
FROM attribute_options WHERE is_active GROUP BY attribute_id;

-- Which characteristics each card has, with random numbers per row.
CREATE TEMP TABLE perf_fill AS
SELECT p.id AS product_id, a.id AS attribute_id, a.value_type, a.min_value, a.max_value, u.to_base,
  random() AS r, random() AS r2, random() AS r3
FROM products p
JOIN template_attributes ta ON ta.version_id = p.template_version_id
JOIN attributes a ON a.id = ta.attribute_id
LEFT JOIN measure_units u ON u.code = a.unit_code
WHERE p.slug LIKE 'perf-%' AND (ta.required OR random() < 0.7);

-- Numbers: one of 31 typical values of the range (the start of a range is denser).
INSERT INTO product_attribute_values (product_id, attribute_id, value, value_number, value_base)
SELECT product_id, attribute_id, x::text, x, x * to_base
FROM (
  SELECT f.*, CASE WHEN value_type = 'integer'
      THEN round(lo + (hi - lo) * ((floor(r * 31) / 30) ^ 2)::numeric)
      ELSE trim_scale(round(lo + (hi - lo) * ((floor(r * 31) / 30) ^ 2)::numeric, 1)) END AS x
  FROM (SELECT *, COALESCE(min_value, 1) AS lo, COALESCE(max_value, GREATEST(COALESCE(min_value, 1) * 10, 1000)) AS hi FROM perf_fill) f
  WHERE value_type IN ('integer', 'number')
) v;

INSERT INTO product_attribute_values (product_id, attribute_id, value)
SELECT product_id, attribute_id, CASE value_type
    WHEN 'boolean' THEN CASE WHEN r < 0.6 THEN 'true' ELSE 'false' END
    WHEN 'text' THEN 'ПЕРФ ' || (ARRAY['серия А', 'серия Б', 'классик', 'стандарт', 'профи', 'эконом', 'лайт', 'макс'])[1 + floor(r * 8)::int]
    ELSE (ARRAY['1×1.5', '2×1.5', '3×1.5', '2×2.5', '3×2.5', '3×4', '4×6', '5×10'])[1 + floor(r * 8)::int]
  END
FROM perf_fill WHERE value_type IN ('boolean', 'text', 'groups');

-- Lists: the first pick favours the first options (r^2); a multi_enum card
-- adds up to two more different options.
CREATE TEMP TABLE perf_pick AS
SELECT f.product_id, f.attribute_id, o.ids, o.codes,
  ARRAY(SELECT DISTINCT k FROM unnest(CASE WHEN f.value_type = 'enum'
      THEN ARRAY[1 + floor(o.n * f.r ^ 2)::int]
      ELSE ARRAY[1 + floor(o.n * f.r ^ 2)::int,
        CASE WHEN f.r2 < 0.5 THEN 1 + floor(o.n * f.r2 * 2)::int END,
        CASE WHEN f.r3 < 0.2 THEN 1 + floor(o.n * f.r3 * 5)::int END] END) k
    WHERE k IS NOT NULL ORDER BY k) AS ks
FROM perf_fill f JOIN perf_opts o ON o.attribute_id = f.attribute_id
WHERE f.value_type IN ('enum', 'multi_enum');

INSERT INTO product_attribute_values (product_id, attribute_id, value)
SELECT product_id, attribute_id, array_to_string(ARRAY(SELECT codes[k] FROM unnest(ks) k ORDER BY k), ',') FROM perf_pick;
INSERT INTO product_attribute_options (product_id, attribute_id, option_id)
SELECT product_id, attribute_id, ids[k] FROM perf_pick, unnest(ks) k;

-- Offers: published, of verified suppliers, retail in stock for 9 of 10.
CREATE TEMP TABLE perf_sup AS
SELECT row_number() OVER (ORDER BY id) - 1 AS k, id FROM companies WHERE slug LIKE 'perf-supplier-%';
INSERT INTO offers (product_id, supplier_company_id, price_tiyn, stock_quantity, min_order_quantity, city,
  delivery_available, is_active, owner_state, seller_sku, vat_status)
SELECT p.id, s.id, (1000 + floor(random() * 5000000))::bigint * 10,
  CASE WHEN random() < 0.1 THEN 0 ELSE 1 + floor(random() * 1000) END, 1, 'Алматы',
  TRUE, FALSE, 'published', 'PF-' || p.id || '-' || j, 'with_vat'
FROM (SELECT id, 1 + floor(random() * 3)::int AS m, floor(random() * 20)::int AS s0 FROM products
      WHERE slug LIKE 'perf-%' AND random() < 0.4) p
CROSS JOIN LATERAL generate_series(1, p.m) j
JOIN perf_sup s ON s.k = (p.s0 + j) % 20;

COMMIT;

VACUUM ANALYZE;

SELECT 'cards' AS what, count(*) FROM products WHERE slug LIKE 'perf-%'
UNION ALL SELECT 'values', count(*) FROM product_attribute_values
UNION ALL SELECT 'options', count(*) FROM product_attribute_options
UNION ALL SELECT 'offers', count(*) FROM offers WHERE seller_sku LIKE 'PF-%'
UNION ALL SELECT 'public offers', count(*) FROM public_offers;
