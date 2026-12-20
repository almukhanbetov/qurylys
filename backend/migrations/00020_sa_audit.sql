-- +goose Up
-- SA audit journal (docs/plans/sa-stage-3.md): indexes for its filters by
-- period, actor, target user, action and company over the event tables. Only
-- indexes: no data and no table changes. The tables are small, so plain
-- CREATE INDEX (inside the migration transaction) is enough.

CREATE INDEX audit_events_created_idx ON audit_events (created_at, id);
CREATE INDEX audit_events_actor_idx ON audit_events (actor_user_id, created_at);
CREATE INDEX audit_events_target_idx ON audit_events (target_user_id, created_at);
CREATE INDEX audit_events_action_idx ON audit_events (action, created_at);

CREATE INDEX verification_events_created_idx ON verification_events (created_at, id);
CREATE INDEX verification_events_actor_idx ON verification_events (actor_user_id, created_at);

CREATE INDEX catalog_events_created_idx ON catalog_events (created_at, id);
CREATE INDEX catalog_events_actor_idx ON catalog_events (actor_user_id, created_at);
CREATE INDEX catalog_events_company_idx ON catalog_events (company_id, created_at);

CREATE INDEX offer_events_created_idx ON offer_events (created_at, id);
CREATE INDEX offer_events_company_idx ON offer_events (company_id, created_at);

-- +goose Down
DROP INDEX IF EXISTS offer_events_company_idx;
DROP INDEX IF EXISTS offer_events_created_idx;
DROP INDEX IF EXISTS catalog_events_company_idx;
DROP INDEX IF EXISTS catalog_events_actor_idx;
DROP INDEX IF EXISTS catalog_events_created_idx;
DROP INDEX IF EXISTS verification_events_actor_idx;
DROP INDEX IF EXISTS verification_events_created_idx;
DROP INDEX IF EXISTS audit_events_action_idx;
DROP INDEX IF EXISTS audit_events_target_idx;
DROP INDEX IF EXISTS audit_events_actor_idx;
DROP INDEX IF EXISTS audit_events_created_idx;
