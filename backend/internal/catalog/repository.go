package catalog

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
	"github.com/qurylys/qurylys/backend/internal/brands"
	"github.com/qurylys/qurylys/backend/internal/cards"
	"github.com/qurylys/qurylys/backend/internal/companies"
	"github.com/qurylys/qurylys/backend/internal/database"
	"github.com/qurylys/qurylys/backend/internal/details"
	"github.com/qurylys/qurylys/backend/internal/httpx"
	"github.com/qurylys/qurylys/backend/internal/images"
	"github.com/qurylys/qurylys/backend/internal/selleroffers"
	"github.com/qurylys/qurylys/backend/internal/templates"
)

type Repository struct{ db *sql.DB }

func NewRepository(db *sql.DB) *Repository { return &Repository{db: db} }

var columns = `r.id, r.status, r.submission_no, r.category_id, r.name_kk, r.name_ru, r.brand, r.brand_id, r.unit,
	r.description_kk, r.description_ru, r.gtin, r.gtin_source_kind, r.gtin_source,
	COALESCE(cat.name_kk, ''), COALESCE(cat.name_ru, ''), r.gtin_confirmed_at IS NOT NULL, r.comment,
	r.product_id, p.catalog_no, r.submitted_at, r.decided_at, r.updated_at, r.company_id, c.name, r.author_user_id,
	r.no_gtin_reason, r.no_gtin_confirmed_at IS NOT NULL, r.characteristics, r.template_version_id, ` + details.Columns("r") + `, ` + images.OfRequest.SQL("r.id") + `,
	r.kind, r.target_product_id, r.target_version`

const from = ` FROM catalog_requests r
	JOIN companies c ON c.id = r.company_id
	LEFT JOIN categories cat ON cat.id = r.category_id
	LEFT JOIN products p ON p.id = COALESCE(r.product_id, r.target_product_id) `

// conflictSQL: user $1 wrote the request, or is or was involved in its company.
const conflictSQL = `(r.author_user_id = $1 OR ` + companies.InvolvedSQL + `)`

func dest(r *Request) []any {
	r.Details, r.NoGTINReason = &details.Details{}, new(string)
	return slices.Concat([]any{&r.ID, &r.Status, &r.SubmissionNo, &r.CategoryID, &r.NameKK, &r.NameRU, &r.Brand, &r.BrandID, &r.Unit,
		&r.DescriptionKK, &r.DescriptionRU, &r.GTIN, &r.SourceKind, &r.Source,
		&r.CategoryKK, &r.CategoryRU, &r.GTINConfirmed, &r.Comment,
		&r.ProductID, &r.CatalogNo, &r.SubmittedAt, &r.DecidedAt, &r.UpdatedAt, &r.companyID, &r.companyName, &r.authorID,
		r.NoGTINReason, &r.NoGTINConfirmed, &r.Characteristics, &r.version}, r.Details.Dest(), []any{&r.ImageIDs, &r.Kind, &r.TargetProductID, &r.targetVersion})
}

func one(row *sql.Row) (*Request, error) {
	var r Request
	err := row.Scan(dest(&r)...)
	if errors.Is(err, sql.ErrNoRows) {
		return nil, errNotFound
	}
	if err != nil {
		return nil, fmt.Errorf("catalog request: %w", err)
	}
	return &r, nil
}

func ownRequest(ctx context.Context, q database.Querier, companyID, id int64) (*Request, error) {
	return one(q.QueryRowContext(ctx, `SELECT `+columns+from+`WHERE r.id = $1 AND r.company_id = $2`, id, companyID))
}

func writeEvent(ctx context.Context, tx *sql.Tx, r *Request, actorID int64, action, comment string, details any) error {
	d, err := json.Marshal(details)
	if err != nil || details == nil {
		d = []byte("{}")
	}
	if _, err := tx.ExecContext(ctx, `
		INSERT INTO catalog_events (request_id, company_id, product_id, submission_no, actor_user_id, actor_name, action, comment, details)
		SELECT $1, $2, $3, $4, u.id, u.full_name, $6, $7, $8::jsonb FROM users u WHERE u.id = $5`,
		r.ID, r.companyID, r.ProductID, r.SubmissionNo, actorID, action, comment, string(d)); err != nil {
		return fmt.Errorf("catalog event: %w", err)
	}
	return nil
}

func (r *Repository) events(ctx context.Context, requestID int64, forCompany bool) ([]Event, error) {
	rows, err := r.db.QueryContext(ctx, `
		SELECT id, submission_no, action,
			CASE WHEN $2 AND action IN ('gtin_confirmed', 'no_gtin_confirmed', 'changes_requested', 'approved', 'rejected') THEN '' ELSE actor_name END,
			comment, created_at
		FROM catalog_events WHERE request_id = $1 ORDER BY id DESC LIMIT 200`, requestID, forCompany)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	out := []Event{}
	for rows.Next() {
		var e Event
		if err := rows.Scan(&e.ID, &e.SubmissionNo, &e.Action, &e.Actor, &e.Comment, &e.CreatedAt); err != nil {
			return nil, err
		}
		out = append(out, e)
	}
	return out, rows.Err()
}

