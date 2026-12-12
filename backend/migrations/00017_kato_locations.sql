-- +goose Up
-- Location of a company by КАТО (docs/registration/locations.md). Additive:
-- kato_code is NULL for existing companies; their city stays free text and is
-- shown as before. The list stays empty until `admin load-references -list kato`
-- loads the official classifier; nothing is invented here.

CREATE TABLE kato_units (
    -- 9 digits AB CD EF HIJ of КАТО НК РК 11-2025.
    code          TEXT     PRIMARY KEY,
    -- Nearest unit of the classifier above this one (a city district of Almaty
    -- belongs to the city: КАТО has no level-2 unit between them).
    parent_code   TEXT     REFERENCES kato_units (code) ON DELETE RESTRICT DEFERRABLE INITIALLY DEFERRED,
    -- By the code: 1 AB, 2 CD, 3 EF, 4 HIJ.
    level         SMALLINT NOT NULL,
    -- A city, village or other place people live in, as opposed to an
    -- administrative unit (region, district, rural okrug, city administration).
    is_settlement BOOLEAN  NOT NULL,
    name_kk       TEXT     NOT NULL,
    name_ru       TEXT     NOT NULL,
    is_active     BOOLEAN  NOT NULL DEFAULT TRUE,
    CONSTRAINT kato_units_code_format CHECK (code ~ '^[0-9]{9}$'),
    CONSTRAINT kato_units_level_valid CHECK (level BETWEEN 1 AND 4 AND (level = 1) = (parent_code IS NULL)),
    CONSTRAINT kato_units_parent_valid CHECK (parent_code IS NULL OR parent_code <> code),
    CONSTRAINT kato_units_names CHECK (btrim(name_kk) <> '' AND btrim(name_ru) <> '')
);
CREATE INDEX kato_units_parent_idx ON kato_units (parent_code);

ALTER TABLE companies
    -- The most specific unit chosen: settlement, else city district or district, else region.
    ADD COLUMN kato_code TEXT REFERENCES kato_units (code) ON UPDATE CASCADE ON DELETE RESTRICT;
CREATE INDEX companies_kato_code_idx ON companies (kato_code);

-- +goose Down
DROP INDEX IF EXISTS companies_kato_code_idx;
ALTER TABLE companies DROP COLUMN IF EXISTS kato_code;
DROP TABLE IF EXISTS kato_units;
