package companies

import (
	"context"
	"crypto/rand"
	"database/sql"
	"encoding/json"
	"errors"
	"fmt"
	"slices"
	"strings"

	"github.com/qurylys/qurylys/backend/internal/audit"
	"github.com/qurylys/qurylys/backend/internal/auth"
	"github.com/qurylys/qurylys/backend/internal/database"
	"github.com/qurylys/qurylys/backend/internal/httpx"
	"github.com/qurylys/qurylys/backend/internal/locations"
	"github.com/qurylys/qurylys/backend/internal/validate"
)

// Companies created and changed by the super administrator
// (docs/plans/sa-user-company-management.md, 2.5). The same checks as the
// business registration (locate, clean, CheckedBIN, the required fields,
// references) without the consents: the owner gives them when activating
// the account or accepting the invitation (decision Q9). The SA is told
// plainly that a БИН/ИИН is taken (the public form is not).

// IsBINTaken reports the refusal for a БИН/ИИН that another company has.
func IsBINTaken(err error) bool { return errors.Is(err, errBINTaken) }

// CheckForSA validates and normalises the details of a new company.
func CheckForSA(ctx context.Context, q database.Querier, d Details) (Details, error) {
	if err := locate(ctx, q, &d, ""); err != nil {
		return d, err
	}
	d, err := clean(d)
	if err != nil {
		return d, err
	}
	if d.BIN, err = validate.CheckedBIN(d.BIN); err != nil {
		return d, err
	}
	if err := registration(d, Consents{PersonalData: true, Terms: true}); err != nil {
		return d, err
	}
	if err := needLocation(ctx, q, d); err != nil {
		return d, err
	}
	return d, references(ctx, q, 0, d.Registration)
}

// CreateForSA inserts a company checked by CheckForSA, without members: the
// owner joins by the activation link or the invitation.
func CreateForSA(ctx context.Context, tx *sql.Tx, actorID int64, d Details) (id int64, err error) {
	g := d.Registration
	err = tx.QueryRowContext(ctx, `
		INSERT INTO companies (slug, name, bin, city, legal_address, actual_address, work_phone, representative_name, is_buyer, is_supplier,
			legal_form, oked, vat_payer, tax_regime, commercial_name, contact_position, contact_email, kato_code)
		VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11, $12, $13, $14, $15, $16, $17, NULLIF($18, '')) RETURNING id`,
		"c-"+strings.ToLower(rand.Text()), d.Name, d.BIN, d.City, d.LegalAddress, d.ActualAddress, d.WorkPhone, d.Representative,
		d.IsBuyer, d.IsSupplier, g.LegalForm, g.OKED, g.VATPayer, g.TaxRegime, g.CommercialName, g.ContactPosition, g.ContactEmail, d.kato).Scan(&id)
	if database.UniqueViolation(err) == "companies_bin_key" {
		return 0, errBINTaken
	}
	if err != nil {
		return 0, fmt.Errorf("create company: %w", err)
	}
	return id, audit.Write(ctx, tx, audit.Event{ActorID: actorID, CompanyID: id, Action: "company.created_by_sa"})
}

// UpdateForSA changes the details of a company (not deleted, not demo:
// checked by the caller, which holds the row lock) by the rules of the
// owner's change: a key change of a verified company starts a new
// verification, during a review it is refused (companies_verification_guard
// enforces the same). The journal names the changed fields, not the values.
func UpdateForSA(ctx context.Context, tx *sql.Tx, actorID, id int64, d Details) error {
	if d.Location != nil {
		keep, err := katoOf(ctx, tx, id)
		if err != nil {
			return err
		}
		if err := locate(ctx, tx, &d, keep); err != nil {
			return err
		}
	}
	d, err := clean(d)
	if err != nil {
		return err
	}
	before, err := snapshot(ctx, tx, id)
	if err != nil {
		return err
	}
	p := auth.Principal{UserID: actorID}
	if err := applyUpdate(ctx, tx, p, id, d); err != nil {
		return err
	}
	after, err := snapshot(ctx, tx, id)
	if err != nil {
		return err
	}
	fields := []string{}
	for k, v := range after {
		if fmt.Sprint(before[k]) != fmt.Sprint(v) {
			fields = append(fields, k)
		}
	}
	slices.Sort(fields)
	return audit.Write(ctx, tx, audit.Event{ActorID: actorID, CompanyID: id, Action: "company.updated_by_sa",
		Details: map[string]any{"fields": fields}})
}

func katoOf(ctx context.Context, q database.Querier, id int64) (string, error) {
	var code string
	err := q.QueryRowContext(ctx, `SELECT COALESCE(kato_code, '') FROM companies WHERE id = $1`, id).Scan(&code)
	return code, err
}

// snapshot reads the editable columns, to name the fields a change touched.
func snapshot(ctx context.Context, tx *sql.Tx, id int64) (map[string]any, error) {
	var raw []byte
	if err := tx.QueryRowContext(ctx, `
		SELECT json_build_object('name', name, 'bin', bin, 'city', city, 'legal_address', legal_address,
			'actual_address', actual_address, 'work_phone', work_phone, 'representative_name', representative_name,
			'is_buyer', is_buyer, 'is_supplier', is_supplier, 'legal_form', legal_form, 'oked', oked, 'vat_payer', vat_payer,
			'tax_regime', tax_regime, 'commercial_name', commercial_name, 'contact_position', contact_position,
			'contact_email', contact_email, 'kato_code', kato_code)
		FROM companies WHERE id = $1`, id).Scan(&raw); err != nil {
		return nil, err
	}
	out := map[string]any{}
	return out, json.Unmarshal(raw, &out)
}

