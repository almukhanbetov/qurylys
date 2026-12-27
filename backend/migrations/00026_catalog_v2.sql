-- +goose Up
-- Catalog 2.0, stage 1 (docs/plans/catalog-2.0/README.md, section 3): units of
-- measure with a conversion to the base unit of their quantity, the list type
-- with several values (multi_enum), a length limit for text and the chosen
-- options of a card as rows. Additive: no existing row is changed except the
-- new columns, which are filled from what is already stored.

-- Units of measure of characteristics (not the units of sale of products.unit).
-- Reference data: it changes only with a migration, like system_roles.
CREATE TABLE measure_units (
    code       TEXT    PRIMARY KEY,
    quantity   TEXT    NOT NULL, -- values of one quantity are compared in its base unit
    symbol_kk  TEXT    NOT NULL,
    symbol_ru  TEXT    NOT NULL,
    to_base    NUMERIC NOT NULL, -- value in the base unit = value × to_base
    is_base    BOOLEAN NOT NULL DEFAULT FALSE,
    CONSTRAINT measure_units_code_valid CHECK (code ~ '^[a-z][a-z0-9_]{0,19}$'),
    CONSTRAINT measure_units_quantity_valid CHECK (quantity ~ '^[a-z][a-z_]{0,39}$'),
    CONSTRAINT measure_units_symbols_valid CHECK (btrim(symbol_kk) <> '' AND btrim(symbol_ru) <> ''
        AND char_length(symbol_kk) <= 20 AND char_length(symbol_ru) <= 20),
    CONSTRAINT measure_units_factor_valid CHECK (to_base > 0 AND (NOT is_base OR to_base = 1)),
    CONSTRAINT measure_units_symbol_key UNIQUE (symbol_ru)
);
CREATE UNIQUE INDEX measure_units_one_base ON measure_units (quantity) WHERE is_base;

