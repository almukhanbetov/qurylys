package products

import (
	"context"
	"database/sql"
	"encoding/json"
	"errors"
	"fmt"
	"slices"
	"strconv"
	"strings"

	"github.com/qurylys/qurylys/backend/internal/details"
	"github.com/qurylys/qurylys/backend/internal/offers"
	"github.com/qurylys/qurylys/backend/internal/suppliers"
)

var ErrNotFound = errors.New("not found")

type Repository struct {
	db *sql.DB
}

func NewRepository(db *sql.DB) *Repository { return &Repository{db: db} }

// sortClauses is the only source of ORDER BY text. User input selects a key;
// it is never concatenated into SQL. Every clause ends with p.id so paging is stable.
var sortClauses = map[Sort]string{
	SortNewest:    "p.created_at DESC, p.id DESC",
	SortPriceAsc:  "os.min_price_tiyn ASC NULLS LAST, p.id ASC",
	SortPriceDesc: "os.min_price_tiyn DESC NULLS LAST, p.id DESC",
	SortOffers:    "COALESCE(os.offer_count, 0) DESC, p.id DESC",
}

// PublicCardSQL is the single rule for a card shown on public pages (alias p
// for products, cat for its category). Brand pages use it too.
const PublicCardSQL = `p.is_active AND p.blocked_at IS NULL AND cat.is_active`

// publicBrandIDSQL is the brand of card p as public pages see it: only a
// published brand (A9). A hidden brand leaves the card with its brand text and
// no link to a brand page.
const publicBrandIDSQL = `(SELECT pb.id FROM brands pb WHERE pb.id = p.brand_id AND pb.is_published)`

// statsJoin adds the price "from" and the number of offers per card (os) and
// the same for demo offers (ds). Real offers come only from offers.PublicView,
// demo ones only from offers.DemoCondition; both count the retail level in
// stock (offers.RetailInStock). supplier is a placeholder for a supplier id or
// "" for all suppliers; a supplier page has no demo offers. docs/catalog.md.
func statsJoin(supplier string) string {
	real, demo := "", ""
	if supplier != "" {
		real, demo = " AND o.supplier_company_id = "+supplier, " AND FALSE"
	}
	return `
	LEFT JOIN LATERAL (
		SELECT MIN(o.price_tiyn) AS min_price_tiyn, COUNT(*) AS offer_count, SUM(o.stock_quantity) AS stock_quantity
		FROM ` + offers.PublicView + ` o
		WHERE o.product_id = p.id AND ` + offers.RetailInStock + real + `
	) os ON TRUE
	LEFT JOIN LATERAL (
		SELECT MIN(o.price_tiyn) AS min_price_tiyn, COUNT(*) AS offer_count
		FROM offers o JOIN companies s ON s.id = o.supplier_company_id
		WHERE o.product_id = p.id AND ` + offers.DemoCondition + ` AND ` + offers.RetailInStock + demo + `
	) ds ON TRUE`
}

const statsColumns = `os.min_price_tiyn, COALESCE(os.offer_count, 0), ds.min_price_tiyn, COALESCE(ds.offer_count, 0), os.stock_quantity::text,
			(SELECT l.image_id FROM product_image_links l WHERE l.product_id = p.id ORDER BY l.position LIMIT 1), p.attributes, p.created_at`

func setStats(it *ListItem, minPrice, demoMin sql.NullInt64) {
	if minPrice.Valid {
		it.MinPrice = &Money{AmountTiyn: minPrice.Int64, Currency: "KZT"}
	}
	if demoMin.Valid {
		it.DemoMinPrice = &Money{AmountTiyn: demoMin.Int64, Currency: "KZT"}
	}
}

// gtinTerm returns the 14-digit form of a search word that looks like a GTIN
// (8, 12, 13 or 14 digits), or "".
func gtinTerm(w string) string {
	if n := len(w); n != 8 && n != 12 && n != 13 && n != 14 {
		return ""
	}
	for _, r := range w {
		if r < '0' || r > '9' {
			return ""
		}
	}
	return strings.Repeat("0", 14-len(w)) + w
}

// queryBuilder collects positional arguments so each value gets its own $n.
type queryBuilder struct {
	args []any
}

func (b *queryBuilder) arg(v any) string {
	b.args = append(b.args, v)
	return "$" + strconv.Itoa(len(b.args))
}

