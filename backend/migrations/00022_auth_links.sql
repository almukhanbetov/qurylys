-- +goose Up
-- Links sent by email on behalf of the super administrator
-- (docs/plans/sa-user-company-management.md, stage 2):
--   activate        a new account: the person opens the link, sets a password
--                   and gives the consents; only then a users row exists (its
--                   email is confirmed by the opening). With a company the
--                   account joins it with company_role.
--   reset_password  a new password for an existing account.
--   change_email    a new email for an existing account; the old one works
--                   until the link is opened.
-- Only the SHA-256 of the token is stored; the token is only in the email.
-- Links are single-use; a new link for the same email and purpose (or the
-- same account and purpose) cancels the previous one in code. Lifetimes
-- (decision Q8): activation 7 days, reset and email change 1 hour.

CREATE TABLE auth_links (
    id            BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    purpose       TEXT        NOT NULL,
    token_hash    BYTEA       NOT NULL UNIQUE,
    email         TEXT        NOT NULL,
    user_id       BIGINT      REFERENCES users (id) ON DELETE CASCADE,
    full_name     TEXT,
    company_id    BIGINT      REFERENCES companies (id) ON DELETE CASCADE,
    company_role  TEXT,
    created_by    BIGINT      REFERENCES users (id) ON DELETE SET NULL,
    created_at    TIMESTAMPTZ NOT NULL DEFAULT now(),
    expires_at    TIMESTAMPTZ NOT NULL,
    sent_at       TIMESTAMPTZ,
    send_count    INTEGER     NOT NULL DEFAULT 0,
    consumed_at   TIMESTAMPTZ,
    cancelled_at  TIMESTAMPTZ,
    CONSTRAINT auth_links_purpose_valid CHECK (purpose IN ('activate', 'reset_password', 'change_email')),
    CONSTRAINT auth_links_role_valid CHECK (company_role IN ('owner', 'employee')),
    -- activate: a person (name) and, optionally, a company with a role; the
    -- others: an existing account and nothing else.
    CONSTRAINT auth_links_shape CHECK (
        CASE WHEN purpose = 'activate' THEN
            user_id IS NULL AND full_name IS NOT NULL AND btrim(full_name) <> '' AND char_length(full_name) <= 120
            AND (company_id IS NULL) = (company_role IS NULL)
        ELSE
            user_id IS NOT NULL AND full_name IS NULL AND company_id IS NULL AND company_role IS NULL
        END),
    CONSTRAINT auth_links_email_valid CHECK (email = lower(email) AND email LIKE '%_@_%' AND char_length(email) <= 254),
    CONSTRAINT auth_links_token_hash_len CHECK (octet_length(token_hash) = 32),
    CONSTRAINT auth_links_lifetime CHECK (expires_at > created_at AND expires_at <= created_at + interval '7 days'),
    CONSTRAINT auth_links_send_count CHECK (send_count >= 0),
    CONSTRAINT auth_links_closed_once CHECK (consumed_at IS NULL OR cancelled_at IS NULL)
);
-- One open link per email and purpose (expired ones are cancelled before a new one).
CREATE UNIQUE INDEX auth_links_open_key ON auth_links (email, purpose) WHERE consumed_at IS NULL AND cancelled_at IS NULL;
CREATE INDEX auth_links_user_idx ON auth_links (user_id) WHERE consumed_at IS NULL AND cancelled_at IS NULL;
CREATE INDEX auth_links_company_idx ON auth_links (company_id) WHERE consumed_at IS NULL AND cancelled_at IS NULL;

-- Invitations into a company carry the role they give (decision Q2: an
-- existing account joins only by accepting). Owners' invitations keep the old
-- behaviour: employee. invited_by_sa marks those the SA sent.
ALTER TABLE company_invitations
    ADD COLUMN role          TEXT    NOT NULL DEFAULT 'employee',
    ADD COLUMN invited_by_sa BOOLEAN NOT NULL DEFAULT FALSE,
    ADD CONSTRAINT company_invitations_role_valid CHECK (role IN ('owner', 'employee'));

-- +goose Down
-- The old schema has neither links nor roles of invitations. By default the
-- rollback refuses while open links or pending owner invitations exist, so
-- nothing is lost silently: cancel them first (SA). An operator who must roll
-- back anyway sets
--   PGOPTIONS='-c qurylys.downgrade_links=drop'
-- for the migrate command: open links are dropped (the emails stop working)
-- and pending owner invitations become employee invitations.
-- +goose StatementBegin
DO $$
DECLARE
    n_links  BIGINT;
    n_owners BIGINT;
BEGIN
    SELECT count(*) INTO n_links FROM auth_links WHERE consumed_at IS NULL AND cancelled_at IS NULL AND expires_at > now();
    SELECT count(*) INTO n_owners FROM company_invitations WHERE status = 'pending' AND role = 'owner' AND expires_at > now();
    IF n_links + n_owners = 0 THEN
        RETURN;
    END IF;
    IF COALESCE(current_setting('qurylys.downgrade_links', true), '') <> 'drop' THEN
        RAISE EXCEPTION 'migration 00022 cannot be rolled back: % open link(s) and % pending owner invitation(s) exist', n_links, n_owners
            USING ERRCODE = 'check_violation',
                  HINT = 'Cancel them, or run the rollback with PGOPTIONS=''-c qurylys.downgrade_links=drop'' (docs/deployment.md).';
    END IF;
END;
$$;
-- +goose StatementEnd

ALTER TABLE company_invitations
    DROP CONSTRAINT IF EXISTS company_invitations_role_valid,
    DROP COLUMN IF EXISTS invited_by_sa,
    DROP COLUMN IF EXISTS role;
DROP TABLE IF EXISTS auth_links;