func (r *Repository) companyList(ctx context.Context, p auth.Principal, companyID int64) ([]Request, error) {
	if _, err := companies.Authorize(ctx, r.db, p, companyID, true, false); err != nil {
		return nil, err
	}
	rows, err := r.db.QueryContext(ctx, `SELECT `+columns+from+`WHERE r.company_id = $1 ORDER BY r.id DESC LIMIT 200`, companyID)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	out := []Request{}
	for rows.Next() {
		var x Request
		if err := rows.Scan(dest(&x)...); err != nil {
			return nil, err
		}
		out = append(out, x)
	}
	return out, rows.Err()
}

func (r *Repository) companyGet(ctx context.Context, p auth.Principal, companyID, id int64) (*CompanyRequest, error) {
	if _, err := companies.Authorize(ctx, r.db, p, companyID, true, false); err != nil {
		return nil, err
	}
	req, err := ownRequest(ctx, r.db, companyID, id)
	if err != nil {
		return nil, err
	}
	if req.Attributes, err = templates.Describe(ctx, r.db, req.version, req.CategoryID, req.Characteristics); err != nil {
		return nil, err
	}
	out := &CompanyRequest{Request: *req}
	var offer sql.Null[[]byte]
	if err := r.db.QueryRowContext(ctx, `
		SELECT (SELECT input FROM catalog_request_offers WHERE request_id = $1),
			(SELECT id FROM offers WHERE product_id = $2 AND supplier_company_id = $3 AND NOT is_demo)`,
		id, req.ProductID, companyID).Scan(&offer, &out.OfferID); err != nil {
		return nil, err
	}
	out.Offer = offer.V
	if out.Target, out.CardChanged, err = target(ctx, r.db, req); err != nil {
		return nil, err
	}
	out.Events, err = r.events(ctx, id, true)
	return out, err
}

// target reads the card of a change request as it is now; changed: the card
// changed after the request was written. Nil for a request for a new card.
func target(ctx context.Context, q database.Querier, req *Request) (*Target, bool, error) {
	if req.Kind != KindChange || req.TargetProductID == nil {
		return nil, false, nil
	}
	t := &Target{}
	var version *int64
	err := q.QueryRowContext(ctx, `
		SELECT p.id, p.catalog_no, p.category_id, cat.name_kk, cat.name_ru, p.name_kk, p.name_ru, p.brand, p.brand_id, p.unit,
			p.description_kk, p.description_ru, p.gtin, p.version, p.template_version_id,
			(SELECT count(*) FROM offers o WHERE o.product_id = p.id AND NOT o.is_demo), `+details.Columns("p")+`, `+images.OfProduct.SQL("p.id")+`
		FROM products p JOIN categories cat ON cat.id = p.category_id WHERE p.id = $1`, *req.TargetProductID).Scan(
		slices.Concat([]any{&t.ID, &t.CatalogNo, &t.CategoryID, &t.CategoryKK, &t.CategoryRU, &t.NameKK, &t.NameRU, &t.Brand, &t.BrandID, &t.Unit,
			&t.DescriptionKK, &t.DescriptionRU, &t.GTIN, &t.Version, &version, &t.Offers}, t.Details.Dest(), []any{&t.ImageIDs})...)
	if err != nil {
		return nil, false, fmt.Errorf("change request card: %w", err)
	}
	if t.Characteristics, err = templates.ProductValues(ctx, q, t.ID); err != nil {
		return nil, false, err
	}
	if t.Attributes, err = templates.Describe(ctx, q, version, &t.CategoryID, t.Characteristics); err != nil {
		return nil, false, err
	}
	return t, req.targetVersion == nil || *req.targetVersion != t.Version, nil
}

// authorizeSupplier locks the company: only its owner, only while it is a supplier.
func authorizeSupplier(ctx context.Context, tx *sql.Tx, p auth.Principal, companyID int64) error {
	if _, err := companies.Authorize(ctx, tx, p, companyID, true, true); err != nil {
		return err
	}
	var ok bool
	if err := tx.QueryRowContext(ctx, `SELECT is_supplier FROM companies WHERE id = $1`, companyID).Scan(&ok); err != nil {
		return err
	}
	if !ok {
		return errNotSupplier
	}
	return nil
}

// chooseBrand checks the brand of a new or changed request: a brand chosen by
// id, or a text that names a brand, must be permitted to the company
// (company_brands). The text is then the brand's name. No brand is allowed.
// prev is the stored request: its brand, even one without a permission (older
// requests), is kept while the supplier changes other fields.
func chooseBrand(ctx context.Context, tx *sql.Tx, companyID int64, f *Fields, prev *Fields) error {
	if prev != nil {
		same := f.BrandID == nil && f.Brand == prev.Brand
		if f.BrandID != nil && prev.BrandID != nil && *f.BrandID == *prev.BrandID {
			same = true
		}
		if same {
			f.Brand, f.BrandID = prev.Brand, prev.BrandID
			return nil
		}
	}
	switch {
	case f.BrandID != nil:
		name, err := brands.AllowedByID(ctx, tx, companyID, *f.BrandID)
		if err != nil {
			return err
		}
		f.Brand = name
	case f.Brand != "":
		id, name, err := brands.AllowedByName(ctx, tx, companyID, f.Brand)
		if err != nil {
			return err
		}
		f.BrandID, f.Brand = &id, name
	}
	return nil
}

