package admin

import (
	"context"
	"database/sql"
	"encoding/json"
	"errors"
	"fmt"
	"strconv"
	"strings"

	"github.com/qurylys/qurylys/backend/internal/audit"
	"github.com/qurylys/qurylys/backend/internal/auth"
	"github.com/qurylys/qurylys/backend/internal/database"
)

type Repository struct{ db *sql.DB }

func NewRepository(db *sql.DB) *Repository { return &Repository{db: db} }

func like(q string) string {
	return "%" + strings.NewReplacer(`\`, `\\`, `%`, `\%`, `_`, `\_`).Replace(q) + "%"
}

func split(s string) []string {
	if s == "" {
		return []string{}
	}
	return strings.Split(s, ",")
}

func pages(total int) int { return (total + pageSize - 1) / pageSize }

// Fixed conditions; the chosen key never reaches the SQL text.
var accessSQL = map[string]string{
	"staff": `(EXISTS (SELECT 1 FROM platform_roles r WHERE r.user_id = u.id) OR EXISTS (SELECT 1 FROM platform_permissions p WHERE p.user_id = u.id))`,
	"none":  `NOT EXISTS (SELECT 1 FROM platform_roles r WHERE r.user_id = u.id) AND NOT EXISTS (SELECT 1 FROM platform_permissions p WHERE p.user_id = u.id)`,
}

var membershipSQL = map[string]string{
	"with":    `EXISTS (SELECT 1 FROM company_members m WHERE m.user_id = u.id)`,
	"without": `NOT EXISTS (SELECT 1 FROM company_members m WHERE m.user_id = u.id)`,
}

func (r *Repository) users(ctx context.Context, f UserFilter) (Page[UserItem], error) {
	conds, args := []string{"TRUE"}, []any{}
	arg := func(v any) string { args = append(args, v); return "$" + strconv.Itoa(len(args)) }
	if f.Q != "" {
		ph := arg(like(f.Q))
		conds = append(conds, fmt.Sprintf("(u.full_name ILIKE %[1]s OR u.email ILIKE %[1]s OR u.phone ILIKE %[1]s)", ph))
	}
	switch {
	case f.Access == "":
	case accessSQL[f.Access] != "":
		conds = append(conds, accessSQL[f.Access])
	case f.Access == auth.RoleSA || f.Access == auth.RoleMRX:
		conds = append(conds, "EXISTS (SELECT 1 FROM platform_roles r WHERE r.user_id = u.id AND r.role = "+arg(f.Access)+")")
	default: // a grantable permission, checked by the handler
		conds = append(conds, "EXISTS (SELECT 1 FROM platform_permissions p WHERE p.user_id = u.id AND p.permission = "+arg(f.Access)+")")
	}
	if c := membershipSQL[f.Membership]; c != "" {
		conds = append(conds, c)
	}
	if f.Status != "" {
		conds = append(conds, "u.status = "+arg(f.Status))
	} else {
		conds = append(conds, "u.status <> 'deleted'") // deleted accounts only under their filter
	}
	where := " FROM users u WHERE " + strings.Join(conds, " AND ")

	out := Page[UserItem]{Items: []UserItem{}, Page: f.Page}
	if err := r.db.QueryRowContext(ctx, "SELECT count(*)"+where, args...).Scan(&out.Total); err != nil {
		return out, err
	}
	out.TotalPages = pages(out.Total)
	rows, err := r.db.QueryContext(ctx, `
		SELECT u.id, u.full_name, u.email, u.phone, u.status, u.created_at,
			COALESCE((SELECT string_agg(role, ',' ORDER BY role) FROM platform_roles pr WHERE pr.user_id = u.id), ''),
			COALESCE((SELECT string_agg(permission, ',' ORDER BY permission) FROM platform_permissions pp WHERE pp.user_id = u.id), ''),
			(SELECT count(*) FROM company_members m WHERE m.user_id = u.id)`+where+`
		ORDER BY u.id DESC LIMIT `+strconv.Itoa(pageSize)+` OFFSET `+arg((f.Page-1)*pageSize), args...)
	if err != nil {
		return out, err
	}
	defer rows.Close()
	for rows.Next() {
		var u UserItem
		var roles, perms string
		if err := rows.Scan(&u.ID, &u.FullName, &u.Email, &u.Phone, &u.Status, &u.CreatedAt, &roles, &perms, &u.CompanyCount); err != nil {
			return out, err
		}
		u.PlatformRoles, u.Permissions = split(roles), split(perms)
		out.Items = append(out.Items, u)
	}
	return out, rows.Err()
}

func (r *Repository) user(ctx context.Context, id int64) (*User, error) {
	u := User{Grants: []Grant{}, History: []GrantEvent{}, Memberships: []Membership{}}
	var del deletionRow
	err := r.db.QueryRowContext(ctx, `
		SELECT u.id, u.full_name, u.email, u.email_verified_at, u.phone, u.phone_verified_at, u.status, u.created_at,
			(SELECT max(last_seen_at) FROM sessions s WHERE s.user_id = u.id),
			(SELECT count(*) FROM sessions s WHERE s.user_id = u.id AND s.expires_at > now() AND s.last_seen_at > now() - interval '7 days'),
			u.deleted_at, u.deleted_by, d.full_name, u.delete_reason, u.status_before_delete
		FROM users u LEFT JOIN users d ON d.id = u.deleted_by WHERE u.id = $1`, id).Scan(
		&u.ID, &u.FullName, &u.Email, &u.EmailVerifiedAt, &u.Phone, &u.PhoneVerifiedAt, &u.Status, &u.CreatedAt, &u.LastSeenAt, &u.Sessions,
		&del.at, &del.by, &del.byName, &del.reason, &del.previous)
	if errors.Is(err, sql.ErrNoRows) {
		return nil, errNotFound
	}
	if err != nil {
		return nil, err
	}
	u.Deletion = del.value()

	rows, err := r.db.QueryContext(ctx, `
		SELECT 'role', role, granted_at FROM platform_roles WHERE user_id = $1
		UNION ALL
		SELECT 'permission', permission, granted_at FROM platform_permissions WHERE user_id = $1
		ORDER BY 1 DESC, 2`, id)
	if err != nil {
		return nil, err
	}
	for rows.Next() {
		var g Grant
		if err := rows.Scan(&g.Kind, &g.Value, &g.GrantedAt); err != nil {
			rows.Close()
			return nil, err
		}
		u.Grants = append(u.Grants, g)
	}
	rows.Close()
	if err := rows.Err(); err != nil {
		return nil, err
	}

	rows, err = r.db.QueryContext(ctx, `
		SELECT a.action, COALESCE(a.details->>'role', a.details->>'permission', a.details->>'to', a.details->>'reason', ''), COALESCE(actor.full_name, ''), a.created_at
		FROM audit_events a LEFT JOIN users actor ON actor.id = a.actor_user_id
		WHERE a.target_user_id = $1 AND a.action IN
			('platform_role.granted', 'platform_role.revoked', 'platform_role.renamed', 'platform_permission.granted', 'platform_permission.revoked',
			 'user.blocked', 'user.unblocked', 'user.sessions_revoked', 'user.deleted', 'user.restored',
			 'user.activated', 'user.updated', 'user.email_change_requested', 'user.email_changed',
			 'user.password_reset_requested', 'user.password_reset')
		ORDER BY a.id DESC LIMIT 50`, id)
	if err != nil {
		return nil, err
	}
	for rows.Next() {
		var e GrantEvent
		if err := rows.Scan(&e.Action, &e.Value, &e.Actor, &e.CreatedAt); err != nil {
			rows.Close()
			return nil, err
		}
		u.History = append(u.History, e)
	}
	rows.Close()
	if err := rows.Err(); err != nil {
		return nil, err
	}

	rows, err = r.db.QueryContext(ctx, `
		SELECT c.id, c.name, m.role, c.status, c.is_demo, v.status, m.created_at
		FROM company_members m
		JOIN companies c ON c.id = m.company_id
		JOIN company_verification v ON v.company_id = c.id
		WHERE m.user_id = $1 ORDER BY c.name, c.id`, id)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	for rows.Next() {
		var m Membership
		if err := rows.Scan(&m.CompanyID, &m.Name, &m.Role, &m.Status, &m.IsDemo, &m.Verification, &m.JoinedAt); err != nil {
			return nil, err
		}
		u.Memberships = append(u.Memberships, m)
	}
	if err := rows.Err(); err != nil {
		return nil, err
	}
	u.PendingLinks, err = auth.PendingLinks(ctx, r.db, id)
	return &u, err
}

const companyColumns = `c.id, c.name, c.bin, c.city, c.is_buyer, c.is_supplier, c.status, c.is_demo, v.status,
	(SELECT count(*) FROM company_members m WHERE m.company_id = c.id)`

const companyFrom = ` FROM companies c JOIN company_verification v ON v.company_id = c.id `

func scanCompany(s interface{ Scan(...any) error }, c *CompanyItem) error {
	return s.Scan(&c.ID, &c.Name, &c.BIN, &c.City, &c.IsBuyer, &c.IsSupplier, &c.Status, &c.IsDemo, &c.Verification, &c.MemberCount)
}

// companies: search and fixed filters; every filter value is a parameter.
func (r *Repository) companies(ctx context.Context, f CompanyFilter) (Page[CompanyItem], error) {
	where := `WHERE ($1 = '' OR c.name ILIKE $2 OR c.bin = $1)
		AND ($3 = '' OR ($3 = 'buyer' AND c.is_buyer) OR ($3 = 'supplier' AND c.is_supplier))
		AND (c.status = $4 OR ($4 = '' AND c.status <> 'deleted'))
		AND ($5 = '' OR v.status = $5)
		AND ($6 = '' OR c.is_demo = ($6 = 'demo'))`
	args := []any{f.Q, like(f.Q), f.Type, f.Status, f.Verification, f.Demo}
	out := Page[CompanyItem]{Items: []CompanyItem{}, Page: f.Page}
	if err := r.db.QueryRowContext(ctx, `SELECT count(*)`+companyFrom+where, args...).Scan(&out.Total); err != nil {
		return out, err
	}
	out.TotalPages = pages(out.Total)
	rows, err := r.db.QueryContext(ctx, `SELECT `+companyColumns+companyFrom+where+`
		ORDER BY c.is_demo, c.name, c.id LIMIT `+strconv.Itoa(pageSize)+` OFFSET $7`, append(args, (f.Page-1)*pageSize)...)
	if err != nil {
		return out, err
	}
	defer rows.Close()
	for rows.Next() {
		var c CompanyItem
		if err := scanCompany(rows, &c); err != nil {
			return out, err
		}
		out.Items = append(out.Items, c)
	}
	return out, rows.Err()
}

func (r *Repository) companyMembers(ctx context.Context, id int64) (*CompanyMembers, error) {
	out := CompanyMembers{Members: []Member{}}
	err := scanCompany(r.db.QueryRowContext(ctx, `SELECT `+companyColumns+companyFrom+`WHERE c.id = $1`, id), &out.Company)
	if errors.Is(err, sql.ErrNoRows) {
		return nil, errNotFound
	}
	if err != nil {
		return nil, err
	}
	rows, err := r.db.QueryContext(ctx, `
		SELECT u.id, u.full_name, m.role, m.created_at FROM company_members m JOIN users u ON u.id = m.user_id
		WHERE m.company_id = $1 ORDER BY m.role DESC, u.full_name, u.id`, id)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	for rows.Next() {
		var m Member
		if err := rows.Scan(&m.UserID, &m.FullName, &m.Role, &m.JoinedAt); err != nil {
			return nil, err
		}
		out.Members = append(out.Members, m)
	}
	return &out, rows.Err()
}

// setCompanyStatus suspends or resumes a company. A suspended company changes
// nothing (companies.Authorize) and shows nothing publicly (public_offers).
// Demo companies belong to the seed. The actor must still hold SA.
func (r *Repository) setCompanyStatus(ctx context.Context, actorID, companyID int64, suspended bool) error {
	status, action := "active", "company.resumed"
	if suspended {
		status, action = "suspended", "company.suspended"
	}
	return database.WithTx(ctx, r.db, func(tx *sql.Tx) error {
		current, demo, err := lockCompany(ctx, tx, actorID, companyID)
		if err != nil {
			return err
		}
		if demo {
			return errDemo
		}
		// Suspending does not touch a deleted company: only "restore" brings it back.
		if current == statusDeleted {
			return errDeleted
		}
		res, err := tx.ExecContext(ctx, `UPDATE companies SET status = $2 WHERE id = $1 AND status <> $2`, companyID, status)
		if err != nil {
			return err
		}
		if n, _ := res.RowsAffected(); n == 0 {
			return nil // already in the requested state
		}
		return audit.Write(ctx, tx, audit.Event{ActorID: actorID, CompanyID: companyID, Action: action})
	})
}

// dashboard counts in one statement, so the figures belong to one moment.
func (r *Repository) dashboard(ctx context.Context) (Dashboard, error) {
	var d Dashboard
	var moderate, categories, brands int
	err := r.db.QueryRowContext(ctx, `
		SELECT
			(SELECT count(*) FROM users WHERE status <> 'deleted'),
			(SELECT count(*) FROM users WHERE status = 'active'),
			(SELECT count(*) FROM users WHERE status = 'blocked'),
			(SELECT count(*) FROM users WHERE status = 'deleted'),
			(SELECT count(*) FROM users WHERE created_at > now() - interval '7 days' AND status <> 'deleted'),
			(SELECT count(*) FROM users u WHERE status <> 'deleted' AND NOT EXISTS (SELECT 1 FROM company_members m WHERE m.user_id = u.id)),
			(SELECT count(*) FROM platform_roles r JOIN users u ON u.id = r.user_id WHERE r.role = 'sa' AND u.status = 'active'),
			(SELECT count(*) FROM platform_roles WHERE role = 'mrx'),
			(SELECT count(*) FROM platform_permissions WHERE permission = 'catalog.moderate'),
			(SELECT count(*) FROM platform_permissions WHERE permission = 'catalog.categories'),
			(SELECT count(*) FROM platform_permissions WHERE permission = 'catalog.brands'),
			(SELECT count(*) FROM companies WHERE NOT is_demo AND status <> 'deleted'),
			(SELECT count(*) FROM companies WHERE NOT is_demo AND status <> 'deleted' AND is_buyer),
			(SELECT count(*) FROM companies WHERE NOT is_demo AND status <> 'deleted' AND is_supplier),
			(SELECT count(*) FROM companies WHERE NOT is_demo AND status <> 'deleted' AND verified_request_id IS NOT NULL),
			(SELECT count(*) FROM companies WHERE NOT is_demo AND status = 'suspended'),
			(SELECT count(*) FROM companies WHERE NOT is_demo AND status = 'deleted'),
			(SELECT count(*) FROM companies WHERE is_demo),
			(SELECT count(*) FROM verification_requests WHERE status = 'in_review'),
			(SELECT count(*) FROM verification_requests WHERE status = 'needs_changes'),
			(SELECT count(*) FROM catalog_requests WHERE status = 'in_review'),
			(SELECT count(*) FROM products WHERE NOT is_demo),
			(SELECT count(*) FROM products WHERE NOT is_demo AND needs_review),
			(SELECT count(*) FROM products WHERE NOT is_demo AND blocked_at IS NOT NULL),
			(SELECT count(*) FROM public_offers),
			(SELECT count(*) FROM products WHERE is_demo)`).Scan(
		&d.Users.Total, &d.Users.Active, &d.Users.Blocked, &d.Users.Deleted, &d.Users.New7d, &d.Users.WithoutCompany,
		&d.Access.SA, &d.Access.MRX, &moderate, &categories, &brands,
		&d.Companies.Total, &d.Companies.Buyers, &d.Companies.Suppliers, &d.Companies.Verified, &d.Companies.Suspended, &d.Companies.Deleted, &d.Companies.Demo,
		&d.Verification.InReview, &d.Verification.NeedsChanges,
		&d.Catalog.Requests, &d.Catalog.Cards, &d.Catalog.NeedsReview, &d.Catalog.Blocked, &d.Catalog.PublicOffers, &d.Catalog.DemoCards)
	d.Access.Permission = map[string]int{auth.PermCatalogModerate: moderate, auth.PermCatalogCategories: categories, auth.PermCatalogBrands: brands}
	return d, err
}

// company returns the SA company card (decision SA14): requisites with the
// names of their reference codes, members with their confirmed contacts,
// verification and catalogue figures. Documents are not here.
func (r *Repository) company(ctx context.Context, id int64) (*CompanyCard, error) {
	out := CompanyCard{Members: []CardMember{}, Invitations: []CardInvitation{}}
	var del deletionRow
	var okedCode, okedKK, okedRU, taxCode, taxKK, taxRU, katoCode, katoKK, katoRU sql.NullString
	err := r.db.QueryRowContext(ctx, `
		SELECT `+companyColumns+`, c.slug, c.legal_form, c.commercial_name,
			c.oked, o.name_kk, o.name_ru, c.vat_payer, c.tax_regime, t.name_kk, t.name_ru,
			c.kato_code, k.name_kk, k.name_ru, c.legal_address, c.actual_address, c.work_phone,
			c.contact_email, c.representative_name, c.contact_position, c.created_at, c.updated_at, v.request_id,
			(SELECT max(id) FROM verification_requests vr WHERE vr.company_id = c.id AND vr.status <> 'draft'),
			(SELECT count(*) FROM offers f WHERE f.supplier_company_id = c.id AND NOT f.is_demo),
			(SELECT count(*) FROM offers f WHERE f.supplier_company_id = c.id AND NOT f.is_demo AND f.owner_state = 'published'),
			(SELECT count(*) FROM public_offers f WHERE f.supplier_company_id = c.id),
			(SELECT count(*) FROM catalog_requests q WHERE q.company_id = c.id AND q.status <> 'draft'),
			(SELECT count(*) FROM catalog_requests q WHERE q.company_id = c.id AND q.status = 'in_review'),
			c.deleted_at, c.deleted_by, d.full_name, c.delete_reason, c.status_before_delete
		`+companyFrom+`
		LEFT JOIN users d ON d.id = c.deleted_by
		LEFT JOIN oked_codes o ON o.code = c.oked
		LEFT JOIN tax_regimes t ON t.code = c.tax_regime
		LEFT JOIN kato_units k ON k.code = c.kato_code
		WHERE c.id = $1`, id).Scan(
		&out.ID, &out.Name, &out.BIN, &out.City, &out.IsBuyer, &out.IsSupplier, &out.Status, &out.IsDemo, &out.Verification, &out.MemberCount,
		&out.Slug, &out.LegalForm, &out.CommercialName,
		&okedCode, &okedKK, &okedRU, &out.VATPayer, &taxCode, &taxKK, &taxRU,
		&katoCode, &katoKK, &katoRU, &out.LegalAddress, &out.ActualAddress, &out.WorkPhone,
		&out.ContactEmail, &out.Representative, &out.ContactPosition, &out.CreatedAt, &out.UpdatedAt, &out.VerificationRequestID,
		&out.SubmittedRequestID, &out.Offers.Total, &out.Offers.Published, &out.Offers.Public,
		&out.CatalogRequests.Total, &out.CatalogRequests.InReview,
		&del.at, &del.by, &del.byName, &del.reason, &del.previous)
	if errors.Is(err, sql.ErrNoRows) {
		return nil, errNotFound
	}
	if err != nil {
		return nil, err
	}
	out.Deletion = del.value()
	out.OKED = named(okedCode, okedKK, okedRU)
	out.TaxRegime = named(taxCode, taxKK, taxRU)
	out.KATO = named(katoCode, katoKK, katoRU)

	rows, err := r.db.QueryContext(ctx, `
		SELECT u.id, u.full_name, u.email, u.phone, u.status, m.role, m.created_at
		FROM company_members m JOIN users u ON u.id = m.user_id
		WHERE m.company_id = $1 ORDER BY m.role DESC, u.full_name, u.id`, id)
	if err != nil {
		return nil, err
	}
	for rows.Next() {
		var m CardMember
		if err := rows.Scan(&m.UserID, &m.FullName, &m.Email, &m.Phone, &m.UserStatus, &m.Role, &m.JoinedAt); err != nil {
			rows.Close()
			return nil, err
		}
		out.Members = append(out.Members, m)
	}
	rows.Close()
	if err := rows.Err(); err != nil {
		return nil, err
	}

	rows, err = r.db.QueryContext(ctx, `
		SELECT i.id, i.contact, i.role, u.full_name, i.invited_by_sa, i.created_at, i.expires_at
		FROM company_invitations i LEFT JOIN users u ON u.id = i.invited_by
		WHERE i.company_id = $1 AND i.status = 'pending' AND i.expires_at > now()
		ORDER BY i.id DESC`, id)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	for rows.Next() {
		var i CardInvitation
		if err := rows.Scan(&i.ID, &i.Contact, &i.Role, &i.InvitedBy, &i.InvitedBySA, &i.CreatedAt, &i.ExpiresAt); err != nil {
			return nil, err
		}
		out.Invitations = append(out.Invitations, i)
	}
	return &out, rows.Err()
}

// named keeps a code without a reference row (an old or retired code) with empty names.
func named(code, kk, ru sql.NullString) *Named {
	if !code.Valid || code.String == "" {
		return nil
	}
	return &Named{Code: code.String, NameKK: kk.String, NameRU: ru.String}
}

// ---- Journal (decision SA15) ----

// auditFilterSQL is the fixed condition each journal source applies to its
// table alias x. Only the alias (a constant) varies; values are parameters:
// $1 user (actor, or target where the source has one), $2 company, $3 from, $4 to.
func auditFilterSQL(x string, hasTarget bool) string {
	user := `x.actor_user_id = $1`
	if hasTarget {
		user = `(x.actor_user_id = $1 OR x.target_user_id = $1)`
	}
	return strings.ReplaceAll(`($1 = 0 OR `+user+`) AND ($2 = 0 OR x.company_id = $2)
		AND ($3::timestamptz IS NULL OR x.created_at >= $3) AND ($4::timestamptz IS NULL OR x.created_at < $4)`, "x.", x+".")
}

// Mirrors: some changes are written to both audit_events and their own event
// table. The journal takes them once, from the table with more context.
const catalogMirrorSQL = `(e.action IN ('catalog.gtin_confirmed', 'catalog.brand_linked')
	OR e.action LIKE 'catalog.request\_%' OR e.action LIKE 'catalog.card\_%')`

// journalSQL unions the sources: $5..$8 switch security, verification,
// catalog and offers on or off. Action names of the event tables get the
// prefix of their source; mirrored audit rows (offer.*, catalog mirrors) are
// skipped. Details of the event tables are rebuilt from plain columns, so
// requisites and prices never leave them.
var journalSQL = `
	SELECT 'security' AS source, e.id, e.created_at, e.action, e.actor_user_id, e.company_id, e.target_user_id, '' AS comment, e.details
	FROM audit_events e
	WHERE $5 AND e.action NOT LIKE 'catalog.%' AND e.action NOT LIKE 'offer.%' AND e.action NOT LIKE 'verification.%'
		AND ` + auditFilterSQL("e", true) + `
	UNION ALL
	SELECT 'verification', e.id, e.created_at, e.action, e.actor_user_id, e.company_id, e.target_user_id, '', e.details
	FROM audit_events e
	WHERE $6 AND e.action LIKE 'verification.%' AND ` + auditFilterSQL("e", true) + `
	UNION ALL
	SELECT 'verification', v.id, v.created_at, 'verification.request_' || v.action, v.actor_user_id, v.company_id, NULL, v.comment,
		jsonb_build_object('request_id', v.request_id, 'submission_no', v.submission_no, 'from', v.from_status, 'to', v.to_status)
	FROM verification_events v
	WHERE $6 AND ` + auditFilterSQL("v", false) + `
	UNION ALL
	SELECT 'catalog', e.id, e.created_at, e.action, e.actor_user_id, e.company_id, e.target_user_id, '', e.details
	FROM audit_events e
	WHERE $7 AND e.action LIKE 'catalog.%' AND NOT ` + catalogMirrorSQL + ` AND ` + auditFilterSQL("e", true) + `
	UNION ALL
	SELECT 'catalog', ce.id, ce.created_at, 'catalog.' || ce.action, ce.actor_user_id, ce.company_id, NULL, ce.comment,
		jsonb_strip_nulls(jsonb_build_object('request_id', ce.request_id, 'submission_no', ce.submission_no, 'product_id', ce.product_id))
	FROM catalog_events ce
	WHERE $7 AND ` + auditFilterSQL("ce", false) + `
	UNION ALL
	SELECT 'offers', o.id, o.created_at, 'offer.' || o.action, o.actor_user_id, o.company_id, NULL, '',
		jsonb_build_object('offer_id', o.offer_id, 'product_id', o.product_id, 'version', o.version)
	FROM offer_events o
	WHERE $8 AND ` + auditFilterSQL("o", false)

// auditDetailKeys are the only detail keys the journal returns, and only with
// scalar values or lists of scalars. Old/new values, requisites, texts typed
// by users and prices are never among them.
var auditDetailKeys = map[string]bool{
	"role": true, "permission": true, "sessions": true, "hidden_offers": true, "type": true, "channel": true,
	"source": true, "offer_id": true, "version": true, "product_id": true, "request_id": true, "submission_no": true, "draft_id": true,
	"brand_id": true, "category_id": true, "name": true, "is_published": true, "cards": true, "brand_names": true,
	"from": true, "to": true, "document_id": true, "filters": true, "page": true,
	// Logical deletion (00021): the reason is typed by the SA and is required by the customer.
	"reason": true, "previous_status": true, "restored_status": true, "invitations_cancelled": true,
	// SA stage 2 (00022): names of changed fields, never their values.
	"fields": true, "scenario": true, "purpose": true, "sent": true, "links_cancelled": true,
}

func cleanDetails(raw []byte) map[string]any {
	out := map[string]any{}
	var in map[string]any
	if json.Unmarshal(raw, &in) != nil {
		return out
	}
	for k, v := range in {
		if !auditDetailKeys[k] || v == nil {
			continue
		}
		switch x := v.(type) {
		case string, float64, bool:
			out[k] = x
		case []any:
			ok := true
			for _, i := range x {
				switch i.(type) {
				case string, float64, bool:
				default:
					ok = false
				}
			}
			if ok {
				out[k] = x
			}
		case map[string]any:
			// Only the filters of audit.viewed: flat strings and numbers.
			if k == "filters" {
				flat := map[string]any{}
				for fk, fv := range x {
					switch fv.(type) {
					case string, float64:
						flat[fk] = fv
					}
				}
				out[k] = flat
			}
		}
	}
	return out
}

func journalArgs(f AuditFilter) []any {
	all := f.Source == ""
	return []any{f.UserID, f.Company, f.From, f.To,
		all || f.Source == SourceSecurity, all || f.Source == SourceVerification,
		all || f.Source == SourceCatalog, f.Source == SourceOffers}
}

const auditPageSize = 50

func (r *Repository) audit(ctx context.Context, f AuditFilter) (Page[AuditEntry], error) {
	out := Page[AuditEntry]{Items: []AuditEntry{}, Page: f.Page}
	args := append(journalArgs(f), f.Action, (f.Page-1)*auditPageSize)
	rows, err := r.db.QueryContext(ctx, `
		WITH j AS (`+journalSQL+`)
		SELECT j.source, j.id, j.created_at, j.action, j.actor_user_id, a.full_name, j.company_id, c.name,
			j.target_user_id, t.full_name, j.comment, j.details::text, count(*) OVER ()
		FROM j
		LEFT JOIN users a ON a.id = j.actor_user_id
		LEFT JOIN companies c ON c.id = j.company_id
		LEFT JOIN users t ON t.id = j.target_user_id
		WHERE ($9 = '' OR j.action = $9)
		ORDER BY j.created_at DESC, j.source, j.id DESC
		LIMIT `+strconv.Itoa(auditPageSize)+` OFFSET $10`, args...)
	if err != nil {
		return out, err
	}
	defer rows.Close()
	for rows.Next() {
		var e AuditEntry
		var actor, company, target sql.NullInt64
		var actorName, companyName, targetName sql.NullString
		var details string
		if err := rows.Scan(&e.Source, &e.ID, &e.CreatedAt, &e.Action, &actor, &actorName, &company, &companyName,
			&target, &targetName, &e.Comment, &details, &out.Total); err != nil {
			return out, err
		}
		e.Actor, e.Company, e.Target = ref(actor, actorName), ref(company, companyName), ref(target, targetName)
		e.Details = cleanDetails([]byte(details))
		out.Items = append(out.Items, e)
	}
	if err := rows.Err(); err != nil {
		return out, err
	}
	out.TotalPages = (out.Total + auditPageSize - 1) / auditPageSize
	return out, nil
}

func ref(id sql.NullInt64, name sql.NullString) *Ref {
	if !id.Valid {
		return nil
	}
	return &Ref{ID: id.Int64, Name: name.String}
}

// auditActions lists the actions present in the journal, for the filter.
func (r *Repository) auditActions(ctx context.Context) ([]AuditAction, error) {
	rows, err := r.db.QueryContext(ctx, `
		WITH j AS (`+journalSQL+`)
		SELECT DISTINCT source, action FROM j ORDER BY source, action`,
		0, 0, nil, nil, true, true, true, true)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	out := []AuditAction{}
	for rows.Next() {
		var a AuditAction
		if err := rows.Scan(&a.Source, &a.Action); err != nil {
			return nil, err
		}
		out = append(out, a)
	}
	return out, rows.Err()
}

// auditViewWindow: the same view (same filters and page) by the same SA is
// written once per window (decision SA15). Changes are never folded like this.
const auditViewWindow = 60

// logView writes audit.viewed for a journal request: the filters, never the
// rows. The SA is checked again in the same transaction.
func (r *Repository) logView(ctx context.Context, actorID int64, filters map[string]any, page int) error {
	d, err := json.Marshal(map[string]any{"filters": filters, "page": page})
	if err != nil {
		return err
	}
	return database.WithTx(ctx, r.db, func(tx *sql.Tx) error {
		ok, err := auth.HasRole(ctx, tx, actorID, auth.RoleSA)
		if err != nil {
			return err
		}
		if !ok {
			return errForbidden
		}
		// One SA's parallel requests are folded too.
		if _, err := tx.ExecContext(ctx, `SELECT pg_advisory_xact_lock(hashtextextended('audit.viewed', $1))`, actorID); err != nil {
			return err
		}
		var seen bool
		if err := tx.QueryRowContext(ctx, `
			SELECT EXISTS (SELECT 1 FROM audit_events WHERE actor_user_id = $1 AND action = 'audit.viewed'
				AND details = $2::jsonb AND created_at > now() - make_interval(secs => $3))`,
			actorID, string(d), auditViewWindow).Scan(&seen); err != nil || seen {
			return err
		}
		return audit.Write(ctx, tx, audit.Event{ActorID: actorID, Action: "audit.viewed",
			Details: map[string]any{"filters": filters, "page": page}})
	})
}

// ---- Settings (decision SA16) ----

// migrationState: the version applied in the database (as Goose counts it:
// the last record of each version decides) and the newest one embedded in
// the binary.
func (r *Repository) migrationState(ctx context.Context, files []string) (applied, expected int64, err error) {
	err = r.db.QueryRowContext(ctx, `
		SELECT COALESCE(max(version_id), 0) FROM (
			SELECT DISTINCT ON (version_id) version_id, is_applied FROM goose_db_version ORDER BY version_id, id DESC
		) v WHERE is_applied`).Scan(&applied)
	for _, f := range files {
		if n, e := strconv.ParseInt(strings.SplitN(f, "_", 2)[0], 10, 64); e == nil && n > expected {
			expected = n
		}
	}
	return applied, expected, err
}

// saSessions lists live sessions opened with the SA code by users who hold SA
// now. No tokens, no addresses: device is the shortened user agent.
func (r *Repository) saSessions(ctx context.Context, currentSession int64) ([]SASession, error) {
	rows, err := r.db.QueryContext(ctx, `
		SELECT u.id, u.full_name, s.user_agent, s.mfa_at, s.last_seen_at, s.id = $1
		FROM sessions s
		JOIN users u ON u.id = s.user_id
		JOIN platform_roles pr ON pr.user_id = u.id AND pr.role = 'sa'
		WHERE s.mfa_at IS NOT NULL AND s.expires_at > now() AND s.last_seen_at > now() - interval '7 days'
		ORDER BY s.last_seen_at DESC, s.id DESC LIMIT 100`, currentSession)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	out := []SASession{}
	for rows.Next() {
		var s SASession
		if err := rows.Scan(&s.UserID, &s.FullName, &s.Device, &s.SignedInAt, &s.LastSeenAt, &s.Current); err != nil {
			return nil, err
		}
		s.Device = device(s.Device)
		out = append(out, s)
	}
	return out, rows.Err()
}

// device keeps a short, readable form of the user agent: browser and system.
func device(ua string) string {
	var browser, system string
	for _, b := range []struct{ key, name string }{
		{"Edg/", "Edge"}, {"OPR/", "Opera"}, {"YaBrowser/", "Yandex"}, {"Firefox/", "Firefox"},
		{"Chrome/", "Chrome"}, {"Safari/", "Safari"},
	} {
		if strings.Contains(ua, b.key) {
			browser = b.name
			break
		}
	}
	for _, s := range []struct{ key, name string }{
		{"Android", "Android"}, {"iPhone", "iOS"}, {"iPad", "iPadOS"}, {"Windows", "Windows"},
		{"Mac OS X", "macOS"}, {"Linux", "Linux"},
	} {
		if strings.Contains(ua, s.key) {
			system = s.name
			break
		}
	}
	switch {
	case browser != "" && system != "":
		return browser + ", " + system
	case browser != "" || system != "":
		return browser + system
	}
	return ""
}
