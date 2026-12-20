-- Reference rows for the SA functional flow (docs/testing/visual.md): one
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
