-- +goose Up
-- Business registration by the layout of 11.12.2026 (docs/registration/company-registration.md).
-- Additive: every new company column is NULL for existing companies, and the
-- API keeps a column when a client does not send it, so the previous web form
-- and the mobile app keep working. The legal form and the VAT status become key
-- details (decision of 11.12.2026): see companies_verification_guard below.

-- Reference lists. They stay empty until the customer provides the official
-- lists: nothing is invented here. A code is chosen only from an active row.
CREATE TABLE oked_codes (
    code      TEXT    PRIMARY KEY,
    name_kk   TEXT    NOT NULL,
    name_ru   TEXT    NOT NULL,
    is_active BOOLEAN NOT NULL DEFAULT TRUE,
    -- ОКЭД (КЭД): section digits as NN.NN.N.
    CONSTRAINT oked_codes_code_format CHECK (code ~ '^[0-9]{2}\.[0-9]{2}\.[0-9]$'),
    CONSTRAINT oked_codes_names CHECK (btrim(name_kk) <> '' AND btrim(name_ru) <> '')
);

CREATE TABLE tax_regimes (
    code       TEXT    PRIMARY KEY,
    name_kk    TEXT    NOT NULL,
    name_ru    TEXT    NOT NULL,
    sort_order INTEGER NOT NULL DEFAULT 0,
    is_active  BOOLEAN NOT NULL DEFAULT TRUE,
    CONSTRAINT tax_regimes_code_format CHECK (code ~ '^[a-z0-9_]{1,40}$'),
    CONSTRAINT tax_regimes_names CHECK (btrim(name_kk) <> '' AND btrim(name_ru) <> '')
);

ALTER TABLE companies
    -- ip: ИП / ЖК (ИИН); too: ТОО / ЖШС (БИН).
    ADD COLUMN legal_form       TEXT,
    ADD COLUMN oked             TEXT REFERENCES oked_codes (code) ON UPDATE CASCADE ON DELETE RESTRICT,
    -- TRUE: VAT payer (С НДС / ҚҚС-пен); FALSE: not a payer.
    ADD COLUMN vat_payer        BOOLEAN,
    ADD COLUMN tax_regime       TEXT REFERENCES tax_regimes (code) ON UPDATE CASCADE ON DELETE RESTRICT,
    -- Optional shop or brand name; '' when cleared.
    ADD COLUMN commercial_name  TEXT,
    -- Contact person: the name is representative_name, the phone is work_phone.
    ADD COLUMN contact_position TEXT,
    ADD COLUMN contact_email    TEXT,
    ADD CONSTRAINT companies_legal_form_valid CHECK (legal_form IS NULL OR legal_form IN ('ip', 'too')),
    ADD CONSTRAINT companies_commercial_name_valid CHECK (commercial_name IS NULL OR char_length(commercial_name) <= 200),
    ADD CONSTRAINT companies_contact_position_valid CHECK (contact_position IS NULL OR contact_position IN
        ('director', 'deputy_director', 'founder', 'chief_accountant', 'procurement_manager', 'sales_manager', 'other')),
    ADD CONSTRAINT companies_contact_email_valid CHECK (contact_email IS NULL OR
        (char_length(contact_email) <= 254 AND contact_email ~ '^[^@\s]+@[^@\s]+\.[^@\s]+$'));

CREATE INDEX companies_oked_idx ON companies (oked);
CREATE INDEX companies_tax_regime_idx ON companies (tax_regime);

-- Consents given by a person: who, what, which wording, when. Only appended.
-- The version names the wording of the checkbox; the legal texts do not exist
-- yet (links are shown as «Скоро»), a new text gets a new version.
CREATE TABLE user_consents (
    id          BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    user_id     BIGINT      NOT NULL REFERENCES users (id) ON DELETE CASCADE,
    -- The company being registered when the consent was given.
    company_id  BIGINT      REFERENCES companies (id) ON DELETE SET NULL,
    kind        TEXT        NOT NULL,
    version     TEXT        NOT NULL,
    accepted_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT user_consents_kind_valid CHECK (kind IN ('personal_data', 'terms')),
    CONSTRAINT user_consents_version_valid CHECK (version ~ '^[a-z0-9.-]{1,40}$')
);
CREATE INDEX user_consents_user_idx ON user_consents (user_id, kind);

-- +goose StatementBegin
CREATE FUNCTION user_consents_append_only() RETURNS trigger AS $$
BEGIN
    RAISE EXCEPTION 'user_consents is append-only' USING ERRCODE = 'check_violation';
END;
$$ LANGUAGE plpgsql;
-- +goose StatementEnd

-- UPDATE only: deleting a user still cascades.
CREATE TRIGGER user_consents_append_only
    BEFORE UPDATE ON user_consents
    FOR EACH ROW EXECUTE FUNCTION user_consents_append_only();

