-- +goose Up
-- Characteristics templates of leaf categories (docs/decisions/catalog-templates.md).
-- The dictionary (attributes, attribute_options) is shared by all templates: one
-- code has one meaning. A template has versions: a draft is edited, a published
-- version never changes, so whatever was filled in against it stays readable.
-- Existing cards, offers, requests and categories are not touched.

CREATE TABLE attributes (
    id          BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    code        TEXT        NOT NULL UNIQUE,
    name_kk     TEXT        NOT NULL,
    name_ru     TEXT        NOT NULL,
    value_type  TEXT        NOT NULL, -- groups: repeated "count × number", e.g. cable cores 3×25+1×16
    unit_kk     TEXT,
    unit_ru     TEXT,
    min_value   NUMERIC,
    max_value   NUMERIC,
    -- 'import': kept in step with the files by `admin import-templates`;
    -- 'manual': edited in the interface, the import only reports differences.
    managed     TEXT        NOT NULL DEFAULT 'manual',
    created_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT attributes_code_valid CHECK (code ~ '^[a-z][a-z0-9_]{1,59}$'),
    CONSTRAINT attributes_names_valid CHECK (btrim(name_kk) <> '' AND btrim(name_ru) <> ''
        AND char_length(name_kk) <= 120 AND char_length(name_ru) <= 120),
    CONSTRAINT attributes_type_valid CHECK (value_type IN ('text', 'integer', 'number', 'boolean', 'enum', 'groups')),
    CONSTRAINT attributes_unit_valid CHECK ((unit_kk IS NULL) = (unit_ru IS NULL)
        AND (unit_ru IS NULL OR (value_type IN ('integer', 'number', 'groups') AND btrim(unit_kk) <> '' AND btrim(unit_ru) <> ''))),
    CONSTRAINT attributes_range_valid CHECK ((min_value IS NULL AND max_value IS NULL)
        OR (value_type IN ('integer', 'number', 'groups') AND (min_value IS NULL OR max_value IS NULL OR min_value <= max_value))),
    CONSTRAINT attributes_managed_valid CHECK (managed IN ('import', 'manual'))
);
CREATE TRIGGER attributes_set_updated_at BEFORE UPDATE ON attributes
    FOR EACH ROW EXECUTE FUNCTION set_updated_at();

CREATE TABLE attribute_options (
    id            BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    attribute_id  BIGINT  NOT NULL REFERENCES attributes (id) ON DELETE CASCADE,
    code          TEXT    NOT NULL,
    name_kk       TEXT    NOT NULL,
    name_ru       TEXT    NOT NULL,
    position      INTEGER NOT NULL,
    is_active     BOOLEAN NOT NULL DEFAULT TRUE, -- FALSE: kept for old values, not offered
    CONSTRAINT attribute_options_code_key UNIQUE (attribute_id, code),
    CONSTRAINT attribute_options_code_valid CHECK (code ~ '^[a-z0-9][a-z0-9_]{0,59}$'),
    CONSTRAINT attribute_options_names_valid CHECK (btrim(name_kk) <> '' AND btrim(name_ru) <> ''
        AND char_length(name_kk) <= 120 AND char_length(name_ru) <= 120)
);

CREATE TABLE attribute_templates (
    id          BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    code        TEXT        NOT NULL UNIQUE,
    name_kk     TEXT        NOT NULL,
    name_ru     TEXT        NOT NULL,
    managed     TEXT        NOT NULL DEFAULT 'manual',
    created_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT attribute_templates_code_valid CHECK (code ~ '^[a-z][a-z0-9-]{1,79}$'),
    CONSTRAINT attribute_templates_names_valid CHECK (btrim(name_kk) <> '' AND btrim(name_ru) <> ''
        AND char_length(name_kk) <= 120 AND char_length(name_ru) <= 120),
    CONSTRAINT attribute_templates_managed_valid CHECK (managed IN ('import', 'manual'))
);
CREATE TRIGGER attribute_templates_set_updated_at BEFORE UPDATE ON attribute_templates
    FOR EACH ROW EXECUTE FUNCTION set_updated_at();

