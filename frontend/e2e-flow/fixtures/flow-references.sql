-- Reference rows for the functional flows (docs/testing/visual.md): one
-- ОКЭД and one tax regime, so the company form can be filled. Only for the
-- local stand database qurylys_visual, after the visual runs; the script
-- refuses any other database. Load it again harmlessly: rows are kept.
DO $$
BEGIN
  IF current_database() <> 'qurylys_visual' THEN
    RAISE EXCEPTION 'flow-references.sql runs only in qurylys_visual, not in %', current_database();
  END IF;
END $$;

INSERT INTO oked_codes (code, name_kk, name_ru) VALUES ('99.99.1', 'ТЕСТ ЭҚЖЖ', 'ТЕСТ ОКЭД') ON CONFLICT DO NOTHING;
INSERT INTO tax_regimes (code, name_kk, name_ru) VALUES ('test_regime', 'ТЕСТ режим', 'ТЕСТ режим') ON CONFLICT DO NOTHING;

-- The product form flow (product-form.spec.ts): pilot categories the demo seed
-- does not have, with the names and parents they have on the site, and the
-- moderator's permission for the test SA.
INSERT INTO categories (slug, name_kk, name_ru) VALUES
  ('flow-tools', 'Құралдар', 'Инструменты'), ('flow-materials', 'Құрылыс материалдары', 'Строительные материалы')
ON CONFLICT (slug) DO NOTHING;
INSERT INTO categories (slug, parent_id, name_kk, name_ru)
SELECT v.slug, p.id, v.kk, v.ru FROM (VALUES
  ('drill-bits', 'flow-tools', 'Бұрғы ұштары', 'Свёрла и буры'),
  ('screwdrivers', 'flow-tools', 'Сомын бұрағыштар', 'Шуруповёрты'),
  ('mounting-foams', 'flow-materials', 'Монтаж көбіктері', 'Монтажные пены'),
  ('construction-sand', 'flow-materials', 'Құрылыс құмы', 'Строительный песок'),
  ('ceramic-tiles', 'flow-materials', 'Керамикалық тақташалар', 'Керамическая плитка'),
  ('cables-wires', 'flow-materials', 'Кабельдер және сымдар', 'Кабели и провода')
) AS v(slug, parent, kk, ru) JOIN categories p ON p.slug = v.parent
ON CONFLICT (slug) DO NOTHING;
INSERT INTO platform_permissions (user_id, permission)
SELECT id, 'catalog.moderate' FROM users WHERE email = 'sa-test@visual.test' ON CONFLICT DO NOTHING;

-- A moderator with the MRX role (product-form.spec.ts). The password is the one of the other stand users.
INSERT INTO users (full_name, email, email_verified_at, password_hash)
SELECT 'ТЕСТ Модератор MRX', 'mrx-test@visual.test', now(), password_hash FROM users WHERE email = 'cabinet-owner@visual.test'
ON CONFLICT DO NOTHING;
INSERT INTO platform_roles (user_id, role) SELECT id, 'mrx' FROM users WHERE email = 'mrx-test@visual.test' ON CONFLICT DO NOTHING;
INSERT INTO platform_permissions (user_id, permission)
SELECT id, 'catalog.moderate' FROM users WHERE email = 'mrx-test@visual.test' ON CONFLICT DO NOTHING;