INSERT INTO measure_units (code, quantity, symbol_kk, symbol_ru, to_base, is_base) VALUES
    ('um', 'length', 'мкм', 'мкм', 0.000001, FALSE),
    ('mm', 'length', 'мм', 'мм', 0.001, FALSE),
    ('cm', 'length', 'см', 'см', 0.01, FALSE),
    ('m', 'length', 'м', 'м', 1, TRUE),
    ('mm2', 'area', 'мм²', 'мм²', 0.000001, FALSE),
    ('cm2', 'area', 'см²', 'см²', 0.0001, FALSE),
    ('m2', 'area', 'м²', 'м²', 1, TRUE),
    ('ml', 'volume', 'мл', 'мл', 0.000001, FALSE),
    ('l', 'volume', 'л', 'л', 0.001, FALSE),
    ('m3', 'volume', 'м³', 'м³', 1, TRUE),
    ('g', 'mass', 'г', 'г', 0.001, FALSE),
    ('kg', 'mass', 'кг', 'кг', 1, TRUE),
    ('w', 'power', 'Вт', 'Вт', 1, TRUE),
    ('kw', 'power', 'кВт', 'кВт', 1000, FALSE),
    ('va', 'apparent_power', 'ВА', 'ВА', 1, TRUE),
    ('v', 'voltage', 'В', 'В', 1, TRUE),
    ('ma', 'current', 'мА', 'мА', 0.001, FALSE),
    ('a', 'current', 'А', 'А', 1, TRUE),
    ('ah', 'charge', 'А·сағ', 'А·ч', 1, TRUE),
    ('j', 'energy', 'Дж', 'Дж', 1, TRUE),
    ('nm', 'torque', 'Н·м', 'Н·м', 1, TRUE),
    ('pa', 'pressure', 'Па', 'Па', 1, TRUE),
    ('bar', 'pressure', 'бар', 'бар', 100000, FALSE),
    ('c', 'temperature', '°C', '°C', 1, TRUE),
    ('k', 'color_temperature', 'К', 'К', 1, TRUE),
    ('deg', 'angle', '°', '°', 1, TRUE),
    ('s', 'time', 'с', 'с', 1, TRUE),
    ('min', 'time', 'мин', 'мин', 60, FALSE),
    ('h', 'time', 'сағ', 'ч', 3600, FALSE),
    ('month', 'months', 'ай', 'мес.', 1, TRUE),
    ('percent', 'ratio', '%', '%', 1, TRUE),
    ('db', 'sound_level', 'дБ', 'дБ', 1, TRUE),
    ('lm', 'luminous_flux', 'лм', 'лм', 1, TRUE),
    ('l_h', 'flow', 'л/сағ', 'л/ч', 0.001, FALSE),
    ('l_min', 'flow', 'л/мин', 'л/мин', 0.06, FALSE),
    ('m3_h', 'flow', 'м³/сағ', 'м³/ч', 1, TRUE),
    ('kg_h', 'mass_flow', 'кг/сағ', 'кг/ч', 1, TRUE),
    ('m2_h', 'area_rate', 'м²/сағ', 'м²/ч', 1, TRUE),
    ('m_min', 'linear_speed', 'м/мин', 'м/мин', 1, TRUE),
    ('rpm', 'rotation_speed', 'айн/мин', 'об/мин', 1, TRUE),
    ('strokes_min', 'stroke_rate', 'жүріс/мин', 'ход/мин', 1, TRUE),
    ('impacts_min', 'impact_rate', 'соққы/мин', 'уд/мин', 1, TRUE),
    ('osc_min', 'oscillation_rate', 'тербеліс/мин', 'кол/мин', 1, TRUE),
    ('g_m2', 'surface_density', 'г/м²', 'г/м²', 0.001, FALSE),
    ('kg_m2', 'surface_density', 'кг/м²', 'кг/м²', 1, TRUE),
    ('l_m2', 'volume_per_area', 'л/м²', 'л/м²', 1, TRUE),
    ('kg_m3', 'density', 'кг/м³', 'кг/м³', 1, TRUE),
    ('kg_m', 'linear_density', 'кг/м', 'кг/м', 1, TRUE),
    ('kn_m', 'load_per_length', 'кН/м', 'кН/м', 1, TRUE),
    ('w_mk', 'thermal_conductivity', 'Вт/(м·К)', 'Вт/(м·К)', 1, TRUE),
    ('mm_m', 'slope', 'мм/м', 'мм/м', 1, TRUE),
    ('pcs', 'count', 'дана', 'шт.', 1, TRUE),
    ('times', 'magnification', '×', '×', 1, TRUE);

ALTER TABLE attributes
    ADD COLUMN unit_code  TEXT REFERENCES measure_units (code) ON DELETE RESTRICT,
    ADD COLUMN max_length INTEGER, -- NULL: the common limit of 200 characters
    DROP CONSTRAINT attributes_type_valid,
    ADD CONSTRAINT attributes_type_valid CHECK (value_type IN ('text', 'integer', 'number', 'boolean', 'enum', 'multi_enum', 'groups')),
    ADD CONSTRAINT attributes_unit_code_valid CHECK (unit_code IS NULL OR (value_type IN ('integer', 'number', 'groups') AND unit_ru IS NOT NULL)),
    ADD CONSTRAINT attributes_max_length_valid CHECK (max_length IS NULL OR (value_type = 'text' AND max_length BETWEEN 1 AND 200));
CREATE INDEX attributes_unit_idx ON attributes (unit_code) WHERE unit_code IS NOT NULL;

-- The unit of a stored attribute by its text; «градусы» is the degree sign.
-- Text that is not a unit of the reference (Вт/ВА) stays without a code.
UPDATE attributes a SET unit_code = u.code FROM measure_units u
WHERE a.unit_ru IS NOT NULL AND u.symbol_ru = CASE a.unit_ru WHEN 'градусы' THEN '°' ELSE a.unit_ru END;

