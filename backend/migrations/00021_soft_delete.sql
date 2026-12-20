-- +goose Up
-- Logical deletion of users and companies by the super administrator
-- (docs/plans/sa-user-company-management.md, stage 1). Nothing is removed:
-- a deleted row keeps its data, memberships, roles and history and can be
-- restored to the status it had before.
--
-- "deleted" is a status, not a separate flag, on purpose: every existing check
-- already admits only status = 'active' (sign-in, sessions, public_offers,
-- invitations, the platform_last_sa_guard trigger of 00019), so a deleted
-- account cannot sign in and a deleted company shows nothing publicly
-- without changing those checks.

ALTER TABLE users
    ADD COLUMN deleted_at            TIMESTAMPTZ,
    ADD COLUMN deleted_by            BIGINT REFERENCES users (id) ON DELETE SET NULL,
    ADD COLUMN delete_reason         TEXT,
    ADD COLUMN status_before_delete  TEXT;
ALTER TABLE users DROP CONSTRAINT users_status_valid;
ALTER TABLE users
    ADD CONSTRAINT users_status_valid CHECK (status IN ('active', 'blocked', 'deleted')),
    -- A deleted row carries when, why and what to restore; any other row carries none of it.
    ADD CONSTRAINT users_deletion_consistent CHECK (
        CASE WHEN status = 'deleted' THEN
            deleted_at IS NOT NULL
            AND delete_reason IS NOT NULL AND btrim(delete_reason) <> '' AND char_length(delete_reason) <= 500
            AND status_before_delete IN ('active', 'blocked')
        ELSE
            deleted_at IS NULL AND deleted_by IS NULL AND delete_reason IS NULL AND status_before_delete IS NULL
        END);

ALTER TABLE companies
    ADD COLUMN deleted_at            TIMESTAMPTZ,
    ADD COLUMN deleted_by            BIGINT REFERENCES users (id) ON DELETE SET NULL,
    ADD COLUMN delete_reason         TEXT,
    ADD COLUMN status_before_delete  TEXT;
ALTER TABLE companies DROP CONSTRAINT companies_status_valid;
ALTER TABLE companies
    ADD CONSTRAINT companies_status_valid CHECK (status IN ('active', 'suspended', 'deleted')),
    ADD CONSTRAINT companies_deletion_consistent CHECK (
        CASE WHEN status = 'deleted' THEN
            deleted_at IS NOT NULL
            AND delete_reason IS NOT NULL AND btrim(delete_reason) <> '' AND char_length(delete_reason) <= 500
            AND status_before_delete IN ('active', 'suspended')
            AND NOT is_demo
        ELSE
            deleted_at IS NULL AND deleted_by IS NULL AND delete_reason IS NULL AND status_before_delete IS NULL
        END);

-- The SA filter "deleted" and the default lists without deleted rows.
CREATE INDEX users_deleted_idx ON users (deleted_at) WHERE status = 'deleted';
CREATE INDEX companies_deleted_idx ON companies (deleted_at) WHERE status = 'deleted';

-- +goose Down
-- The old schema has no "deleted" status. By default the rollback refuses
-- while deleted rows exist, so nothing changes silently: restore them first
-- (SA: "Restore"). An operator who must roll back anyway sets
--   PGOPTIONS='-c qurylys.downgrade_deleted=block'
-- for the migrate command: deleted users become blocked and deleted companies
-- suspended (still no sign-in, nothing public; data, memberships and the
-- journal entries with the reason stay). Documented in docs/deployment.md.
-- +goose StatementBegin
DO $$
DECLARE
    n_users     BIGINT;
    n_companies BIGINT;
BEGIN
    SELECT count(*) INTO n_users FROM users WHERE status = 'deleted';
    SELECT count(*) INTO n_companies FROM companies WHERE status = 'deleted';
    IF n_users + n_companies = 0 THEN
        RETURN;
    END IF;
    IF COALESCE(current_setting('qurylys.downgrade_deleted', true), '') <> 'block' THEN
        RAISE EXCEPTION 'migration 00021 cannot be rolled back: % deleted user(s) and % deleted company(ies) exist', n_users, n_companies
            USING ERRCODE = 'check_violation',
                  HINT = 'Restore them, or run the rollback with PGOPTIONS=''-c qurylys.downgrade_deleted=block'' to keep them blocked/suspended (docs/deployment.md).';
    END IF;
    -- Constraints first, so the old status values are accepted again.
    ALTER TABLE users DROP CONSTRAINT users_deletion_consistent;
    ALTER TABLE companies DROP CONSTRAINT companies_deletion_consistent;
    UPDATE users SET status = 'blocked' WHERE status = 'deleted';
    UPDATE companies SET status = 'suspended' WHERE status = 'deleted';
END;
$$;
-- +goose StatementEnd

DROP INDEX IF EXISTS companies_deleted_idx;
DROP INDEX IF EXISTS users_deleted_idx;

ALTER TABLE companies DROP CONSTRAINT IF EXISTS companies_deletion_consistent;
ALTER TABLE companies DROP CONSTRAINT companies_status_valid;
ALTER TABLE companies ADD CONSTRAINT companies_status_valid CHECK (status IN ('active', 'suspended'));
ALTER TABLE companies
    DROP COLUMN status_before_delete,
    DROP COLUMN delete_reason,
    DROP COLUMN deleted_by,
    DROP COLUMN deleted_at;

ALTER TABLE users DROP CONSTRAINT IF EXISTS users_deletion_consistent;
ALTER TABLE users DROP CONSTRAINT users_status_valid;
ALTER TABLE users ADD CONSTRAINT users_status_valid CHECK (status IN ('active', 'blocked'));
ALTER TABLE users
    DROP COLUMN status_before_delete,
    DROP COLUMN delete_reason,
    DROP COLUMN deleted_by,
    DROP COLUMN deleted_at;