// escapeLike neutralises LIKE wildcards in user input (backslash is the
// default ESCAPE character in PostgreSQL).
func escapeLike(s string) string {
	r := strings.NewReplacer(`\`, `\\`, `%`, `\%`, `_`, `\_`)
	return r.Replace(s)
}

// buildWhere returns the WHERE clause and its args. The category subtree comes
// resolved (f.categoryIDs): with the ids themselves the planner uses the
// category index instead of guessing the size of a recursive CTE.
func buildWhere(f ListFilter) (where string, b *queryBuilder) {
	b = &queryBuilder{}
	conds := []string{PublicCardSQL}

	// in: the search below looks only inside the category, so a common word
	// does not collect the cards of the whole catalogue first.
	in := func(string) string { return "" }
	if f.CategorySlug != "" {
		// nil ids (not resolved) match nothing: never every card.
		ids := b.arg(f.categoryIDs) + "::bigint[]"
		conds = append(conds, "p.category_id = ANY ("+ids+")")
		in = func(alias string) string { return " AND " + alias + "category_id = ANY (" + ids + ")" }
	}

	if f.BrandID > 0 {
		conds = append(conds, publicBrandIDSQL+" = "+b.arg(f.BrandID))
	}

	if f.SupplierID > 0 {
		conds = append(conds, "EXISTS (SELECT 1 FROM "+offers.PublicView+" so WHERE so.product_id = p.id AND so.supplier_company_id = "+b.arg(f.SupplierID)+")")
	}

	if f.GTIN != "" {
		conds = append(conds, "p.gtin = "+b.arg(f.GTIN))
	}

	// The same offers as MinPrice, so the filter agrees with the shown price.
	if f.InStock || f.PriceMin > 0 || f.PriceMax > 0 {
		from := "FROM " + offers.PublicView + " o WHERE o.product_id = p.id AND " + offers.RetailInStock
		if f.SupplierID > 0 {
			from += " AND o.supplier_company_id = " + b.arg(f.SupplierID)
		}
		conds = append(conds, "EXISTS (SELECT 1 "+from+")")
		if f.PriceMin > 0 {
			conds = append(conds, "(SELECT MIN(o.price_tiyn) "+from+") >= "+b.arg(f.PriceMin))
		}
		if f.PriceMax > 0 {
			conds = append(conds, "(SELECT MIN(o.price_tiyn) "+from+") <= "+b.arg(f.PriceMax))
		}
	}

	for _, a := range f.Attrs {
		conds = append(conds, attrCondition(a, b))
	}

	// Seller articles are searched only among public offers: a hidden offer
	// changes neither the result nor the total (C3). Characteristics are
	// searched when the card's template version marks them searchable: the
	// typed text, or the name of a chosen value in either language. Each part
	// is its own set of card ids, so every one can use its trigram index
	// (migration 00027); the card itself is still checked by the conditions above.
	for i, term := range f.Terms {
		ph := b.arg("%" + escapeLike(term) + "%")
		var options []int64 // nil (not resolved) matches no value
		if i < len(f.termOptions) {
			options = f.termOptions[i]
		}
		gtin := ""
		if g := gtinTerm(term); g != "" {
			gtin = " OR %[3]sgtin = " + b.arg(g)
		}
		offer := ""
		if f.CategorySlug != "" {
			offer = " JOIN products sp3 ON sp3.id = so.product_id" + in("sp3.")
		}
		own := "(%[3]sname_kk ILIKE %[1]s OR %[3]sname_ru ILIKE %[1]s OR %[3]sbrand ILIKE %[1]s OR %[3]scatalog_no ILIKE %[1]s OR %[3]smpn ILIKE %[1]s" + gtin + ")"
		linked := "SELECT so.product_id FROM " + offers.PublicView + " so" + offer + " WHERE so.seller_sku ILIKE %[1]s" +
			" UNION SELECT sv.product_id FROM product_attribute_values sv JOIN products sp ON sp.id = sv.product_id" + in("sp.") +
			" JOIN template_attributes sta ON sta.version_id = sp.template_version_id AND sta.attribute_id = sv.attribute_id AND sta.searchable" +
			" WHERE sv.value ILIKE %[1]s" +
			" UNION SELECT spo.product_id FROM product_attribute_options spo" +
			" JOIN products sp2 ON sp2.id = spo.product_id" + in("sp2.") +
			" JOIN template_attributes sta2 ON sta2.version_id = sp2.template_version_id AND sta2.attribute_id = spo.attribute_id AND sta2.searchable" +
			" WHERE spo.option_id = ANY (%[2]s::bigint[])"
		// Inside a category the card's own fields are checked on its cards
		// (the cost follows the category, not how often the word occurs in
		// the whole catalogue); in the whole catalogue they are one more
		// indexed set. Measured: docs/plans/catalog-2.0/performance.md.
		form := "p.id IN (SELECT id FROM products WHERE " + own + " UNION " + linked + ")"
		alias := ""
		if f.CategorySlug != "" {
			form = "(" + own + " OR p.id IN (" + linked + "))"
			alias = "p."
		}
		conds = append(conds, fmt.Sprintf(form, ph, b.arg(options), alias))
	}

	return "WHERE " + strings.Join(conds, " AND "), b
}

func (r *Repository) List(ctx context.Context, f ListFilter) ([]ListItem, int, error) {
	order, ok := sortClauses[f.Sort]
	if !ok {
		return nil, 0, fmt.Errorf("unsupported sort %q", f.Sort)
	}

	total, err := r.Count(ctx, f)
	if err != nil {
		return nil, 0, err
	}
	if total == 0 {
		return []ListItem{}, 0, nil
	}
	where, b := buildWhere(f)

	supplier := ""
	if f.SupplierID > 0 {
		supplier = b.arg(f.SupplierID)
	}
	limit := b.arg(f.PageSize)
	offset := b.arg((f.Page - 1) * f.PageSize)
	listSQL := `SELECT p.id, p.slug, p.catalog_no, p.gtin, p.name_kk, p.name_ru, p.brand, ` + publicBrandIDSQL + `, p.unit, p.is_demo,
			cat.id, cat.slug, cat.name_kk, cat.name_ru,
			` + statsColumns + `
		FROM products p
		JOIN categories cat ON cat.id = p.category_id` + statsJoin(supplier) + `
		` + where + `
		ORDER BY ` + order + `
		LIMIT ` + limit + ` OFFSET ` + offset

	rows, err := r.db.QueryContext(ctx, listSQL, b.args...)
	if err != nil {
		return nil, 0, fmt.Errorf("list products: %w", err)
	}
	defer rows.Close()

	items := []ListItem{}
	for rows.Next() {
		var it ListItem
		var minPrice, demoMin sql.NullInt64
		var attrs []byte
		if err := rows.Scan(&it.ID, &it.Slug, &it.CatalogNo, &it.GTIN, &it.NameKK, &it.NameRU, &it.Brand, &it.BrandID, &it.Unit, &it.IsDemo,
			&it.Category.ID, &it.Category.Slug, &it.Category.NameKK, &it.Category.NameRU,
			&minPrice, &it.OfferCount, &demoMin, &it.DemoOfferCount, &it.StockQuantity, &it.ImageID, &attrs, &it.CreatedAt); err != nil {
			return nil, 0, fmt.Errorf("scan product: %w", err)
		}
		setStats(&it, minPrice, demoMin)
		if it.Attributes, err = decodeAttributes(attrs); err != nil {
			return nil, 0, fmt.Errorf("decode attributes of product %d: %w", it.ID, err)
		}
		items = append(items, it)
	}
	return items, total, rows.Err()
}

// Count is the number of cards matching the query.
func (r *Repository) Count(ctx context.Context, f ListFilter) (int, error) {
	where, b := buildWhere(f)
	var total int
	if err := r.db.QueryRowContext(ctx, `SELECT COUNT(*) FROM products p
		JOIN categories cat ON cat.id = p.category_id `+where, b.args...).Scan(&total); err != nil {
		return 0, fmt.Errorf("count products: %w", err)
	}
	return total, nil
}

// FilterFields are the characteristics with filter ≠ none of the active
// template version of the category, in the order of the template; none when
// the category has no published template.
func (r *Repository) FilterFields(ctx context.Context, slug string) ([]filterField, error) {
	rows, err := r.db.QueryContext(ctx, `
		SELECT a.id, a.code, a.value_type, ta.filter, a.name_kk, a.name_ru,
			COALESCE(a.unit_code, ''), COALESCE(a.unit_kk, ''), COALESCE(a.unit_ru, ''), COALESCE(u.quantity, ''), COALESCE(u.to_base::text, '')
		FROM categories c
		JOIN category_templates ct ON ct.category_id = c.id
		JOIN attribute_template_versions tv ON tv.template_id = ct.template_id AND tv.status = 'active'
		JOIN template_attributes ta ON ta.version_id = tv.id AND ta.filter <> 'none'
		JOIN attributes a ON a.id = ta.attribute_id AND a.value_type = ANY ($2)
		LEFT JOIN measure_units u ON u.code = a.unit_code
		WHERE c.slug = $1 AND c.is_active
		ORDER BY ta.position`, slug, FilterKinds())
	if err != nil {
		return nil, fmt.Errorf("filter fields: %w", err)
	}
	defer rows.Close()
	fields := []filterField{}
	byID := map[int64]int{}
	var ids []int64
	for rows.Next() {
		var f filterField
		if err := rows.Scan(&f.ID, &f.Code, &f.Type, &f.Level, &f.NameKK, &f.NameRU, &f.UnitCode, &f.UnitKK, &f.UnitRU, &f.Quantity, &f.ToBase); err != nil {
			return nil, fmt.Errorf("scan filter field: %w", err)
		}
		byID[f.ID] = len(fields)
		ids = append(ids, f.ID)
		fields = append(fields, f)
	}
	if err := rows.Err(); err != nil || len(ids) == 0 {
		return fields, err
	}
	opts, err := r.db.QueryContext(ctx, `
		SELECT attribute_id, id, code, name_kk, name_ru, is_active FROM attribute_options
		WHERE attribute_id = ANY ($1::bigint[]) ORDER BY attribute_id, position`, ids)
	if err != nil {
		return nil, fmt.Errorf("filter options: %w", err)
	}
	defer opts.Close()
	for opts.Next() {
		var attr int64
		var o facetOptionRow
		if err := opts.Scan(&attr, &o.ID, &o.Code, &o.NameKK, &o.NameRU, &o.Active); err != nil {
			return nil, fmt.Errorf("scan filter option: %w", err)
		}
		fields[byID[attr]].Options = append(fields[byID[attr]].Options, o)
	}
	return fields, opts.Err()
}

// UnitFactor is to_base of a unit of the quantity, "" when there is no such unit.
func (r *Repository) UnitFactor(ctx context.Context, code, quantity string) (string, error) {
	var f string
	err := r.db.QueryRowContext(ctx, `SELECT to_base::text FROM measure_units WHERE code = $1 AND quantity = $2`, code, quantity).Scan(&f)
	if errors.Is(err, sql.ErrNoRows) {
		return "", nil
	}
	if err != nil {
		return "", fmt.Errorf("unit factor: %w", err)
	}
	return f, nil
}

// Facets counts the cards of the query by the values of the given
// characteristics, all under the same filter f: one query per kind of count
// (chosen options; number of cards, yes/no, min/max; groups values) instead of
// one or two per characteristic. The facets come in the order of fields.
func (r *Repository) Facets(ctx context.Context, f ListFilter, fields []filterField) ([]Facet, error) {
	out := make([]Facet, len(fields))
	at := map[int64]int{}
	var all, opts, groups []int64
	for i, fd := range fields {
		out[i] = Facet{Code: fd.Code, NameKK: fd.NameKK, NameRU: fd.NameRU, Type: fd.Type, Kind: filterKinds[fd.Type], Level: fd.Level,
			UnitCode: fd.UnitCode, UnitKK: fd.UnitKK, UnitRU: fd.UnitRU, Quantity: fd.Quantity}
		at[fd.ID] = i
		switch out[i].Kind {
		case FacetOptions:
			opts = append(opts, fd.ID)
			all = append(all, fd.ID)
		case FacetValues:
			groups = append(groups, fd.ID)
			out[i].Values = []FacetValue{}
		case FacetBoolean:
			out[i].True, out[i].False = new(int), new(int)
			all = append(all, fd.ID)
		default:
			all = append(all, fd.ID)
		}
	}
	// query runs one grouped count; join gets the placeholder of the attribute ids.
	query := func(ids []int64, sel string, join func(attrs string) string, tail string, scan func(*sql.Rows) error) error {
		if len(ids) == 0 {
			return nil
		}
		where, b := buildWhere(f)
		attrs := b.arg(ids)
		rows, err := r.db.QueryContext(ctx, `SELECT `+sel+` FROM products p JOIN categories cat ON cat.id = p.category_id `+
			join(attrs)+` `+where+` `+tail, b.args...)
		if err != nil {
			return fmt.Errorf("facets: %w", err)
		}
		defer rows.Close()
		for rows.Next() {
			if err := scan(rows); err != nil {
				return fmt.Errorf("scan facets: %w", err)
			}
		}
		return rows.Err()
	}

	counts := map[int64]map[int64]int{}
	if err := query(opts, `po.attribute_id, po.option_id, COUNT(*)`,
		func(a string) string {
			return `JOIN product_attribute_options po ON po.product_id = p.id AND po.attribute_id = ANY (` + a + `::bigint[])`
		}, `GROUP BY po.attribute_id, po.option_id`,
		func(rows *sql.Rows) error {
			var attr, opt int64
			var n int
			if err := rows.Scan(&attr, &opt, &n); err != nil {
				return err
			}
			if counts[attr] == nil {
				counts[attr] = map[int64]int{}
			}
			counts[attr][opt] = n
			return nil
		}); err != nil {
		return nil, err
	}
	for _, fd := range fields {
		facet := &out[at[fd.ID]]
		if facet.Kind != FacetOptions {
			continue
		}
		facet.Options = []FacetOption{}
		for _, o := range fd.Options {
			// A value no longer offered is shown only while cards have it.
			if n := counts[fd.ID][o.ID]; o.Active || n > 0 {
				facet.Options = append(facet.Options, FacetOption{Code: o.Code, NameKK: o.NameKK, NameRU: o.NameRU, Count: n})
			}
		}
	}

	values := func(a string) string {
		return `JOIN product_attribute_values v ON v.product_id = p.id AND v.attribute_id = ANY (` + a + `::bigint[])`
	}
	if err := query(all, `v.attribute_id, COUNT(*), COUNT(*) FILTER (WHERE v.value = 'true'), COUNT(*) FILTER (WHERE v.value = 'false'),
			MIN(v.value_number)::text, MAX(v.value_number)::text`, values, `GROUP BY v.attribute_id`,
		func(rows *sql.Rows) error {
			var attr int64
			var n, yes, no int
			var lo, hi sql.NullString
			if err := rows.Scan(&attr, &n, &yes, &no, &lo, &hi); err != nil {
				return err
			}
			facet := &out[at[attr]]
			switch facet.Kind {
			case FacetBoolean:
				*facet.True, *facet.False, facet.Count = yes, no, yes+no
			case FacetNumber:
				facet.Count = n
				if lo.Valid {
					facet.Min, facet.Max = &lo.String, &hi.String
				}
			default:
				facet.Count = n
			}
			return nil
		}); err != nil {
		return nil, err
	}

	// Groups values: the MaxFilterValues most frequent of each characteristic.
	if err := query(groups, `x.attribute_id, x.value, x.n FROM (SELECT v.attribute_id, v.value, COUNT(*) AS n,
			row_number() OVER (PARTITION BY v.attribute_id ORDER BY COUNT(*) DESC, v.value) AS rn`, values,
		`GROUP BY v.attribute_id, v.value) x WHERE x.rn <= `+strconv.Itoa(MaxFilterValues)+` ORDER BY x.attribute_id, x.rn`,
		func(rows *sql.Rows) error {
			var attr int64
			var v FacetValue
			if err := rows.Scan(&attr, &v.Value, &v.Count); err != nil {
				return err
			}
			facet := &out[at[attr]]
			facet.Values = append(facet.Values, v)
			facet.Count += v.Count
			return nil
		}); err != nil {
		return nil, err
	}
	return out, nil
}

// SupplierPublic reports whether the supplier is shown publicly
// (suppliers.PublicSupplierSQL).
func (r *Repository) SupplierPublic(ctx context.Context, id int64) (bool, error) {
	var ok bool
	err := r.db.QueryRowContext(ctx,
		`SELECT EXISTS (SELECT 1 FROM companies c WHERE c.id = $1 AND `+suppliers.PublicSupplierSQL+`)`, id).Scan(&ok)
	if err != nil {
		return false, fmt.Errorf("check supplier: %w", err)
	}
	return ok, nil
}

// OptionIDs are the values of lists whose Kazakh or Russian name contains the
// search term (as buildWhere matches it), active or not.
func (r *Repository) OptionIDs(ctx context.Context, term string) ([]int64, error) {
	rows, err := r.db.QueryContext(ctx, `SELECT id FROM attribute_options WHERE name_kk ILIKE $1 OR name_ru ILIKE $1 ORDER BY id`,
		"%"+escapeLike(term)+"%")
	if err != nil {
		return nil, fmt.Errorf("search options: %w", err)
	}
	defer rows.Close()
	ids := []int64{}
	for rows.Next() {
		var id int64
		if err := rows.Scan(&id); err != nil {
			return nil, fmt.Errorf("scan option: %w", err)
		}
		ids = append(ids, id)
	}
	return ids, rows.Err()
}

// CategoryIDs is the active category with the slug and its active subtree;
// none when there is no such active category.
func (r *Repository) CategoryIDs(ctx context.Context, slug string) ([]int64, error) {
	rows, err := r.db.QueryContext(ctx, `
		WITH RECURSIVE subtree AS (
			SELECT id FROM categories WHERE slug = $1 AND is_active
			UNION ALL
			SELECT c.id FROM categories c JOIN subtree t ON c.parent_id = t.id WHERE c.is_active
		) SELECT id FROM subtree ORDER BY id`, slug)
	if err != nil {
		return nil, fmt.Errorf("category subtree: %w", err)
	}
	defer rows.Close()
	var ids []int64
	for rows.Next() {
		var id int64
		if err := rows.Scan(&id); err != nil {
			return nil, fmt.Errorf("scan category: %w", err)
		}
		ids = append(ids, id)
	}
	return ids, rows.Err()
}

func (r *Repository) Get(ctx context.Context, id int64) (*Detail, error) {
	q := `
		SELECT p.id, p.slug, p.catalog_no, p.gtin, p.name_kk, p.name_ru, p.brand, ` + publicBrandIDSQL + `, p.unit, p.is_demo,
			cat.id, cat.slug, cat.name_kk, cat.name_ru,
			` + statsColumns + `,
			p.description_kk, p.description_ru, p.updated_at, ` + details.Columns("p") + `,
			COALESCE((SELECT json_agg(l.image_id ORDER BY l.position) FROM product_image_links l WHERE l.product_id = p.id), '[]')::text
		FROM products p
		JOIN categories cat ON cat.id = p.category_id`

	var d Detail
	var minPrice, demoMin sql.NullInt64
	var attrs, photos []byte
	err := r.db.QueryRowContext(ctx, q+statsJoin("")+`
		WHERE p.id = $1 AND `+PublicCardSQL, id).Scan(slices.Concat([]any{
		&d.ID, &d.Slug, &d.CatalogNo, &d.GTIN, &d.NameKK, &d.NameRU, &d.Brand, &d.BrandID, &d.Unit, &d.IsDemo,
		&d.Category.ID, &d.Category.Slug, &d.Category.NameKK, &d.Category.NameRU,
		&minPrice, &d.OfferCount, &demoMin, &d.DemoOfferCount, &d.StockQuantity, &d.ImageID, &attrs, &d.CreatedAt,
		&d.DescriptionKK, &d.DescriptionRU, &d.UpdatedAt}, d.Details.Dest(), []any{&photos})...)
	if errors.Is(err, sql.ErrNoRows) {
		return nil, ErrNotFound
	}
	if err != nil {
		return nil, fmt.Errorf("get product: %w", err)
	}
	setStats(&d.ListItem, minPrice, demoMin)
	if err := json.Unmarshal(photos, &d.ImageIDs); err != nil {
		return nil, fmt.Errorf("photos of product %d: %w", id, err)
	}
	d.Country = details.Lookup(d.Details.Country)
	if d.Attributes, err = decodeAttributes(attrs); err != nil {
		return nil, fmt.Errorf("decode attributes of product %d: %w", id, err)
	}
	if d.CategoryPath, err = r.categoryPath(ctx, d.Category.ID); err != nil {
		return nil, err
	}
	return &d, nil
}

// categoryPath returns ancestors from root to the given category inclusive.
func (r *Repository) categoryPath(ctx context.Context, categoryID int64) ([]CategoryRef, error) {
	const q = `
		WITH RECURSIVE path AS (
			SELECT id, parent_id, slug, name_kk, name_ru, 0 AS lvl FROM categories WHERE id = $1
			UNION ALL
			SELECT c.id, c.parent_id, c.slug, c.name_kk, c.name_ru, p.lvl + 1
			FROM categories c JOIN path p ON c.id = p.parent_id
		)
		SELECT id, slug, name_kk, name_ru FROM path ORDER BY lvl DESC`

	rows, err := r.db.QueryContext(ctx, q, categoryID)
	if err != nil {
		return nil, fmt.Errorf("category path: %w", err)
	}
	defer rows.Close()

	path := []CategoryRef{}
	for rows.Next() {
		var c CategoryRef
		if err := rows.Scan(&c.ID, &c.Slug, &c.NameKK, &c.NameRU); err != nil {
			return nil, fmt.Errorf("scan category path: %w", err)
		}
		path = append(path, c)
	}
	return path, rows.Err()
}