-- For composite foreign keys of chosen options.
ALTER TABLE attribute_options ADD CONSTRAINT attribute_options_id_attribute_key UNIQUE (id, attribute_id);

-- The number in the base unit of its quantity: filters compare 1500 mm with 1.5 m.
ALTER TABLE product_attribute_values
    ADD COLUMN value_base NUMERIC,
    ADD CONSTRAINT product_attribute_values_base_valid CHECK (value_base IS NULL OR value_number IS NOT NULL);
UPDATE product_attribute_values v SET value_base = v.value_number * u.to_base
FROM attributes a JOIN measure_units u ON u.code = a.unit_code
WHERE a.id = v.attribute_id AND v.value_number IS NOT NULL;
CREATE INDEX product_attribute_values_base_idx ON product_attribute_values (attribute_id, value_base) WHERE value_base IS NOT NULL;

-- The options chosen in a list field (enum: one, multi_enum: one or more). The
-- canonical text in product_attribute_values.value stays what the API returns;
-- the server writes both in one transaction.
CREATE TABLE product_attribute_options (
    product_id   BIGINT NOT NULL,
    attribute_id BIGINT NOT NULL,
    option_id    BIGINT NOT NULL,
    PRIMARY KEY (product_id, attribute_id, option_id),
    FOREIGN KEY (product_id, attribute_id) REFERENCES product_attribute_values (product_id, attribute_id) ON DELETE CASCADE,
    FOREIGN KEY (option_id, attribute_id) REFERENCES attribute_options (id, attribute_id) ON DELETE RESTRICT
);
CREATE INDEX product_attribute_options_option_idx ON product_attribute_options (attribute_id, option_id);

INSERT INTO product_attribute_options (product_id, attribute_id, option_id)
SELECT v.product_id, v.attribute_id, o.id
FROM product_attribute_values v
JOIN attributes a ON a.id = v.attribute_id AND a.value_type = 'enum'
JOIN attribute_options o ON o.attribute_id = a.id AND o.code = v.value;

-- As in 00023, and the unit code and the length limit of a published
-- attribute do not change either: they are part of its check.
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION attributes_guard() RETURNS trigger AS $$
BEGIN
    IF (NEW.code, NEW.value_type, NEW.unit_code, NEW.max_length) IS DISTINCT FROM (OLD.code, OLD.value_type, OLD.unit_code, OLD.max_length)
        OR NEW.unit_ru IS DISTINCT FROM OLD.unit_ru THEN
        IF attribute_published(OLD.id) THEN
            RAISE EXCEPTION 'attribute % is published: its code, type and unit cannot change', OLD.code USING ERRCODE = 'check_violation';
        END IF;
    END IF;
    IF NEW.value_type = 'multi_enum' AND OLD.value_type <> 'multi_enum' AND EXISTS (SELECT 1 FROM template_attributes
        WHERE show_if_attribute_id = OLD.id OR (variant AND attribute_id = OLD.id)) THEN
        RAISE EXCEPTION 'attribute % is a variant or a condition: it cannot become multi_enum', OLD.code USING ERRCODE = 'check_violation';
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;
-- +goose StatementEnd

-- As in 00023, and multi_enum attributes have options too.
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION attribute_options_guard() RETURNS trigger AS $$
BEGIN
    IF TG_OP = 'INSERT' THEN
        IF NOT EXISTS (SELECT 1 FROM attributes WHERE id = NEW.attribute_id AND value_type IN ('enum', 'multi_enum')) THEN
            RAISE EXCEPTION 'options belong to list attributes only' USING ERRCODE = 'check_violation';
        END IF;
        RETURN NEW;
    END IF;
    IF (TG_OP = 'DELETE' OR (NEW.code, NEW.attribute_id) IS DISTINCT FROM (OLD.code, OLD.attribute_id))
        AND attribute_published(OLD.attribute_id) THEN
        RAISE EXCEPTION 'option % is published: deactivate it instead', OLD.code USING ERRCODE = 'check_violation';
    END IF;
    IF TG_OP = 'DELETE' THEN
        RETURN OLD;
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;
-- +goose StatementEnd

