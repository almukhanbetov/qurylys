-- +goose Up
-- Super administrator SA (decision 2026-12-19, docs/decisions/super-admin.md).
-- The platform role 'admin' becomes 'sa': every existing holder keeps the
-- same access under the specification code. No user is named here; who holds
-- SA afterwards is decided by the assignments alone.

ALTER TABLE platform_roles DROP CONSTRAINT platform_roles_valid;

INSERT INTO audit_events (actor_user_id, target_user_id, action, details)
SELECT NULL, user_id, 'platform_role.renamed', '{"from": "admin", "to": "sa", "source": "migration 00019"}'::jsonb
FROM platform_roles WHERE role = 'admin';

UPDATE platform_roles SET role = 'sa' WHERE role = 'admin';

ALTER TABLE platform_roles
    ADD CONSTRAINT platform_roles_valid CHECK (role IN ('mrx', 'sa'));

-- The second factor of an SA sign-in is a one-time code sent to a confirmed contact.
ALTER TABLE auth_challenges DROP CONSTRAINT auth_challenges_purpose_valid;
ALTER TABLE auth_challenges
    ADD CONSTRAINT auth_challenges_purpose_valid
        CHECK (purpose IN ('register', 'reset_password', 'add_contact', 'login_mfa')),
    -- An SA code always belongs to an existing account.
    ADD CONSTRAINT auth_challenges_mfa_user CHECK (purpose <> 'login_mfa' OR user_id IS NOT NULL);

-- Set only when the session was opened with the SA code and the second factor.
-- The SA role acts only in such a session (auth.principal).
ALTER TABLE sessions ADD COLUMN mfa_at TIMESTAMPTZ;

-- At least one active (not blocked) super administrator always remains. The
-- lock serialises concurrent revocations and blocks, so two of them cannot
-- each leave the other as the last one.
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION platform_last_sa_guard() RETURNS trigger AS $$
DECLARE
    leaving BIGINT;
BEGIN
    IF TG_TABLE_NAME = 'platform_roles' THEN
        IF OLD.role <> 'sa' OR (TG_OP = 'UPDATE' AND NEW.role = 'sa' AND NEW.user_id = OLD.user_id) THEN
            RETURN COALESCE(NEW, OLD);
        END IF;
        leaving := OLD.user_id;
    ELSE
        IF OLD.status <> 'active' OR NEW.status = 'active'
            OR NOT EXISTS (SELECT 1 FROM platform_roles WHERE user_id = OLD.id AND role = 'sa') THEN
            RETURN NEW;
        END IF;
        leaving := OLD.id;
    END IF;
    PERFORM pg_advisory_xact_lock(hashtext('platform_last_sa_guard'));
    IF NOT EXISTS (
        SELECT 1 FROM platform_roles r JOIN users u ON u.id = r.user_id
        WHERE r.role = 'sa' AND r.user_id <> leaving AND u.status = 'active'
    ) THEN
        RAISE EXCEPTION 'the last active super administrator cannot lose the role or be blocked'
            USING ERRCODE = 'check_violation', CONSTRAINT = 'platform_last_sa';
    END IF;
    RETURN COALESCE(NEW, OLD);
END;
$$ LANGUAGE plpgsql;
-- +goose StatementEnd

CREATE TRIGGER platform_roles_last_sa
    BEFORE UPDATE OR DELETE ON platform_roles
    FOR EACH ROW EXECUTE FUNCTION platform_last_sa_guard();

CREATE TRIGGER users_last_sa
    BEFORE UPDATE OF status ON users
    FOR EACH ROW EXECUTE FUNCTION platform_last_sa_guard();

-- The directory shows that SA now works in part (no tariffs, subscriptions or system state yet).
UPDATE system_roles SET status = 'partial' WHERE code = 'SA';

-- +goose Down
UPDATE system_roles SET status = 'planned' WHERE code = 'SA';
DROP TRIGGER IF EXISTS users_last_sa ON users;
DROP TRIGGER IF EXISTS platform_roles_last_sa ON platform_roles;
DROP FUNCTION IF EXISTS platform_last_sa_guard();
ALTER TABLE sessions DROP COLUMN IF EXISTS mfa_at;
DELETE FROM auth_challenges WHERE purpose = 'login_mfa';
ALTER TABLE auth_challenges
    DROP CONSTRAINT IF EXISTS auth_challenges_mfa_user,
    DROP CONSTRAINT auth_challenges_purpose_valid;
ALTER TABLE auth_challenges
    ADD CONSTRAINT auth_challenges_purpose_valid CHECK (purpose IN ('register', 'reset_password', 'add_contact'));
ALTER TABLE platform_roles DROP CONSTRAINT platform_roles_valid;
UPDATE platform_roles SET role = 'admin' WHERE role = 'sa';
ALTER TABLE platform_roles
    ADD CONSTRAINT platform_roles_valid CHECK (role IN ('mrx', 'admin'));