func checkCategory(ctx context.Context, tx *sql.Tx, id *int64) error {
	if id == nil {
		return nil
	}
	var ok bool
	if err := tx.QueryRowContext(ctx, `SELECT EXISTS (SELECT 1 FROM categories WHERE id = $1 AND is_active)`, *id).Scan(&ok); err != nil {
		return err
	}
	if !ok {
		return errCategory
	}
	return nil
}

// ownGTIN: another unfinished request of the company has the GTIN (K2A.2). A
// supplier should finish that one: two would be two cards of one product.
func ownGTIN(ctx context.Context, q database.Querier, companyID, id int64, gtin *string) error {
	if gtin == nil {
		return nil
	}
	var taken bool
	if err := q.QueryRowContext(ctx, `
		SELECT EXISTS (SELECT 1 FROM catalog_requests WHERE company_id = $1 AND gtin = $2 AND id <> $3
			AND status IN ('draft', 'in_review', 'needs_changes'))`, companyID, *gtin, id).Scan(&taken); err != nil {
		return err
	}
	if taken {
		return errOwnGTIN
	}
	return nil
}

func gtinTaken(ctx context.Context, q database.Querier, gtin *string) error {
	if gtin == nil {
		return nil
	}
	var taken bool
	if err := q.QueryRowContext(ctx, `SELECT EXISTS (SELECT 1 FROM products WHERE gtin = $1)`, *gtin).Scan(&taken); err != nil {
		return err
	}
	if taken {
		return errGTINExists
	}
	return nil
}

func (r *Repository) create(ctx context.Context, p auth.Principal, companyID int64, f Input) (id int64, err error) {
	err = database.WithTx(ctx, r.db, func(tx *sql.Tx) error {
		if err := authorizeSupplier(ctx, tx, p, companyID); err != nil {
			return err
		}
		var open int
		if err := tx.QueryRowContext(ctx, `
			SELECT count(*) FROM catalog_requests WHERE company_id = $1 AND status IN ('draft', 'in_review', 'needs_changes')`, companyID).Scan(&open); err != nil {
			return err
		}
		if open >= maxOpen {
			return errTooMany
		}
		if f.TargetProductID != nil {
			id, err = createChange(ctx, tx, p, companyID, *f.TargetProductID)
			return err
		}
		if err := checkCategory(ctx, tx, f.CategoryID); err != nil {
			return err
		}
		if err := gtinTaken(ctx, tx, f.GTIN); err != nil {
			return err
		}
		if err := ownGTIN(ctx, tx, companyID, 0, f.GTIN); err != nil {
			return err
		}
		if err := chooseBrand(ctx, tx, companyID, &f.Fields, nil); err != nil {
			return err
		}
		if f.Details == nil {
			f.Details = &details.Details{}
		}
		if err := tx.QueryRowContext(ctx, `
			INSERT INTO catalog_requests (company_id, author_user_id, category_id, name_kk, name_ru, brand, brand_id, unit, description_kk, description_ru, gtin, gtin_source_kind, gtin_source,
				no_gtin_reason, characteristics, `+details.Names+`)
			VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11, $12, $13, $14, $15::jsonb, $16, $17, $18, $19, $20, $21, $22, $23, $24) RETURNING id`,
			append([]any{companyID, p.UserID, f.CategoryID, f.NameKK, f.NameRU, f.Brand, f.BrandID, f.Unit, f.DescriptionKK, f.DescriptionRU, f.GTIN, f.SourceKind, f.Source,
				f.noGTIN(), f.Characteristics}, f.Details.Args()...)...).Scan(&id); err != nil {
			return fmt.Errorf("create catalog request: %w", err)
		}
		if err := images.OfRequest.Set(ctx, tx, p.UserID, id, f.ImageIDs); err != nil {
			return err
		}
		if err := saveOffer(ctx, tx, id, f); err != nil {
			return err
		}
		return writeEvent(ctx, tx, &Request{ID: id, companyID: companyID}, p.UserID, "created", "", nil)
	})
	return id, err
}

