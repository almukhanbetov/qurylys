package suppliers

import (
	"context"
	"database/sql"
	"errors"
	"strconv"
	"strings"

	"github.com/qurylys/qurylys/backend/internal/offers"
)

type Repository struct{ db *sql.DB }

func NewRepository(db *sql.DB) *Repository { return &Repository{db: db} }

// PublicSupplierSQL is the single rule for a public supplier (alias c): an
// active real company with the supplier direction and a current verification.
// Losing the verification or the direction removes it at once.
const PublicSupplierSQL = `c.is_supplier AND c.status = 'active' AND c.verified_request_id IS NOT NULL AND NOT c.is_demo`

const sortName = "name"

// sortClauses is the only source of ORDER BY text; the request selects a key.
var sortClauses = map[string]string{
	sortName:   "lower(COALESCE(NULLIF(btrim(c.commercial_name), ''), c.name)), c.id",
	"newest":   "vr.decided_at DESC NULLS LAST, c.id DESC",
	"products": "os.products DESC, c.id",
}

// newSQL: the current verification was approved within newDays.
var newSQL = `COALESCE(vr.decided_at > now() - interval '` + strconv.Itoa(newDays) + ` days', FALSE)`

// fromSQL joins to each company its current verification, its region (the
// first two digits of КАТО) and its public offers.
const fromSQL = `
	FROM companies c
	JOIN verification_requests vr ON vr.id = c.verified_request_id
	LEFT JOIN kato_units rg ON rg.code = left(c.kato_code, 2) || '0000000'
	LEFT JOIN LATERAL (
		SELECT count(*) AS products, COALESCE(bool_or(o.delivery_available), FALSE) AS delivery
		FROM ` + offers.PublicView + ` o WHERE o.supplier_company_id = c.id
	) os ON TRUE
	WHERE ` + PublicSupplierSQL

var columnsSQL = `c.id, c.name, NULLIF(btrim(c.commercial_name), ''), NULLIF(btrim(c.city), ''),
	rg.code, rg.name_kk, rg.name_ru, ` + newSQL + `, os.products, os.delivery`

// brandSQL: supplier c works with the published brand b, by a reviewer's
// permission (company_brands) or by a public offer of its goods.
const brandSQL = `b.is_published AND (
	EXISTS (SELECT 1 FROM company_brands cb WHERE cb.company_id = c.id AND cb.brand_id = b.id)
	OR EXISTS (SELECT 1 FROM ` + offers.PublicView + ` o JOIN products p ON p.id = o.product_id
		WHERE o.supplier_company_id = c.id AND p.brand_id = b.id))`

// subtreeSQL: active categories matched by the condition, with all below them.
func subtreeSQL(name, match string) string {
	return name + ` AS (
		SELECT cat.id FROM categories cat WHERE cat.is_active AND ` + match + `
		UNION
		SELECT cat.id FROM categories cat JOIN ` + name + ` t ON cat.parent_id = t.id WHERE cat.is_active
	)`
}

// sellsSQL: supplier c has a public offer in a category of the subtree.
func sellsSQL(subtree string) string {
	return `EXISTS (SELECT 1 FROM ` + offers.PublicView + ` o JOIN products p ON p.id = o.product_id
		WHERE o.supplier_company_id = c.id AND p.category_id IN (SELECT id FROM ` + subtree + `))`
}