// ReadForSA reads the details of a company as its owner sees them, without
// the membership check: the SA's edit form and, after Authorize, get.
func ReadForSA(ctx context.Context, q database.Querier, id int64) (Company, error) {
	c := Company{ID: id}
	c.LocationUnits = []locations.Unit{}
	g := &c.Registration
	err := q.QueryRowContext(ctx, `
		SELECT name, COALESCE(bin, ''), COALESCE(city, ''), COALESCE(legal_address, ''), COALESCE(actual_address, ''),
			COALESCE(work_phone, ''), COALESCE(representative_name, ''), is_buyer, is_supplier, c.status, v.status,
			legal_form, oked, vat_payer, tax_regime, commercial_name, contact_position, contact_email, COALESCE(kato_code, '')
		FROM companies c JOIN company_verification v ON v.company_id = c.id WHERE c.id = $1`, id).
		Scan(&c.Name, &c.BIN, &c.City, &c.LegalAddress, &c.ActualAddress, &c.WorkPhone, &c.Representative, &c.IsBuyer, &c.IsSupplier, &c.Status, &c.Verification,
			&g.LegalForm, &g.OKED, &g.VATPayer, &g.TaxRegime, &g.CommercialName, &g.ContactPosition, &g.ContactEmail, &c.kato)
	if errors.Is(err, sql.ErrNoRows) {
		return c, errNotFound
	}
	if err != nil || c.kato == "" {
		return c, err
	}
	path, err := locations.Read(ctx, q, c.kato)
	if err != nil || path == nil {
		return c, err
	}
	c.Location, c.LocationUnits = &path.Choice, path.Units
	return c, nil
}

// LockForSA locks a company row and returns its status and the demo mark.
func LockForSA(ctx context.Context, tx *sql.Tx, id int64) (status string, demo bool, err error) {
	err = tx.QueryRowContext(ctx, `SELECT status, is_demo FROM companies WHERE id = $1 FOR UPDATE`, id).Scan(&status, &demo)
	if errors.Is(err, sql.ErrNoRows) {
		return "", false, errNotFound
	}
	return status, demo, err
}

// SetMemberRoleForSA changes a member's role; the company keeps an owner
// (keepOwner). The company row is locked by the caller.
func SetMemberRoleForSA(ctx context.Context, tx *sql.Tx, actorID, id, userID int64, role string) error {
	if role != RoleOwner && role != RoleEmployee {
		return httpx.Invalid("role", "must be owner or employee")
	}
	var current string
	err := tx.QueryRowContext(ctx, `SELECT role FROM company_members WHERE company_id = $1 AND user_id = $2`, id, userID).Scan(&current)
	if errors.Is(err, sql.ErrNoRows) {
		return errMemberNotFound
	}
	if err != nil || current == role {
		return err
	}
	if role != RoleOwner {
		if err := keepOwner(ctx, tx, id, userID); err != nil {
			return err
		}
	}
	if _, err := tx.ExecContext(ctx, `UPDATE company_members SET role = $3 WHERE company_id = $1 AND user_id = $2`, id, userID, role); err != nil {
		return err
	}
	return audit.Write(ctx, tx, audit.Event{ActorID: actorID, CompanyID: id, TargetUserID: userID,
		Action: "company.member_role", Details: map[string]any{"role": role, "source": "sa"}})
}

// RemoveMemberForSA removes a member; the company keeps an owner. Sessions
// that work in the company lose the selection.
func RemoveMemberForSA(ctx context.Context, tx *sql.Tx, actorID, id, userID int64) error {
	if err := keepOwner(ctx, tx, id, userID); err != nil {
		return err
	}
	res, err := tx.ExecContext(ctx, `DELETE FROM company_members WHERE company_id = $1 AND user_id = $2`, id, userID)
	if err != nil {
		return err
	}
	if n, _ := res.RowsAffected(); n == 0 {
		return errMemberNotFound
	}
	if _, err := tx.ExecContext(ctx, `UPDATE sessions SET active_company_id = NULL WHERE user_id = $1 AND active_company_id = $2`, userID, id); err != nil {
		return err
	}
	return audit.Write(ctx, tx, audit.Event{ActorID: actorID, CompanyID: id, TargetUserID: userID,
		Action: "company.member_removed", Details: map[string]any{"source": "sa"}})
}

// CancelInvitationForSA cancels a pending invitation of the company.
func CancelInvitationForSA(ctx context.Context, tx *sql.Tx, actorID, id, invitationID int64) error {
	res, err := tx.ExecContext(ctx, `
		UPDATE company_invitations SET status = 'cancelled' WHERE id = $2 AND company_id = $1 AND status = 'pending'`, id, invitationID)
	if err != nil {
		return err
	}
	if n, _ := res.RowsAffected(); n == 0 {
		return errMemberNotFound
	}
	return audit.Write(ctx, tx, audit.Event{ActorID: actorID, CompanyID: id, Action: "company.invitation_cancelled",
		Details: map[string]any{"source": "sa"}})
}