// createChange starts a change request of card productID from the card as it
// is now: its fields, characteristics, details and photos. Only a company that
// offers the card or may sell its brand proposes changes (ChangeAllowedSQL).
func createChange(ctx context.Context, tx *sql.Tx, p auth.Principal, companyID, productID int64) (int64, error) {
	var allowed bool
	err := tx.QueryRowContext(ctx, `SELECT `+selleroffers.ChangeAllowedSQL+` FROM products p WHERE p.id = $2 AND p.is_active`,
		companyID, productID).Scan(&allowed)
	if errors.Is(err, sql.ErrNoRows) {
		return 0, errNotFound
	}
	if err != nil {
		return 0, err
	}
	if !allowed {
		return 0, errChangeDenied
	}
	values, err := templates.ProductValues(ctx, tx, productID)
	if err != nil {
		return 0, err
	}
	var id int64
	err = tx.QueryRowContext(ctx, `
		INSERT INTO catalog_requests (company_id, author_user_id, kind, target_product_id, target_version, category_id, name_kk, name_ru,
			brand, brand_id, unit, description_kk, description_ru, characteristics, `+details.Names+`)
		SELECT $1, $2, 'change', p.id, p.version, p.category_id, p.name_kk, p.name_ru,
			COALESCE(p.brand, ''), p.brand_id, p.unit, p.description_kk, p.description_ru, $4::jsonb, `+details.Columns("p")+`
		FROM products p WHERE p.id = $3 RETURNING id`, companyID, p.UserID, productID, values).Scan(&id)
	if database.UniqueViolation(err) == "catalog_requests_one_open_change" {
		return 0, errChangeOpen
	}
	if err != nil {
		return 0, fmt.Errorf("create change request: %w", err)
	}
	if err := images.CopyToRequest(ctx, tx, productID, id); err != nil {
		return 0, err
	}
	return id, writeEvent(ctx, tx, &Request{ID: id, companyID: companyID}, p.UserID, "created", "", map[string]any{"target_product_id": productID})
}

// change is a change request as cards applies it.
func (r *Request) change() cards.Change {
	f := cards.Fields{NameKK: r.NameKK, NameRU: r.NameRU, DescriptionKK: r.DescriptionKK, DescriptionRU: r.DescriptionRU,
		BrandID: r.BrandID, Unit: r.Unit, Characteristics: r.Characteristics, Details: r.Details, ImageIDs: r.ImageIDs}
	if r.CategoryID != nil {
		f.CategoryID = *r.CategoryID
	}
	if f.ImageIDs == nil {
		f.ImageIDs = images.IDs{}
	}
	var version int
	if r.targetVersion != nil {
		version = *r.targetVersion
	}
	return cards.Change{RequestID: r.ID, Company: r.companyName, Version: version, Fields: f}
}

func editable(ctx context.Context, tx *sql.Tx, p auth.Principal, companyID, id int64) (*Request, error) {
	if err := authorizeSupplier(ctx, tx, p, companyID); err != nil {
		return nil, err
	}
	req, err := ownRequest(ctx, tx, companyID, id)
	if err != nil {
		return nil, err
	}
	if req.Status != StatusDraft && req.Status != StatusNeedsChanges {
		return nil, errNotEditable
	}
	return req, nil
}

func (r *Repository) update(ctx context.Context, p auth.Principal, companyID, id int64, f Input) error {
	return database.WithTx(ctx, r.db, func(tx *sql.Tx) error {
		req, err := editable(ctx, tx, p, companyID, id)
		if err != nil {
			return err
		}
		if req.Kind == KindChange {
			// The GTIN of a card changes only by a moderator's confirmation;
			// an offer of an existing card is made in the offers section.
			if f.GTIN != nil || f.noGTIN() != "" {
				return httpx.Invalid("gtin", "a change request does not change the GTIN")
			}
			if len(f.Offer) > 0 && string(f.Offer) != "null" {
				return errChangeNoOffer
			}
			f.SourceKind, f.Source, f.NoGTINReason, f.Offer = nil, "", new(string), nil
		}
		if err := checkCategory(ctx, tx, f.CategoryID); err != nil {
			return err
		}
		if err := gtinTaken(ctx, tx, f.GTIN); err != nil {
			return err
		}
		if err := ownGTIN(ctx, tx, companyID, id, f.GTIN); err != nil {
			return err
		}
		if err := chooseBrand(ctx, tx, companyID, &f.Fields, &req.Fields); err != nil {
			return err
		}
		if f.Characteristics == nil {
			f.Characteristics = req.Characteristics
		}
		if f.NoGTINReason == nil && f.GTIN == nil {
			f.NoGTINReason = req.NoGTINReason
		}
		if f.Details == nil {
			f.Details = req.Details
		}
		f.Details.KeepModel(*req.Details)
		_, err = tx.ExecContext(ctx, `
			UPDATE catalog_requests SET category_id = $2, name_kk = $3, name_ru = $4, brand = $5, brand_id = $6, unit = $7,
				description_kk = $8, description_ru = $9, gtin = $10, gtin_source_kind = $11, gtin_source = $12,
				no_gtin_reason = $13, characteristics = $14::jsonb, template_version_id = NULL,
				(`+details.Names+`) = ROW($15, $16, $17, $18::bigint, $19::bigint, $20::integer, $21::integer, $22::integer, $23)
			WHERE id = $1`,
			append([]any{id, f.CategoryID, f.NameKK, f.NameRU, f.Brand, f.BrandID, f.Unit, f.DescriptionKK, f.DescriptionRU, f.GTIN, f.SourceKind, f.Source,
				f.noGTIN(), f.Characteristics}, f.Details.Args()...)...)
		if err != nil {
			return err
		}
		if f.ImageIDs != nil {
			if err := images.OfRequest.Set(ctx, tx, p.UserID, id, f.ImageIDs); err != nil {
				return err
			}
		}
		return saveOffer(ctx, tx, id, f)
	})
}