-- Key details now include the legal form and the VAT status. The list changes
-- together with companies.keyChange, verification.keyChanged and
-- CompanyForm.KEY_FIELDS. A first value for an old company (NULL → value) is a
-- change too: the reviewer has not seen it.
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION companies_verification_guard() RETURNS trigger AS $$
BEGIN
    IF TG_OP = 'INSERT' THEN
        IF NEW.verified_request_id IS NOT NULL THEN
            RAISE EXCEPTION 'a new company cannot be verified' USING ERRCODE = 'check_violation';
        END IF;
        RETURN NEW;
    END IF;
    IF (NEW.name, NEW.bin, NEW.legal_address, NEW.representative_name, NEW.legal_form, NEW.vat_payer)
            IS DISTINCT FROM (OLD.name, OLD.bin, OLD.legal_address, OLD.representative_name, OLD.legal_form, OLD.vat_payer)
        OR (NEW.is_supplier AND NOT OLD.is_supplier) THEN
        IF EXISTS (SELECT 1 FROM verification_requests WHERE company_id = NEW.id AND status = 'in_review') THEN
            RAISE EXCEPTION 'company % is under review', NEW.id USING ERRCODE = 'check_violation';
        END IF;
        NEW.verified_request_id := NULL;
    END IF;
    IF NEW.verified_request_id IS NOT NULL AND NEW.verified_request_id IS DISTINCT FROM OLD.verified_request_id
        AND NOT EXISTS (SELECT 1 FROM verification_requests
            WHERE id = NEW.verified_request_id AND company_id = NEW.id AND status = 'approved') THEN
        RAISE EXCEPTION 'company % has no such approved request', NEW.id USING ERRCODE = 'check_violation';
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;
-- +goose StatementEnd

-- Verification documents: up to 10 MB each (was 5 MB).
ALTER TABLE verification_documents
    DROP CONSTRAINT verification_documents_size_valid,
    ADD CONSTRAINT verification_documents_size_valid CHECK (size = octet_length(data) AND size BETWEEN 1 AND 10485760);

-- +goose Down
-- Refuses while a document over 5 MB exists: such a file cannot be kept under
-- the old limit, and deleting it would lose a submitted document.
ALTER TABLE verification_documents
    DROP CONSTRAINT verification_documents_size_valid,
    ADD CONSTRAINT verification_documents_size_valid CHECK (size = octet_length(data) AND size BETWEEN 1 AND 5242880);

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION companies_verification_guard() RETURNS trigger AS $$
BEGIN
    IF TG_OP = 'INSERT' THEN
        IF NEW.verified_request_id IS NOT NULL THEN
            RAISE EXCEPTION 'a new company cannot be verified' USING ERRCODE = 'check_violation';
        END IF;
        RETURN NEW;
    END IF;
    IF (NEW.name, NEW.bin, NEW.legal_address, NEW.representative_name)
            IS DISTINCT FROM (OLD.name, OLD.bin, OLD.legal_address, OLD.representative_name)
        OR (NEW.is_supplier AND NOT OLD.is_supplier) THEN
        IF EXISTS (SELECT 1 FROM verification_requests WHERE company_id = NEW.id AND status = 'in_review') THEN
            RAISE EXCEPTION 'company % is under review', NEW.id USING ERRCODE = 'check_violation';
        END IF;
        NEW.verified_request_id := NULL;
    END IF;
    IF NEW.verified_request_id IS NOT NULL AND NEW.verified_request_id IS DISTINCT FROM OLD.verified_request_id
        AND NOT EXISTS (SELECT 1 FROM verification_requests
            WHERE id = NEW.verified_request_id AND company_id = NEW.id AND status = 'approved') THEN
        RAISE EXCEPTION 'company % has no such approved request', NEW.id USING ERRCODE = 'check_violation';
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;
-- +goose StatementEnd

DROP TABLE IF EXISTS user_consents;
DROP FUNCTION IF EXISTS user_consents_append_only();
DROP INDEX IF EXISTS companies_tax_regime_idx;
DROP INDEX IF EXISTS companies_oked_idx;
ALTER TABLE companies
    DROP CONSTRAINT IF EXISTS companies_contact_email_valid,
    DROP CONSTRAINT IF EXISTS companies_contact_position_valid,
    DROP CONSTRAINT IF EXISTS companies_commercial_name_valid,
    DROP CONSTRAINT IF EXISTS companies_legal_form_valid,
    DROP COLUMN IF EXISTS contact_email,
    DROP COLUMN IF EXISTS contact_position,
    DROP COLUMN IF EXISTS commercial_name,
    DROP COLUMN IF EXISTS tax_regime,
    DROP COLUMN IF EXISTS vat_payer,
    DROP COLUMN IF EXISTS oked,
    DROP COLUMN IF EXISTS legal_form;
DROP TABLE IF EXISTS tax_regimes;
DROP TABLE IF EXISTS oked_codes;