-- A field with several values neither tells variants apart nor drives a
-- condition: both need exactly one value.
-- +goose StatementBegin
CREATE FUNCTION template_attributes_multi_guard() RETURNS trigger AS $$
BEGIN
    IF EXISTS (SELECT 1 FROM attributes WHERE value_type = 'multi_enum'
        AND (id = NEW.show_if_attribute_id OR (NEW.variant AND id = NEW.attribute_id))) THEN
        RAISE EXCEPTION 'a multi_enum field cannot be a variant or a condition' USING ERRCODE = 'check_violation';
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;
-- +goose StatementEnd
CREATE TRIGGER template_attributes_multi_guard BEFORE INSERT OR UPDATE ON template_attributes
    FOR EACH ROW EXECUTE FUNCTION template_attributes_multi_guard();

-- +goose Down
-- Refuses while anything only the new schema can hold exists: units, base
-- values and the options of enum fields are derived and are rebuilt by Up.
-- +goose StatementBegin
DO $$
DECLARE
    n BIGINT;
BEGIN
    SELECT count(*) FROM attributes WHERE value_type = 'multi_enum' OR max_length IS NOT NULL INTO n;
    IF n > 0 THEN
        RAISE EXCEPTION 'migration 00026 cannot be rolled back: % attribute(s) are multi_enum or have a length limit', n
            USING ERRCODE = 'check_violation', HINT = 'Roll back the release only: it works with this schema (docs/deployment.md).';
    END IF;
END;
$$;
-- +goose StatementEnd
DROP TRIGGER template_attributes_multi_guard ON template_attributes;
DROP FUNCTION template_attributes_multi_guard();
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION attribute_options_guard() RETURNS trigger AS $$
BEGIN
    IF TG_OP = 'INSERT' THEN
        IF NOT EXISTS (SELECT 1 FROM attributes WHERE id = NEW.attribute_id AND value_type = 'enum') THEN
            RAISE EXCEPTION 'options belong to list attributes only' USING ERRCODE = 'check_violation';
        END IF;
        RETURN NEW;
    END IF;
    IF (TG_OP = 'DELETE' OR (NEW.code, NEW.attribute_id) IS DISTINCT FROM (OLD.code, OLD.attribute_id))
        AND attribute_published(OLD.attribute_id) THEN
        RAISE EXCEPTION 'option % is published: deactivate it instead', OLD.code USING ERRCODE = 'check_violation';
    END IF;
    IF TG_OP = 'DELETE' THEN
        RETURN OLD;
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;
-- +goose StatementEnd
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION attributes_guard() RETURNS trigger AS $$
BEGIN
    IF (NEW.code, NEW.value_type) IS DISTINCT FROM (OLD.code, OLD.value_type) OR NEW.unit_ru IS DISTINCT FROM OLD.unit_ru THEN
        IF attribute_published(OLD.id) THEN
            RAISE EXCEPTION 'attribute % is published: its code, type and unit cannot change', OLD.code USING ERRCODE = 'check_violation';
        END IF;
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;
-- +goose StatementEnd
DROP TABLE product_attribute_options;
ALTER TABLE product_attribute_values DROP CONSTRAINT product_attribute_values_base_valid, DROP COLUMN value_base;
ALTER TABLE attribute_options DROP CONSTRAINT attribute_options_id_attribute_key;
ALTER TABLE attributes
    DROP CONSTRAINT attributes_max_length_valid,
    DROP CONSTRAINT attributes_unit_code_valid,
    DROP COLUMN max_length,
    DROP COLUMN unit_code,
    DROP CONSTRAINT attributes_type_valid,
    ADD CONSTRAINT attributes_type_valid CHECK (value_type IN ('text', 'integer', 'number', 'boolean', 'enum', 'groups'));
DROP TABLE measure_units;