// saveOffer keeps the offer drafted with the request. It is checked as soon as
// the category and the unit are known, and again on submission.
func saveOffer(ctx context.Context, tx *sql.Tx, id int64, f Input) error {
	if len(f.Offer) == 0 {
		return nil
	}
	if string(f.Offer) == "null" {
		_, err := tx.ExecContext(ctx, `DELETE FROM catalog_request_offers WHERE request_id = $1`, id)
		return err
	}
	in, err := selleroffers.ParseDraft(f.Offer)
	if err != nil {
		return err
	}
	if f.CategoryID != nil && f.Unit != "" {
		if in, err = selleroffers.CheckDraft(ctx, tx, *f.CategoryID, f.Unit, in); err != nil {
			return err
		}
	}
	raw, err := json.Marshal(in)
	if err != nil {
		return err
	}
	_, err = tx.ExecContext(ctx, `
		INSERT INTO catalog_request_offers (request_id, input) VALUES ($1, $2::jsonb)
		ON CONFLICT (request_id) DO UPDATE SET input = EXCLUDED.input, updated_at = now()`, id, string(raw))
	return err
}

func draftedOffer(ctx context.Context, tx *sql.Tx, id int64) (*selleroffers.Input, error) {
	var raw []byte
	err := tx.QueryRowContext(ctx, `SELECT input FROM catalog_request_offers WHERE request_id = $1`, id).Scan(&raw)
	if errors.Is(err, sql.ErrNoRows) {
		return nil, nil
	}
	if err != nil {
		return nil, err
	}
	in, err := selleroffers.ParseDraft(raw)
	return &in, err
}

// createOffer turns the drafted offer into a draft of the author's company. An
// offer that no longer fits (its article is taken meanwhile, the company is no
// longer a supplier) does not hold the card back: the draft stays with the
// request and the supplier finishes it by hand.
func createOffer(ctx context.Context, tx *sql.Tx, req *Request) error {
	in, err := draftedOffer(ctx, tx, req.ID)
	if err != nil || in == nil {
		return err
	}
	if _, err := tx.ExecContext(ctx, `SAVEPOINT drafted_offer`); err != nil {
		return err
	}
	_, err = selleroffers.CreateDraft(ctx, tx, req.authorID, req.companyID, *req.ProductID, *in)
	var refused *httpx.AppError
	if errors.As(err, &refused) {
		_, err = tx.ExecContext(ctx, `ROLLBACK TO SAVEPOINT drafted_offer`)
		return err
	}
	if err != nil {
		return err
	}
	_, err = tx.ExecContext(ctx, `DELETE FROM catalog_request_offers WHERE request_id = $1`, req.ID)
	return err
}

// submission is what the journal keeps of a submitted request.
type submission struct {
	Fields
	TemplateVersion *int64 `json:"template_version_id"`
}

func (r *Repository) submit(ctx context.Context, p auth.Principal, companyID, id int64) error {
	return database.WithTx(ctx, r.db, func(tx *sql.Tx) error {
		req, err := editable(ctx, tx, p, companyID, id)
		if err != nil {
			return err
		}
		if err := req.Fields.complete(req.Kind == KindChange); err != nil {
			return err
		}
		if req.Kind == KindChange {
			// The rules of the moderator's change, checked now so that the
			// supplier learns of a refusal before the moderator does.
			if err := cards.CheckChange(ctx, tx, *req.TargetProductID, req.change()); err != nil {
				return err
			}
			return submitted(ctx, tx, p, req)
		}
		if err := req.Fields.completeNew(); err != nil {
			return err
		}
		offer, err := draftedOffer(ctx, tx, id)
		if err != nil {
			return err
		}
		if offer != nil {
			if _, err := selleroffers.CheckDraft(ctx, tx, *req.CategoryID, req.Unit, *offer); err != nil {
				return err
			}
		}
		checked, err := templates.CheckProduct(ctx, tx, templates.Product{CategoryID: *req.CategoryID, Unit: req.Unit,
			Values: req.Characteristics, NoGTIN: req.noGTIN() != ""})
		if err != nil {
			return err
		}
		if err := gtinTaken(ctx, tx, req.GTIN); err != nil {
			return err
		}
		if err := ownGTIN(ctx, tx, companyID, id, req.GTIN); err != nil {
			return err
		}
		req.Characteristics, req.version = checked.Values, checked.Version
		return submitted(ctx, tx, p, req)
	})
}

