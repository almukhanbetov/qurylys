package cards

import (
	"context"
	"crypto/rand"
	"database/sql"
	"encoding/json"
	"errors"
	"fmt"
	"maps"
	"slices"
	"strconv"
	"strings"

	"github.com/qurylys/qurylys/backend/internal/audit"
	"github.com/qurylys/qurylys/backend/internal/auth"
	"github.com/qurylys/qurylys/backend/internal/companies"
	"github.com/qurylys/qurylys/backend/internal/database"
	"github.com/qurylys/qurylys/backend/internal/details"
	"github.com/qurylys/qurylys/backend/internal/images"
	"github.com/qurylys/qurylys/backend/internal/offers"
	"github.com/qurylys/qurylys/backend/internal/templates"
)

type Repository struct{ db *sql.DB }

func NewRepository(db *sql.DB) *Repository { return &Repository{db: db} }

// conflictSQL: user $1 is or was in a company with a real offer on card $2, or
// in the company (or is the author) of the request that created it.
const conflictSQL = `(
	EXISTS (SELECT 1 FROM offers o JOIN companies c ON c.id = o.supplier_company_id
		WHERE o.product_id = $2 AND NOT o.is_demo AND ` + companies.InvolvedSQL + `)
	OR EXISTS (SELECT 1 FROM catalog_requests r JOIN companies c ON c.id = r.company_id
		WHERE r.product_id = $2 AND (r.author_user_id = $1 OR ` + companies.InvolvedSQL + `)))`

const itemColumns = `p.id, p.catalog_no, p.name_kk, p.name_ru, p.brand, p.brand_id, p.category_id, cat.name_kk, cat.name_ru,
	p.unit, p.gtin, p.needs_review, p.is_demo, p.blocked_at IS NOT NULL,
	(SELECT count(*) FROM offers o WHERE o.product_id = p.id AND NOT o.is_demo)`

const itemFrom = ` FROM products p JOIN categories cat ON cat.id = p.category_id `

func itemDest(i *Item) []any {
	return []any{&i.ID, &i.CatalogNo, &i.NameKK, &i.NameRU, &i.Brand, &i.BrandID, &i.CategoryID, &i.CategoryKK, &i.CategoryRU,
		&i.Unit, &i.GTIN, &i.NeedsReview, &i.IsDemo, &i.Blocked, &i.Offers}
}

// Fixed conditions; the chosen key never reaches the SQL text.
var stateSQL = map[string]string{
	"needs_review": "p.needs_review AND NOT p.is_demo",
	"reviewed":     "NOT p.needs_review",
	"blocked":      "p.blocked_at IS NOT NULL",
	"no_gtin":      "p.gtin IS NULL",
	"real":         "NOT p.is_demo",
	"demo":         "p.is_demo",
}