CREATE TABLE attribute_template_versions (
    id            BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    template_id   BIGINT      NOT NULL REFERENCES attribute_templates (id) ON DELETE RESTRICT,
    version       INTEGER     NOT NULL,
    status        TEXT        NOT NULL DEFAULT 'draft',
    units         TEXT[]      NOT NULL, -- units of sale the category allows, the usual one first
    created_by    BIGINT      REFERENCES users (id) ON DELETE SET NULL, -- NULL: server command
    created_at    TIMESTAMPTZ NOT NULL DEFAULT now(),
    published_by  BIGINT      REFERENCES users (id) ON DELETE SET NULL,
    published_at  TIMESTAMPTZ,
    CONSTRAINT attribute_template_versions_key UNIQUE (template_id, version),
    CONSTRAINT attribute_template_versions_number CHECK (version > 0),
    CONSTRAINT attribute_template_versions_status CHECK (status IN ('draft', 'active', 'archived')),
    CONSTRAINT attribute_template_versions_published CHECK ((status = 'draft') = (published_at IS NULL)),
    -- The list of products.unit (00004).
    CONSTRAINT attribute_template_versions_units CHECK (cardinality(units) > 0 AND units <@ ARRAY[
        'piece', 'kg', 'tonne', 'bag', 'm', 'm2', 'm3', 'litre', 'pack', 'roll', 'sheet', 'pallet'])
);
CREATE UNIQUE INDEX attribute_template_versions_one_active ON attribute_template_versions (template_id) WHERE status = 'active';
CREATE UNIQUE INDEX attribute_template_versions_one_draft ON attribute_template_versions (template_id) WHERE status = 'draft';

CREATE TABLE template_attributes (
    version_id            BIGINT  NOT NULL REFERENCES attribute_template_versions (id) ON DELETE CASCADE,
    attribute_id          BIGINT  NOT NULL REFERENCES attributes (id) ON DELETE RESTRICT,
    position              INTEGER NOT NULL,
    required              BOOLEAN NOT NULL,
    filter                TEXT    NOT NULL DEFAULT 'none',
    searchable            BOOLEAN NOT NULL DEFAULT FALSE,
    variant               BOOLEAN NOT NULL DEFAULT FALSE, -- tells variants of one product apart
    -- The only kind of condition: shown when a list attribute of the same version
    -- has one of the given values. A hidden attribute is not required.
    show_if_attribute_id  BIGINT,
    show_if_options       TEXT[], -- option codes, checked by the guards below
    PRIMARY KEY (version_id, attribute_id),
    CONSTRAINT template_attributes_position_key UNIQUE (version_id, position),
    CONSTRAINT template_attributes_filter_valid CHECK (filter IN ('none', 'primary', 'secondary')),
    CONSTRAINT template_attributes_condition_complete CHECK ((show_if_attribute_id IS NULL) = (show_if_options IS NULL)
        AND (show_if_options IS NULL OR cardinality(show_if_options) > 0)
        AND show_if_attribute_id IS DISTINCT FROM attribute_id),
    CONSTRAINT template_attributes_condition_field FOREIGN KEY (version_id, show_if_attribute_id)
        REFERENCES template_attributes (version_id, attribute_id)
);
CREATE INDEX template_attributes_attribute_idx ON template_attributes (attribute_id);