func submitted(ctx context.Context, tx *sql.Tx, p auth.Principal, req *Request) error {
	if _, err := tx.ExecContext(ctx, `
		UPDATE catalog_requests SET status = 'in_review', submission_no = submission_no + 1,
			submitted_at = now(), decided_at = NULL, comment = '', characteristics = $2::jsonb, template_version_id = $3
		WHERE id = $1`, req.ID, req.Characteristics, req.version); err != nil {
		return err
	}
	req.SubmissionNo++
	return writeEvent(ctx, tx, req, p.UserID, "submitted", "", submission{req.Fields, req.version})
}

func (r *Repository) list(ctx context.Context, p auth.Principal, status string, page int) (ListPage, error) {
	out := ListPage{Items: []ListItem{}, Page: page}
	rows, err := r.db.QueryContext(ctx, `SELECT `+columns+`, `+conflictSQL+`, count(*) OVER ()`+from+`
		WHERE r.status <> 'draft' AND ($2 = '' OR r.status = $2)
		ORDER BY (r.status = 'in_review') DESC, CASE WHEN r.status = 'in_review' THEN r.submitted_at END ASC, r.updated_at DESC, r.id DESC
		LIMIT $3 OFFSET $4`, p.UserID, status, pageSize, (page-1)*pageSize)
	if err != nil {
		return out, err
	}
	defer rows.Close()
	for rows.Next() {
		var i ListItem
		if err := rows.Scan(append(dest(&i.Request), &i.Conflict, &out.Total)...); err != nil {
			return out, err
		}
		i.CompanyName = i.companyName
		out.Items = append(out.Items, i)
	}
	out.TotalPages = (out.Total + pageSize - 1) / pageSize
	return out, rows.Err()
}

// reviewable returns a submitted request the moderator has no conflict with.
// While the supplier is correcting it, the draft changes stay private.
func reviewable(ctx context.Context, q database.Querier, p auth.Principal, id int64) (*Request, error) {
	req, err := one(q.QueryRowContext(ctx, `SELECT `+columns+from+`WHERE r.id = $1 AND r.status <> 'draft'`, id))
	if err != nil {
		return nil, err
	}
	var conflict bool
	if err := q.QueryRowContext(ctx, `SELECT `+conflictSQL+from+`WHERE r.id = $2`, p.UserID, id).Scan(&conflict); err != nil {
		return nil, err
	}
	if conflict {
		return nil, errConflict
	}
	return req, nil
}

func (r *Repository) review(ctx context.Context, p auth.Principal, id int64) (*Review, error) {
	req, err := reviewable(ctx, r.db, p, id)
	if err != nil {
		return nil, err
	}
	if req.Status == StatusNeedsChanges {
		// Show what was submitted, not the supplier's unfinished edits.
		var raw []byte
		if err := r.db.QueryRowContext(ctx, `
			SELECT details FROM catalog_events WHERE request_id = $1 AND action = 'submitted' ORDER BY id DESC LIMIT 1`, id).Scan(&raw); err != nil {
			return nil, err
		}
		var s submission
		if err := json.Unmarshal(raw, &s); err != nil {
			return nil, err
		}
		f := s.Fields
		if f.Details == nil { // submitted before migration 00025
			f.Details = &details.Details{}
		}
		if f.ImageIDs == nil {
			f.ImageIDs = images.IDs{}
		}
		if f.NoGTINReason == nil {
			f.NoGTINReason = new(string)
		}
		req.Fields, req.version = f, s.TemplateVersion
		if err := r.db.QueryRowContext(ctx, `SELECT name_kk, name_ru FROM categories WHERE id = $1`, f.CategoryID).Scan(&req.CategoryKK, &req.CategoryRU); err != nil {
			return nil, err
		}
	}
	if req.Attributes, err = templates.Describe(ctx, r.db, req.version, req.CategoryID, req.Characteristics); err != nil {
		return nil, err
	}
	v := &Review{Request: *req, CompanyName: req.companyName, Similar: []SimilarProduct{}}
	if req.Kind == KindChange {
		// The card exists: the moderator compares it with the change, not
		// with similar cards.
		if v.Target, v.CardChanged, err = target(ctx, r.db, req); err != nil {
			return nil, err
		}
		v.Events, err = r.events(ctx, id, false)
		return v, err
	}
	if err := r.db.QueryRowContext(ctx, `
		SELECT confirmed_source_kind, confirmed_source,
			(SELECT count(*) FROM catalog_requests o WHERE o.gtin = $2 AND o.status = 'in_review' AND o.id <> $1)
		FROM catalog_requests WHERE id = $1`, id, req.GTIN).Scan(&v.ConfirmedKind, &v.ConfirmedSource, &v.SameGTINRequests); err != nil {
		return nil, err
	}
	rows, err := r.db.QueryContext(ctx, `
		SELECT id, catalog_no, name_kk, name_ru, brand, gtin, COALESCE(gtin = $1, FALSE), is_demo FROM products
		WHERE gtin = $1 OR similarity(name_kk, $2) > 0.3 OR similarity(name_ru, $3) > 0.3
		ORDER BY COALESCE(gtin = $1, FALSE) DESC, greatest(similarity(name_kk, $2), similarity(name_ru, $3)) DESC, id LIMIT 10`,
		req.GTIN, req.NameKK, req.NameRU)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	for rows.Next() {
		var s SimilarProduct
		if err := rows.Scan(&s.ID, &s.CatalogNo, &s.NameKK, &s.NameRU, &s.Brand, &s.GTIN, &s.SameGTIN, &s.IsDemo); err != nil {
			return nil, err
		}
		v.Similar = append(v.Similar, s)
	}
	if err := rows.Err(); err != nil {
		return nil, err
	}
	v.Events, err = r.events(ctx, id, false)
	return v, err
}