func like(q string) string {
	return "%" + strings.NewReplacer(`\`, `\\`, `%`, `\%`, `_`, `\_`).Replace(q) + "%"
}

func isDigits(s string) bool {
	return s != "" && strings.Trim(s, "0123456789") == ""
}

func (r *Repository) list(ctx context.Context, f Filter) (Page, error) {
	conds, args := []string{"TRUE"}, []any{}
	arg := func(v any) string { args = append(args, v); return "$" + strconv.Itoa(len(args)) }
	cte := ""
	if f.Q != "" {
		ph := arg(like(f.Q))
		c := fmt.Sprintf("p.name_kk ILIKE %[1]s OR p.name_ru ILIKE %[1]s OR p.catalog_no ILIKE %[1]s OR p.mpn ILIKE %[1]s", ph)
		if d := strings.NewReplacer(" ", "", "-", "").Replace(f.Q); isDigits(d) && len(d) <= 14 {
			c += " OR p.gtin = lpad(" + arg(d) + ", 14, '0')"
		}
		conds = append(conds, "("+c+")")
	}
	if f.CategoryID > 0 {
		cte = `WITH RECURSIVE subtree AS (
			SELECT id FROM categories WHERE id = ` + arg(f.CategoryID) + `
			UNION ALL SELECT c.id FROM categories c JOIN subtree t ON c.parent_id = t.id) `
		conds = append(conds, "p.category_id IN (SELECT id FROM subtree)")
	}
	switch f.Brand {
	case "":
	case "none":
		conds = append(conds, "p.brand_id IS NULL")
	default:
		id, _ := strconv.ParseInt(f.Brand, 10, 64) // validated by the handler
		conds = append(conds, "p.brand_id = "+arg(id))
	}
	if c := stateSQL[f.State]; c != "" {
		conds = append(conds, c)
	}
	where := " WHERE " + strings.Join(conds, " AND ")

	out := Page{Items: []Item{}, Page: f.Page}
	if err := r.db.QueryRowContext(ctx, cte+"SELECT count(*)"+itemFrom+where, args...).Scan(&out.Total); err != nil {
		return out, err
	}
	out.TotalPages = (out.Total + pageSize - 1) / pageSize
	rows, err := r.db.QueryContext(ctx, cte+"SELECT "+itemColumns+itemFrom+where+
		" ORDER BY p.is_demo, p.needs_review DESC, p.id DESC LIMIT "+strconv.Itoa(pageSize)+" OFFSET "+arg((f.Page-1)*pageSize), args...)
	if err != nil {
		return out, err
	}
	defer rows.Close()
	for rows.Next() {
		var i Item
		if err := rows.Scan(itemDest(&i)...); err != nil {
			return out, err
		}
		out.Items = append(out.Items, i)
	}
	return out, rows.Err()
}

var cardColumns = itemColumns + `, p.description_kk, p.description_ru, p.attributes, p.gtin_source_kind, p.gtin_source,
	p.gtin_confirmed_at, p.blocked_at, p.block_reason, p.version, p.updated_at, p.no_gtin_reason,
	(SELECT min(id) FROM catalog_requests r WHERE r.product_id = p.id AND r.kind = 'new'), ` + details.Columns("p") + `, ` + images.OfProduct.SQL("p.id")

func scanCard(row *sql.Row) (*Card, error) {
	var c Card
	var attrs []byte
	err := row.Scan(slices.Concat(itemDest(&c.Item), []any{&c.DescriptionKK, &c.DescriptionRU, &attrs, &c.GTINSourceKind, &c.GTINSource,
		&c.GTINConfirmedAt, &c.BlockedAt, &c.BlockReason, &c.Version, &c.UpdatedAt, &c.NoGTINReason, &c.RequestID},
		c.Details.Dest(), []any{&c.ImageIDs})...)
	if errors.Is(err, sql.ErrNoRows) {
		return nil, errNotFound
	}
	if err != nil {
		return nil, err
	}
	c.Attributes = attrs
	return &c, nil
}

func (r *Repository) get(ctx context.Context, p auth.Principal, id int64) (*Card, error) {
	c, err := scanCard(r.db.QueryRowContext(ctx, `SELECT `+cardColumns+itemFrom+`WHERE p.id = $1`, id))
	if err != nil {
		return nil, err
	}
	if err := r.db.QueryRowContext(ctx, `
		SELECT count(*) FILTER (WHERE NOT is_demo),
			count(*) FILTER (WHERE NOT is_demo AND owner_state = 'draft'),
			count(*) FILTER (WHERE NOT is_demo AND owner_state = 'published'),
			count(*) FILTER (WHERE NOT is_demo AND owner_state = 'hidden'),
			count(*) FILTER (WHERE is_demo)
		FROM offers WHERE product_id = $1`, id).Scan(
		&c.OfferStats.Total, &c.OfferStats.Draft, &c.OfferStats.Published, &c.OfferStats.Hidden, &c.OfferStats.Demo); err != nil {
		return nil, err
	}
	if err := r.db.QueryRowContext(ctx, `SELECT `+conflictSQL, p.UserID, id).Scan(&c.Conflict); err != nil {
		return nil, err
	}
	if c.Characteristics, err = templates.ProductValues(ctx, r.db, id); err != nil {
		return nil, err
	}
	if err := r.related(ctx, c); err != nil {
		return nil, err
	}
	rows, err := r.db.QueryContext(ctx, `
		SELECT id, action, actor_name, comment, details, created_at FROM catalog_events
		WHERE product_id = $1 ORDER BY id DESC LIMIT 100`, id)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	c.Events = []Event{}
	for rows.Next() {
		var e Event
		var d []byte
		if err := rows.Scan(&e.ID, &e.Action, &e.Actor, &e.Comment, &d, &e.CreatedAt); err != nil {
			return nil, err
		}
		e.Details = d
		c.Events = append(c.Events, e)
	}
	return c, rows.Err()
}

// related reads the company of the creating request, the suppliers and the
// open change requests of card c.
func (r *Repository) related(ctx context.Context, c *Card) error {
	if c.RequestID != nil {
		if err := r.db.QueryRowContext(ctx, `
			SELECT co.name FROM catalog_requests r JOIN companies co ON co.id = r.company_id WHERE r.id = $1`, *c.RequestID).Scan(&c.RequestCompany); err != nil {
			return err
		}
	}
	rows, err := r.db.QueryContext(ctx, `
		SELECT o.id, c.id, c.name, o.owner_state, EXISTS (SELECT 1 FROM `+offers.PublicView+` po WHERE po.id = o.id), o.updated_at
		FROM offers o
		JOIN companies c ON c.id = o.supplier_company_id
		WHERE o.product_id = $1 AND NOT o.is_demo
		ORDER BY c.name, o.id LIMIT 200`, c.ID)
	if err != nil {
		return err
	}
	defer rows.Close()
	c.Suppliers = []Supplier{}
	for rows.Next() {
		var s Supplier
		if err := rows.Scan(&s.OfferID, &s.CompanyID, &s.CompanyName, &s.OwnerState, &s.Public, &s.UpdatedAt); err != nil {
			return err
		}
		c.Suppliers = append(c.Suppliers, s)
	}
	if err := rows.Err(); err != nil {
		return err
	}
	rows, err = r.db.QueryContext(ctx, `
		SELECT r.id, r.status, co.name, r.submitted_at FROM catalog_requests r JOIN companies co ON co.id = r.company_id
		WHERE r.kind = 'change' AND r.target_product_id = $1 AND r.status IN ('in_review', 'needs_changes')
		ORDER BY r.id`, c.ID)
	if err != nil {
		return err
	}
	defer rows.Close()
	c.Changes = []ChangeRequest{}
	for rows.Next() {
		var x ChangeRequest
		if err := rows.Scan(&x.ID, &x.Status, &x.CompanyName, &x.SubmittedAt); err != nil {
			return err
		}
		c.Changes = append(c.Changes, x)
	}
	return rows.Err()
}

// editor re-checks the permission inside the transaction (a revocation takes
// effect at once).
func editor(ctx context.Context, tx *sql.Tx, p auth.Principal) error {
	ok, err := auth.HasPermission(ctx, tx, p.UserID, auth.PermCatalogModerate)
	if err != nil {
		return err
	}
	if !ok {
		return errForbidden
	}
	return nil
}

// locked is a card under FOR UPDATE: it waits for offers being created on it
// (they hold FOR SHARE), so the count of linked offers is final.
type locked struct {
	Card
	linked bool
}

func lockCard(ctx context.Context, tx *sql.Tx, p auth.Principal, id int64, version int) (*locked, error) {
	if err := editor(ctx, tx, p); err != nil {
		return nil, err
	}
	if _, err := tx.ExecContext(ctx, `SELECT 1 FROM products WHERE id = $1 FOR UPDATE`, id); err != nil {
		return nil, err
	}
	c, err := scanCard(tx.QueryRowContext(ctx, `SELECT `+cardColumns+itemFrom+`WHERE p.id = $1`, id))
	if err != nil {
		return nil, err
	}
	if c.IsDemo {
		return nil, errDemo
	}
	var conflict bool
	if err := tx.QueryRowContext(ctx, `SELECT `+conflictSQL, p.UserID, id).Scan(&conflict); err != nil {
		return nil, err
	}
	if conflict {
		return nil, errConflict
	}
	if c.Version != version {
		return nil, errStale
	}
	if c.Characteristics, err = templates.ProductValues(ctx, tx, id); err != nil {
		return nil, err
	}
	return &locked{Card: *c, linked: c.Offers > 0}, nil
}

func writeEvent(ctx context.Context, tx *sql.Tx, p auth.Principal, productID int64, action, comment string, details map[string]any) error {
	d, err := json.Marshal(details)
	if err != nil {
		return err
	}
	if _, err := tx.ExecContext(ctx, `
		INSERT INTO catalog_events (product_id, actor_user_id, actor_name, action, comment, details)
		SELECT $1, u.id, u.full_name, $3, $4, $5::jsonb FROM users u WHERE u.id = $2`,
		productID, p.UserID, action, comment, string(d)); err != nil {
		return fmt.Errorf("catalog event: %w", err)
	}
	return audit.Write(ctx, tx, audit.Event{ActorID: p.UserID, Action: "catalog." + action,
		Details: map[string]any{"product_id": productID}})
}

func checkRefs(ctx context.Context, tx *sql.Tx, f Fields) error {
	var category, brand bool
	if err := tx.QueryRowContext(ctx, `
		SELECT EXISTS (SELECT 1 FROM categories WHERE id = $1 AND is_active),
			$2::bigint IS NULL OR EXISTS (SELECT 1 FROM brands WHERE id = $2)`, f.CategoryID, f.BrandID).Scan(&category, &brand); err != nil {
		return err
	}
	if !category {
		return errCategory
	}
	if !brand {
		return errBrand
	}
	return nil
}

func (r *Repository) create(ctx context.Context, p auth.Principal, n card) (id int64, err error) {
	err = database.WithTx(ctx, r.db, func(tx *sql.Tx) error {
		if err := editor(ctx, tx, p); err != nil {
			return err
		}
		id, err = insert(ctx, tx, p, n, 0)
		return err
	})
	return id, err
}

// insert adds a new card in tx; draft (0 = none) is the draft it is published
// from, whose photos it may take.
func insert(ctx context.Context, tx *sql.Tx, p auth.Principal, n card, draft int64) (int64, error) {
	f, g, noGTIN := n.f, n.g, n.noGTIN
	if err := checkRefs(ctx, tx, f); err != nil {
		return 0, err
	}
	checked, err := templates.CheckProduct(ctx, tx, templates.Product{CategoryID: f.CategoryID, Unit: f.Unit, Values: f.Characteristics, NoGTIN: noGTIN != ""})
	if err != nil {
		return 0, err
	}
	f.Characteristics = checked.Values
	var id int64
	err = tx.QueryRowContext(ctx, `
		INSERT INTO products (category_id, slug, name_kk, name_ru, description_kk, description_ru, brand_id, unit,
			gtin, gtin_source_kind, gtin_source, gtin_confirmed_at, gtin_confirmed_by,
			no_gtin_reason, no_gtin_confirmed_at, no_gtin_confirmed_by, needs_review)
		VALUES ($1, $2, $3, $4, $5, $6, $7, $8,
			NULLIF($9, ''), NULLIF($10, ''), NULLIF($11, ''), CASE WHEN $13 = '' THEN now() END, CASE WHEN $13 = '' THEN $12::bigint END,
			NULLIF($13, ''), CASE WHEN $13 <> '' THEN now() END, CASE WHEN $13 <> '' THEN $12::bigint END, FALSE) RETURNING id`,
		f.CategoryID, "p-"+strings.ToLower(rand.Text()), f.NameKK, f.NameRU, f.DescriptionKK, f.DescriptionRU, f.BrandID, f.Unit,
		g.GTIN, g.SourceKind, g.Source, p.UserID, noGTIN).Scan(&id)
	if database.UniqueViolation(err) == "products_gtin_key" {
		return 0, errGTINExists
	}
	if err != nil {
		return 0, err
	}
	if err := checked.Save(ctx, tx, id); err != nil {
		return 0, err
	}
	if err := saveDetails(ctx, tx, id, *f.Details); err != nil {
		return 0, err
	}
	if err := images.OfProduct.SetFrom(ctx, tx, p.UserID, id, f.ImageIDs, images.OfDraft, draft); err != nil {
		return 0, err
	}
	event := map[string]any{"new": f}
	if noGTIN == "" {
		event["gtin"] = g
	} else {
		event["no_gtin_reason"] = noGTIN
	}
	if draft != 0 {
		event["draft_id"] = draft
	}
	return id, writeEvent(ctx, tx, p, id, "card_created", "", event)
}

func saveDetails(ctx context.Context, tx *sql.Tx, id int64, d details.Details) error {
	_, err := tx.ExecContext(ctx, `UPDATE products SET (`+details.Names+`) = ROW($2, $3, $4, $5::bigint, $6::bigint, $7::integer, $8::integer, $9::integer, $10) WHERE id = $1`,
		append([]any{id}, d.Args()...)...)
	return err
}

// changes lists the edited fields as old and new values.
func changes(c *locked, f Fields) (old, new map[string]any) {
	old, new = map[string]any{}, map[string]any{}
	add := func(k string, a, b any) {
		if a != b {
			old[k], new[k] = a, b
		}
	}
	add("category_id", c.CategoryID, f.CategoryID)
	add("name_kk", c.NameKK, f.NameKK)
	add("name_ru", c.NameRU, f.NameRU)
	add("description_kk", c.DescriptionKK, f.DescriptionKK)
	add("description_ru", c.DescriptionRU, f.DescriptionRU)
	add("unit", c.Unit, f.Unit)
	var a, b int64
	if c.BrandID != nil {
		a = *c.BrandID
	}
	if f.BrandID != nil {
		b = *f.BrandID
	}
	add("brand_id", a, b)
	return old, new
}

// changedValues adds the changed characteristics to old and new by their codes.
// It reports whether nothing was changed or removed, only filled in: that is
// all a card with supplier offers allows (N3).
func changedValues(before, after templates.Values, old, new map[string]any) (onlyFilled bool) {
	onlyFilled = true
	for code, v := range before {
		if after[code] != v {
			old[code], new[code] = v, after[code]
			onlyFilled = false
		}
	}
	for code, v := range after {
		if _, ok := before[code]; !ok {
			old[code], new[code] = "", v
		}
	}
	return onlyFilled
}

// edit is a planned change of a card: what changes, as old and new values, and
// the checked characteristics. Nothing is written until apply.
type edit struct {
	f        Fields
	old, new map[string]any
	checked  *templates.Checked
	photos   bool
	kind     string // correction, or cosmetic while the card has supplier offers
}

// planEdit applies N3 and the template of the category to f against card c.
// It is the single rule for an editor's change and a supplier's change request.
func planEdit(ctx context.Context, tx *sql.Tx, c *locked, f Fields) (*edit, error) {
	e := &edit{f: f}
	e.old, e.new = changes(c, f)
	// Characteristics are checked when they or the category change; other
	// edits of a card that an older template or none describes stay possible.
	_, moved := e.new["category_id"]
	_, unit := e.new["unit"]
	if _, brand := e.new["brand_id"]; c.linked && (moved || unit || (brand && c.BrandID != nil)) {
		return nil, errLocked
	}
	if e.f.Characteristics == nil {
		e.f.Characteristics = c.Characteristics
	}
	var err error
	if moved || !maps.Equal(e.f.Characteristics, c.Characteristics) {
		if e.checked, err = templates.CheckProduct(ctx, tx, templates.Product{CategoryID: f.CategoryID, Unit: f.Unit,
			Values: e.f.Characteristics, NoGTIN: c.NoGTINReason != nil}); err != nil {
			return nil, err
		}
		filled := changedValues(c.Characteristics, e.checked.Values, e.old, e.new)
		if c.linked && !filled {
			return nil, errLocked
		}
	} else if unit {
		if err := templates.CheckUnit(ctx, tx, f.CategoryID, f.Unit); err != nil {
			return nil, err
		}
	}
	if f.Details != nil {
		if filled := details.Changes(c.Details, *f.Details, e.old, e.new); c.linked && !filled {
			return nil, errLocked
		}
	}
	// A photo describes the product and is not its identity: it may be
	// replaced on a card with offers too, the history keeps the numbers.
	e.photos = f.ImageIDs != nil && !slices.Equal(f.ImageIDs, c.ImageIDs)
	if e.photos {
		e.old["image_ids"], e.new["image_ids"] = c.ImageIDs, f.ImageIDs
	}
	if len(e.new) == 0 {
		return nil, errNoChange
	}
	e.kind = "correction"
	if c.linked {
		e.kind = "cosmetic"
		if !sameNumbers(c.NameKK, f.NameKK) || !sameNumbers(c.NameRU, f.NameRU) {
			return nil, errIdentity
		}
	}
	if err := checkRefs(ctx, tx, f); err != nil {
		return nil, err
	}
	if _, ok := e.old["brand_id"]; ok && c.Brand != nil {
		e.old["brand"] = *c.Brand // the text shown before, also for unlinked cards
	}
	return e, nil
}

// apply writes a planned edit; setImages links the new photos.
func (e *edit) apply(ctx context.Context, tx *sql.Tx, id int64, setImages func() error) error {
	f := e.f
	if _, err := tx.ExecContext(ctx, `
		UPDATE products SET category_id = $2, name_kk = $3, name_ru = $4, description_kk = $5, description_ru = $6,
			brand_id = $7, brand = CASE WHEN $7::bigint IS NULL AND brand_id IS NOT NULL THEN NULL ELSE brand END, unit = $8
		WHERE id = $1`, id, f.CategoryID, f.NameKK, f.NameRU, f.DescriptionKK, f.DescriptionRU, f.BrandID, f.Unit); err != nil {
		return err
	}
	if e.checked != nil {
		if err := e.checked.Save(ctx, tx, id); err != nil {
			return err
		}
	}
	if f.Details != nil {
		if err := saveDetails(ctx, tx, id, *f.Details); err != nil {
			return err
		}
	}
	if e.photos {
		return setImages()
	}
	return nil
}

// update applies N3: with supplier offers only cosmetic changes are allowed.
func (r *Repository) update(ctx context.Context, p auth.Principal, id int64, version int, f Fields, reason string) error {
	return database.WithTx(ctx, r.db, func(tx *sql.Tx) error {
		c, err := lockCard(ctx, tx, p, id, version)
		if err != nil {
			return err
		}
		if f.Details != nil {
			f.Details.KeepModel(c.Details)
		}
		e, err := planEdit(ctx, tx, c, f)
		if err != nil {
			return err
		}
		if err := e.apply(ctx, tx, id, func() error { return images.OfProduct.Set(ctx, tx, p.UserID, id, f.ImageIDs) }); err != nil {
			return err
		}
		return writeEvent(ctx, tx, p, id, "card_edited", reason, map[string]any{"kind": e.kind, "old": e.old, "new": e.new})
	})
}

// Change is a supplier's change request as the card sees it.
type Change struct {
	RequestID int64
	Company   string
	// Version is the version of the card the request was written against.
	Version int
	Fields  Fields
}

// CheckChange tells a supplier, on submission, whether the moderator could
// apply the change: the same rules as ApplyChange, without the moderator's
// permission and without writing anything.
func CheckChange(ctx context.Context, tx *sql.Tx, productID int64, ch Change) error {
	f, err := ch.Fields.clean()
	if err != nil {
		return err
	}
	c, err := scanCard(tx.QueryRowContext(ctx, `SELECT `+cardColumns+itemFrom+`WHERE p.id = $1`, productID))
	if err != nil {
		return err
	}
	switch {
	case c.IsDemo:
		return errDemo
	case c.Version != ch.Version:
		return ErrCardChanged
	}
	if c.Characteristics, err = templates.ProductValues(ctx, tx, productID); err != nil {
		return err
	}
	_, err = planEdit(ctx, tx, &locked{Card: *c, linked: c.Offers > 0}, f)
	return err
}

// ApplyChange applies an approved change request to its card by the rules of
// an editor's change (N3); the moderator's permission and conflict of interest
// are checked as for update. The photos of the request replace the card's.
func ApplyChange(ctx context.Context, tx *sql.Tx, p auth.Principal, productID int64, ch Change, reason string) error {
	f, err := ch.Fields.clean()
	if err != nil {
		return err
	}
	c, err := lockCard(ctx, tx, p, productID, ch.Version)
	if errors.Is(err, errStale) {
		return ErrCardChanged
	}
	if err != nil {
		return err
	}
	e, err := planEdit(ctx, tx, c, f)
	if err != nil {
		return err
	}
	if err := e.apply(ctx, tx, productID, func() error { return images.ReplaceFromRequest(ctx, tx, ch.RequestID, productID) }); err != nil {
		return err
	}
	return writeEvent(ctx, tx, p, productID, "card_edited", reason, map[string]any{"kind": e.kind, "old": e.old, "new": e.new,
		"request_id": ch.RequestID, "company": ch.Company})
}

// confirmGTIN records a checked GTIN with its source and marks the card
// reviewed. A card with offers keeps its GTIN (R11); old cards get one only
// from a real source (C4).
func (r *Repository) confirmGTIN(ctx context.Context, p auth.Principal, id int64, version int, g GTIN, reason string) error {
	return database.WithTx(ctx, r.db, func(tx *sql.Tx) error {
		c, err := lockCard(ctx, tx, p, id, version)
		if err != nil {
			return err
		}
		if c.linked && c.GTIN != nil && *c.GTIN != g.GTIN {
			return errLocked
		}
		_, err = tx.ExecContext(ctx, `
			UPDATE products SET gtin = $2, gtin_source_kind = $3, gtin_source = $4, gtin_confirmed_at = now(),
				gtin_confirmed_by = $5, needs_review = FALSE,
				no_gtin_reason = NULL, no_gtin_confirmed_at = NULL, no_gtin_confirmed_by = NULL WHERE id = $1`, id, g.GTIN, g.SourceKind, g.Source, p.UserID)
		if database.UniqueViolation(err) == "products_gtin_key" {
			return errGTINExists
		}
		if err != nil {
			return err
		}
		return writeEvent(ctx, tx, p, id, "card_gtin_confirmed", reason, map[string]any{
			"old": map[string]any{"gtin": c.GTIN, "source_kind": c.GTINSourceKind, "source": c.GTINSource, "needs_review": c.NeedsReview},
			"new": g})
	})
}

// setBlocked: R6. Offers are not touched; the card's offers cannot be published
// while it is blocked, and public pages do not show it.
func (r *Repository) setBlocked(ctx context.Context, p auth.Principal, id int64, version int, block bool, reason string) error {
	return database.WithTx(ctx, r.db, func(tx *sql.Tx) error {
		c, err := lockCard(ctx, tx, p, id, version)
		if err != nil {
			return err
		}
		if block == c.Blocked {
			if block {
				return errBlocked
			}
			return errNotBlocked
		}
		if block {
			_, err = tx.ExecContext(ctx, `UPDATE products SET blocked_at = now(), block_reason = $2, blocked_by = $3 WHERE id = $1`, id, reason, p.UserID)
		} else {
			_, err = tx.ExecContext(ctx, `UPDATE products SET blocked_at = NULL, block_reason = NULL, blocked_by = NULL WHERE id = $1`, id)
		}
		if err != nil {
			return err
		}
		action := "card_unblocked"
		if block {
			action = "card_blocked"
		}
		return writeEvent(ctx, tx, p, id, action, reason, map[string]any{"offers": c.Offers})
	})
}