-- A leaf category has at most one template; several categories may share one.
-- The link goes away with an unused category (categories.Delete allows only those).
CREATE TABLE category_templates (
    category_id  BIGINT      PRIMARY KEY REFERENCES categories (id) ON DELETE CASCADE,
    template_id  BIGINT      NOT NULL REFERENCES attribute_templates (id) ON DELETE RESTRICT,
    created_at   TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX category_templates_template_idx ON category_templates (template_id);

-- +goose StatementBegin
CREATE FUNCTION attribute_published(attr BIGINT) RETURNS boolean AS $$
    SELECT EXISTS (SELECT 1 FROM template_attributes ta
        JOIN attribute_template_versions v ON v.id = ta.version_id
        WHERE ta.attribute_id = attr AND v.status <> 'draft');
$$ LANGUAGE sql STABLE;
-- +goose StatementEnd

-- Every value of a condition is an option of its list attribute.
-- +goose StatementBegin
CREATE FUNCTION template_condition_ok(attr BIGINT, codes TEXT[]) RETURNS boolean AS $$
    SELECT attr IS NULL OR NOT EXISTS (SELECT 1 FROM unnest(codes) AS c(code)
        WHERE NOT EXISTS (SELECT 1 FROM attribute_options o WHERE o.attribute_id = attr AND o.code = c.code));
$$ LANGUAGE sql STABLE;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION attributes_guard() RETURNS trigger AS $$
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
CREATE TRIGGER attributes_guard BEFORE UPDATE ON attributes
    FOR EACH ROW EXECUTE FUNCTION attributes_guard();

-- +goose StatementBegin
CREATE FUNCTION attribute_options_guard() RETURNS trigger AS $$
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
CREATE TRIGGER attribute_options_guard BEFORE INSERT OR UPDATE OR DELETE ON attribute_options
    FOR EACH ROW EXECUTE FUNCTION attribute_options_guard();

-- +goose StatementBegin
CREATE FUNCTION attribute_template_versions_guard() RETURNS trigger AS $$
BEGIN
    IF TG_OP = 'DELETE' THEN
        IF OLD.status <> 'draft' THEN
            RAISE EXCEPTION 'a published template version cannot be deleted' USING ERRCODE = 'check_violation';
        END IF;
        RETURN OLD;
    END IF;
    IF OLD.status = 'draft' THEN
        IF NEW.status = 'active' AND NOT EXISTS (SELECT 1 FROM template_attributes WHERE version_id = OLD.id) THEN
            RAISE EXCEPTION 'an empty template cannot be published' USING ERRCODE = 'check_violation';
        END IF;
        -- An option may have been removed from the dictionary after the condition was written.
        IF NEW.status = 'active' AND EXISTS (SELECT 1 FROM template_attributes
            WHERE version_id = OLD.id AND NOT template_condition_ok(show_if_attribute_id, show_if_options)) THEN
            RAISE EXCEPTION 'a condition names an unknown option' USING ERRCODE = 'check_violation';
        END IF;
        RETURN NEW;
    END IF;
    -- Published: it can only be archived. A deleted account may clear the authors.
    IF (NEW.status <> OLD.status AND (OLD.status, NEW.status) <> ('active', 'archived'))
        OR (to_jsonb(NEW) - 'status' - 'created_by' - 'published_by') <> (to_jsonb(OLD) - 'status' - 'created_by' - 'published_by') THEN
        RAISE EXCEPTION 'a published template version cannot change' USING ERRCODE = 'check_violation';
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;
-- +goose StatementEnd
CREATE TRIGGER attribute_template_versions_guard BEFORE UPDATE OR DELETE ON attribute_template_versions
    FOR EACH ROW EXECUTE FUNCTION attribute_template_versions_guard();

-- +goose StatementBegin
CREATE FUNCTION template_attributes_guard() RETURNS trigger AS $$
DECLARE
    s TEXT;
BEGIN
    -- FOR SHARE: the version cannot be published while its content is changing.
    IF TG_OP <> 'INSERT' THEN
        -- No row: a draft version is being deleted together with its content.
        SELECT status INTO s FROM attribute_template_versions WHERE id = OLD.version_id FOR SHARE;
        IF s <> 'draft' THEN
            RAISE EXCEPTION 'a published template version cannot change' USING ERRCODE = 'check_violation';
        END IF;
    END IF;
    IF TG_OP = 'DELETE' THEN
        RETURN OLD;
    END IF;
    SELECT status INTO s FROM attribute_template_versions WHERE id = NEW.version_id FOR SHARE;
    IF s IS DISTINCT FROM 'draft' THEN
        RAISE EXCEPTION 'a published template version cannot change' USING ERRCODE = 'check_violation';
    END IF;
    IF NOT template_condition_ok(NEW.show_if_attribute_id, NEW.show_if_options) THEN
        RAISE EXCEPTION 'a condition names an unknown option' USING ERRCODE = 'check_violation';
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;
-- +goose StatementEnd
CREATE TRIGGER template_attributes_guard BEFORE INSERT OR UPDATE OR DELETE ON template_attributes
    FOR EACH ROW EXECUTE FUNCTION template_attributes_guard();

-- +goose Down
DROP TABLE category_templates;
DROP TABLE template_attributes;
DROP TABLE attribute_template_versions;
DROP TABLE attribute_templates;
DROP TABLE attribute_options;
DROP TABLE attributes;
DROP FUNCTION template_attributes_guard();
DROP FUNCTION attribute_template_versions_guard();
DROP FUNCTION attribute_options_guard();
DROP FUNCTION attributes_guard();
DROP FUNCTION template_condition_ok(BIGINT, TEXT[]);
DROP FUNCTION attribute_published(BIGINT);