// lockForModeration serialises moderators and the owner on the company row, then
// re-checks the permission, the conflict and the exact submission.
func lockForModeration(ctx context.Context, tx *sql.Tx, p auth.Principal, id int64, submissionNo int) (*Request, error) {
	var companyID int64
	err := tx.QueryRowContext(ctx, `SELECT company_id FROM catalog_requests WHERE id = $1 AND status <> 'draft'`, id).Scan(&companyID)
	if errors.Is(err, sql.ErrNoRows) {
		return nil, errNotFound
	}
	if err != nil {
		return nil, err
	}
	if _, err := tx.ExecContext(ctx, `SELECT 1 FROM companies WHERE id = $1 FOR UPDATE`, companyID); err != nil {
		return nil, err
	}
	ok, err := auth.HasPermission(ctx, tx, p.UserID, auth.PermCatalogModerate)
	if err != nil {
		return nil, err
	}
	if !ok {
		return nil, errNotFound
	}
	req, err := reviewable(ctx, tx, p, id)
	if err != nil {
		return nil, err
	}
	if req.Status != StatusInReview || req.SubmissionNo != submissionNo {
		return nil, errStale
	}
	return req, nil
}

func auditAction(ctx context.Context, tx *sql.Tx, p auth.Principal, req *Request, action string) error {
	return audit.Write(ctx, tx, audit.Event{ActorID: p.UserID, CompanyID: req.companyID, Action: action,
		Details: map[string]any{"request_id": req.ID, "submission_no": req.SubmissionNo}})
}

func (r *Repository) confirmGTIN(ctx context.Context, p auth.Principal, id int64, submissionNo int, kind, source string) error {
	return database.WithTx(ctx, r.db, func(tx *sql.Tx) error {
		req, err := lockForModeration(ctx, tx, p, id, submissionNo)
		if err != nil {
			return err
		}
		if req.Kind == KindChange || req.GTIN == nil {
			return httpx.Invalid("gtin", "the request has no GTIN")
		}
		if err := gtinTaken(ctx, tx, req.GTIN); err != nil {
			return err
		}
		if _, err := tx.ExecContext(ctx, `
			UPDATE catalog_requests SET confirmed_source_kind = $2, confirmed_source = $3, gtin_confirmed_at = now(), gtin_confirmed_by = $4
			WHERE id = $1`, id, kind, source, p.UserID); err != nil {
			return err
		}
		if err := auditAction(ctx, tx, p, req, "catalog.gtin_confirmed"); err != nil {
			return err
		}
		return writeEvent(ctx, tx, req, p.UserID, "gtin_confirmed", source,
			map[string]any{"gtin": req.GTIN, "source_kind": kind, "source": source})
	})
}

func (r *Repository) confirmNoGTIN(ctx context.Context, p auth.Principal, id int64, submissionNo int) error {
	return database.WithTx(ctx, r.db, func(tx *sql.Tx) error {
		req, err := lockForModeration(ctx, tx, p, id, submissionNo)
		if err != nil {
			return err
		}
		if req.Kind == KindChange || req.noGTIN() == "" {
			return httpx.Invalid("no_gtin_reason", "the request has no reason to confirm")
		}
		if _, err := tx.ExecContext(ctx, `
			UPDATE catalog_requests SET no_gtin_confirmed_at = now(), no_gtin_confirmed_by = $2 WHERE id = $1`, id, p.UserID); err != nil {
			return err
		}
		if err := auditAction(ctx, tx, p, req, "catalog.no_gtin_confirmed"); err != nil {
			return err
		}
		return writeEvent(ctx, tx, req, p.UserID, "no_gtin_confirmed", req.noGTIN(), nil)
	})
}

