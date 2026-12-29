-- +goose Up
-- B3, the catalog admin (docs/decisions/catalog-admin.md, CA10): an unfinished
-- card a catalogue editor (catalog.moderate) saves to finish later. A draft is
-- not a card: it is not in products, not in the catalogue, not public, and has
-- no GTIN confirmation. Publishing it creates the card with every check of a
-- new card (internal/cards) and removes the draft in the same transaction.
-- Additive: nothing existing changes.

CREATE TABLE product_drafts (
    id          BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    -- The form as the editor left it: the fields of a new card, possibly incomplete.
    data        JSONB       NOT NULL DEFAULT '{}'::jsonb,
    -- Copies of two fields of data, for the list and its filter.
    category_id BIGINT      REFERENCES categories (id) ON DELETE SET NULL,
    name        TEXT        NOT NULL DEFAULT '',
    version     INTEGER     NOT NULL DEFAULT 1,
    created_by  BIGINT      NOT NULL REFERENCES users (id) ON DELETE RESTRICT,
    updated_by  BIGINT      NOT NULL REFERENCES users (id) ON DELETE RESTRICT,
    created_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT product_drafts_data_object CHECK (jsonb_typeof(data) = 'object' AND octet_length(data::text) <= 65536),
    CONSTRAINT product_drafts_name_valid CHECK (char_length(name) <= 200),
    CONSTRAINT product_drafts_version_positive CHECK (version > 0)
);
CREATE INDEX product_drafts_updated_idx ON product_drafts (updated_at DESC, id DESC);

-- Photos of a draft: kept from the cleanup of unsaved photos (images.purge).
CREATE TABLE product_draft_images (
    draft_id BIGINT   NOT NULL REFERENCES product_drafts (id) ON DELETE CASCADE,
    image_id BIGINT   NOT NULL REFERENCES product_images (id) ON DELETE RESTRICT,
    position SMALLINT NOT NULL, -- 1 is the main photo
    PRIMARY KEY (draft_id, position),
    CONSTRAINT product_draft_images_once UNIQUE (draft_id, image_id),
    CONSTRAINT product_draft_images_position CHECK (position BETWEEN 1 AND 5)
);
CREATE INDEX product_draft_images_image_idx ON product_draft_images (image_id);

-- +goose Down
DROP TABLE product_draft_images;
DROP TABLE product_drafts;
