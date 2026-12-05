-- +goose Up
-- Imports from legacy systems (first: DIDAR brands). Additive only: the
-- application does not read these tables, so the previous release keeps working
-- with this schema. Rows hold ids, outcomes and reasons, no personal data.

-- One run of an import or of its rollback, dry runs included.
CREATE TABLE import_batches (
    id            BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    source        TEXT        NOT NULL,
    entity        TEXT        NOT NULL,
    mode          TEXT        NOT NULL,
    -- SHA-256 of the input file; repeated runs of the same file are visible.
    input_sha256  TEXT        NOT NULL DEFAULT '',
    -- For a rollback: the batch it undoes.
    rolls_back    BIGINT      REFERENCES import_batches (id) ON DELETE RESTRICT,
    counts        JSONB       NOT NULL DEFAULT '{}'::jsonb,
    started_at    TIMESTAMPTZ NOT NULL DEFAULT now(),
    finished_at   TIMESTAMPTZ,
    CONSTRAINT import_batches_source_valid CHECK (source ~ '^[a-z][a-z0-9_]{0,31}$'),
    CONSTRAINT import_batches_entity_valid CHECK (entity ~ '^[a-z][a-z0-9_]{0,31}$'),
    CONSTRAINT import_batches_mode_valid CHECK (mode IN ('dry_run', 'apply', 'rollback_dry_run', 'rollback')),
    CONSTRAINT import_batches_rollback_target CHECK ((mode LIKE 'rollback%') = (rolls_back IS NOT NULL))
);

-- Old id -> new id. created_by_batch is set only when the import created the
-- target row; a match to an existing row leaves it NULL, so a rollback never
-- deletes rows that existed before the import.
CREATE TABLE import_id_map (
    source            TEXT        NOT NULL,
    entity            TEXT        NOT NULL,
    source_id         TEXT        NOT NULL,
    target_id         BIGINT      NOT NULL,
    batch_id          BIGINT      NOT NULL REFERENCES import_batches (id) ON DELETE RESTRICT,
    created_by_batch  BIGINT      REFERENCES import_batches (id) ON DELETE RESTRICT,
    -- The normalised source value at import time, to notice later changes.
    source_value      TEXT        NOT NULL,
    mapped_at         TIMESTAMPTZ NOT NULL DEFAULT now(),
    PRIMARY KEY (source, entity, source_id)
);
CREATE INDEX import_id_map_created_idx ON import_id_map (created_by_batch);
CREATE INDEX import_id_map_batch_idx ON import_id_map (batch_id);

-- The outcome of every input row of a batch, with the reason when it was not added.
CREATE TABLE import_row_results (
    batch_id   BIGINT NOT NULL REFERENCES import_batches (id) ON DELETE RESTRICT,
    source_id  TEXT   NOT NULL,
    outcome    TEXT   NOT NULL,
    reason     TEXT   NOT NULL DEFAULT '',
    target_id  BIGINT,
    PRIMARY KEY (batch_id, source_id),
    CONSTRAINT import_row_results_outcome_valid CHECK (outcome IN
        ('added', 'matched', 'skipped', 'rejected', 'disputed', 'removed', 'unmapped', 'kept'))
);

-- +goose Down
DROP TABLE IF EXISTS import_row_results;
DROP TABLE IF EXISTS import_id_map;
DROP TABLE IF EXISTS import_batches;