func like(q string) string {
	return "%" + strings.NewReplacer(`\`, `\\`, `%`, `\%`, `_`, `\_`).Replace(q) + "%"
}

func scan(row interface{ Scan(...any) error }) (Supplier, error) {
	s := Supplier{Verified: true}
	var code, kk, ru sql.NullString
	if err := row.Scan(&s.ID, &s.Name, &s.CommercialName, &s.City, &code, &kk, &ru, &s.IsNew, &s.ProductCount, &s.Delivery); err != nil {
		return s, err
	}
	if code.Valid {
		s.Region = &Region{Code: code.String, NameKK: kk.String, NameRU: ru.String}
	}
	return s, nil
}

func (r *Repository) list(ctx context.Context, f Filter) (Page, error) {
	out := Page{Items: []Supplier{}, Cities: []string{}, Page: f.Page, PageSize: pageSize}
	with := `WITH RECURSIVE ` +
		subtreeSQL("named", `$1 <> '' AND (cat.name_kk ILIKE $2 OR cat.name_ru ILIKE $2)`) + `, ` +
		subtreeSQL("chosen", `cat.slug = ANY($5::text[])`)
	where := fromSQL + `
		AND ($1 = '' OR c.name ILIKE $2 OR c.commercial_name ILIKE $2
			OR EXISTS (SELECT 1 FROM brands b WHERE b.name ILIKE $2 AND ` + brandSQL + `)
			OR ` + sellsSQL("named") + `)
		AND (cardinality($3::text[]) = 0 OR c.city = ANY($3::text[]))
		AND (cardinality($4::text[]) = 0 OR rg.code = ANY($4::text[]))
		AND (cardinality($5::text[]) = 0 OR ` + sellsSQL("chosen") + `)
		AND ($6::bigint = 0 OR EXISTS (SELECT 1 FROM brands b WHERE b.id = $6::bigint AND ` + brandSQL + `))
		AND (NOT $7::boolean OR ` + newSQL + `)`
	args := []any{f.Q, like(f.Q), f.Cities, f.Regions, f.Categories, f.BrandID, f.New}
	if err := r.db.QueryRowContext(ctx, with+` SELECT count(*)`+where, args...).Scan(&out.Total); err != nil {
		return out, err
	}
	out.TotalPages = (out.Total + pageSize - 1) / pageSize
	rows, err := r.db.QueryContext(ctx, with+` SELECT `+columnsSQL+where+`
		ORDER BY `+sortClauses[f.Sort]+` LIMIT `+strconv.Itoa(pageSize)+` OFFSET $8`, append(args, (f.Page-1)*pageSize)...)
	if err != nil {
		return out, err
	}
	defer rows.Close()
	for rows.Next() {
		s, err := scan(rows)
		if err != nil {
			return out, err
		}
		out.Items = append(out.Items, s)
	}
	if err := rows.Err(); err != nil {
		return out, err
	}
	err = each(ctx, r.db, `SELECT DISTINCT c.city FROM companies c
		WHERE `+PublicSupplierSQL+` AND btrim(COALESCE(c.city, '')) <> '' ORDER BY c.city`, func(rows *sql.Rows) error {
		var c string
		err := rows.Scan(&c)
		out.Cities = append(out.Cities, c)
		return err
	})
	return out, err
}

func each(ctx context.Context, db *sql.DB, query string, read func(*sql.Rows) error) error {
	rows, err := db.QueryContext(ctx, query)
	if err != nil {
		return err
	}
	defer rows.Close()
	for rows.Next() {
		if err := read(rows); err != nil {
			return err
		}
	}
	return rows.Err()
}

func (r *Repository) filters(ctx context.Context) (Filters, error) {
	out := Filters{Regions: []RegionCount{}, Cities: []CityCount{}, Categories: []CategoryCount{}}
	if err := r.db.QueryRowContext(ctx, `SELECT count(*), count(*) FILTER (WHERE `+newSQL+`),
		(SELECT count(DISTINCT product_id) FROM `+offers.PublicView+`)`+fromSQL).
		Scan(&out.Suppliers, &out.New, &out.Products); err != nil {
		return out, err
	}
	if err := each(ctx, r.db, `SELECT rg.code, rg.name_kk, rg.name_ru, count(*)`+fromSQL+` AND rg.code IS NOT NULL
		GROUP BY rg.code, rg.name_kk, rg.name_ru ORDER BY rg.code`, func(rows *sql.Rows) error {
		var v RegionCount
		err := rows.Scan(&v.Code, &v.NameKK, &v.NameRU, &v.Count)
		out.Regions = append(out.Regions, v)
		return err
	}); err != nil {
		return out, err
	}
	if err := each(ctx, r.db, `SELECT c.city, COALESCE(rg.code, ''), count(*)`+fromSQL+` AND btrim(COALESCE(c.city, '')) <> ''
		GROUP BY 1, 2 ORDER BY 1, 2`, func(rows *sql.Rows) error {
		var v CityCount
		err := rows.Scan(&v.City, &v.Region, &v.Count)
		out.Cities = append(out.Cities, v)
		return err
	}); err != nil {
		return out, err
	}
	// Each supplier counts once in a category and in every category above it.
	err := each(ctx, r.db, `WITH RECURSIVE up AS (
			SELECT DISTINCT o.supplier_company_id AS supplier, p.category_id AS id
			FROM `+offers.PublicView+` o JOIN products p ON p.id = o.product_id
			UNION
			SELECT up.supplier, cat.parent_id FROM up JOIN categories cat ON cat.id = up.id WHERE cat.parent_id IS NOT NULL
		)
		SELECT cat.slug, count(*) FROM up JOIN categories cat ON cat.id = up.id
		WHERE cat.is_active GROUP BY cat.slug ORDER BY cat.slug`, func(rows *sql.Rows) error {
		var v CategoryCount
		err := rows.Scan(&v.Slug, &v.Count)
		out.Categories = append(out.Categories, v)
		return err
	})
	return out, err
}

func (r *Repository) get(ctx context.Context, id int64) (*Supplier, error) {
	s, err := scan(r.db.QueryRowContext(ctx, `SELECT `+columnsSQL+fromSQL+` AND c.id = $1`, id))
	if errors.Is(err, sql.ErrNoRows) {
		// The same answer for a missing, hidden, unverified or demo company.
		return nil, errNotFound
	}
	if err != nil {
		return nil, err
	}
	return &s, nil
}