func (r *Repository) decide(ctx context.Context, p auth.Principal, id int64, submissionNo int, status, action, comment string) error {
	return database.WithTx(ctx, r.db, func(tx *sql.Tx) error {
		req, err := lockForModeration(ctx, tx, p, id, submissionNo)
		if err != nil {
			return err
		}
		if status == StatusApproved && req.Kind == KindChange {
			if err := req.Fields.complete(true); err != nil {
				return err
			}
			reason := comment
			if reason == "" {
				reason = fmt.Sprintf("catalog request %d", req.ID)
			}
			if err := cards.ApplyChange(ctx, tx, p, *req.TargetProductID, req.change(), reason); err != nil {
				return err
			}
			req.ProductID = req.TargetProductID
		} else if status == StatusApproved {
			if !req.GTINConfirmed && !req.NoGTINConfirmed {
				return errUnconfirmed
			}
			if err := req.Fields.complete(false); err != nil {
				return err
			}
			if err := checkCategory(ctx, tx, req.CategoryID); err != nil {
				return err
			}
			// Publishes the shared card; the supplier's drafted offer stays a draft.
			var productID int64
			err := tx.QueryRowContext(ctx, `
				INSERT INTO products (category_id, slug, name_kk, name_ru, description_kk, description_ru, brand, brand_id, unit,
					gtin, gtin_source_kind, gtin_source, gtin_confirmed_at, gtin_confirmed_by,
					no_gtin_reason, no_gtin_confirmed_at, no_gtin_confirmed_by, needs_review, `+details.Names+`)
				SELECT category_id, $2, name_kk, name_ru, description_kk, description_ru, NULLIF(brand, ''),
					COALESCE(brand_id, (SELECT b.id FROM brands b WHERE lower(b.name) = lower(regexp_replace(btrim(catalog_requests.brand), '\s+', ' ', 'g')))), unit,
					gtin, confirmed_source_kind, confirmed_source, gtin_confirmed_at, gtin_confirmed_by,
					NULLIF(no_gtin_reason, ''), no_gtin_confirmed_at, no_gtin_confirmed_by, FALSE, `+details.Names+`
				FROM catalog_requests WHERE id = $1 RETURNING id`, id, "p-"+strings.ToLower(rand.Text())).Scan(&productID)
			if database.UniqueViolation(err) == "products_gtin_key" {
				return errGTINExists
			}
			if err != nil {
				return fmt.Errorf("create product: %w", err)
			}
			// By the version the request was submitted with: a newer template does not send it back.
			checked, err := templates.AtVersion(ctx, tx, req.version, req.Characteristics)
			if err != nil {
				return err
			}
			if err := checked.Save(ctx, tx, productID); err != nil {
				return err
			}
			if err := images.CopyToProduct(ctx, tx, id, productID); err != nil {
				return err
			}
			req.ProductID = &productID
			if err := createOffer(ctx, tx, req); err != nil {
				return err
			}
		}
		if _, err := tx.ExecContext(ctx, `
			UPDATE catalog_requests SET status = $2, comment = $3, decided_at = now(), product_id = $4 WHERE id = $1`,
			id, status, comment, req.ProductID); err != nil {
			return err
		}
		if err := auditAction(ctx, tx, p, req, "catalog.request_"+action); err != nil {
			return err
		}
		return writeEvent(ctx, tx, req, p.UserID, action, comment, nil)
	})
}

// gtinCheck tells the owner of a supplier, before submitting, where the GTIN
// already is: a card (named only when a supplier can offer it) and the
// company's own unfinished request. Other companies' requests stay private.
func (r *Repository) gtinCheck(ctx context.Context, p auth.Principal, companyID int64, g string) (*GTINCheck, error) {
	if _, err := companies.Authorize(ctx, r.db, p, companyID, true, false); err != nil {
		return nil, err
	}
	out := &GTINCheck{GTIN: g}
	var c GTINCard
	var name struct{ kk, ru sql.NullString }
	err := r.db.QueryRowContext(ctx, `
		SELECT p.id, p.catalog_no, `+selleroffers.UsableCardSQL+`,
			EXISTS (SELECT 1 FROM offers o WHERE o.product_id = p.id AND o.supplier_company_id = $2 AND NOT o.is_demo),
			p.name_kk, p.name_ru
		FROM products p JOIN categories cat ON cat.id = p.category_id WHERE p.gtin = $1`, g, companyID).Scan(
		&c.ID, &c.CatalogNo, &c.Usable, &c.HasOffer, &name.kk, &name.ru)
	switch {
	case errors.Is(err, sql.ErrNoRows):
	case err != nil:
		return nil, err
	default:
		if c.Usable || c.HasOffer {
			c.NameKK, c.NameRU = &name.kk.String, &name.ru.String
		}
		out.Card = &c
	}
	var q GTINRequest
	err = r.db.QueryRowContext(ctx, `
		SELECT id, status FROM catalog_requests WHERE company_id = $1 AND gtin = $2 AND status IN ('draft', 'in_review', 'needs_changes')
		ORDER BY id LIMIT 1`, companyID, g).Scan(&q.ID, &q.Status)
	switch {
	case errors.Is(err, sql.ErrNoRows):
	case err != nil:
		return nil, err
	default:
		out.Request = &q
	}
	return out, nil
}

// allowedBrands lists the brands the company may choose; members read it.
func (r *Repository) allowedBrands(ctx context.Context, p auth.Principal, companyID int64) ([]brands.Allowed, error) {
	if _, err := companies.Authorize(ctx, r.db, p, companyID, true, false); err != nil {
		return nil, err
	}
	return brands.AllowedList(ctx, r.db, companyID)
}
