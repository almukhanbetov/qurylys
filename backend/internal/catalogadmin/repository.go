package catalogadmin

import (
	"context"
	"database/sql"
	"encoding/json"
	"errors"
	"fmt"
	"net/http"
	"strconv"
	"strings"

	"github.com/qurylys/qurylys/backend/internal/details"
	"github.com/qurylys/qurylys/backend/internal/httpx"
	"github.com/qurylys/qurylys/backend/internal/offers"
)

var (
	errCategoryNotFound  = httpx.NewError(http.StatusNotFound, "category_not_found", "Category not found")
	errAttributeNotFound = httpx.NewError(http.StatusNotFound, "attribute_not_found", "Attribute not found")
	errProductNotFound   = httpx.NewError(http.StatusNotFound, "product_not_found", "Product not found")
	errUnitsDiffer       = httpx.NewError(http.StatusBadRequest, "units_incompatible", "Units measure different quantities")
	errUnitNotFound      = httpx.NewError(http.StatusBadRequest, "unit_not_found", "Unknown unit")
	errValue             = httpx.NewError(http.StatusBadRequest, "invalid_value", "value: a number")
)

type Repository struct {
	db     *sql.DB
	offers *offers.Repository
}

func NewRepository(db *sql.DB) *Repository {
	return &Repository{db: db, offers: offers.NewRepository(db)}
}

// name picks the column of the language: a fixed list, never user input.
func name(lang, alias string) string {
	if lang == "ru" {
		return alias + ".name_ru"
	}
	return alias + ".name_kk"
}

func unitCol(lang, alias string) string {
	if lang == "ru" {
		return alias + ".unit_ru"
	}
	return alias + ".unit_kk"
}

// like escapes the LIKE wildcards of a search text.
func like(q string) string {
	r := strings.NewReplacer(`\`, `\\`, `%`, `\%`, `_`, `\_`)
	return "%" + r.Replace(q) + "%"
}

// tenge formats tiyn as an exact decimal: integer arithmetic, no float (docs/money.md).
func tenge(tiyn int64) json.Number {
	sign := ""
	if tiyn < 0 {
		sign, tiyn = "-", -tiyn
	}
	return json.Number(fmt.Sprintf("%s%d.%02d", sign, tiyn/100, tiyn%100))
}

// dataType is the KASPIGOODS name of a QURYLYS value type.
func dataType(kind string) string {
	switch kind {
	case "text":
		return "string"
	case "number":
		return "decimal"
	default:
		return kind // integer, boolean, enum, multi_enum, groups
	}
}

// kindOf is the reverse, for the type filter of the attribute list.
func kindOf(t string) string {
	switch t {
	case "string":
		return "text"
	case "decimal":
		return "number"
	default:
		return t
	}
}

func listOptions(kind string) bool { return kind == "enum" || kind == "multi_enum" }

// ---------- categories ----------

// levels numbers every category from its root: the tree is small (hundreds).
const levels = `WITH RECURSIVE lv AS (
	SELECT id, 0 AS level FROM categories WHERE parent_id IS NULL
	UNION ALL SELECT c.id, lv.level + 1 FROM categories c JOIN lv ON c.parent_id = lv.id)
`

func nodeColumns(lang string) string {
	return `c.id, c.parent_id, c.slug, lv.level, c.is_active, ` + name(lang, "c") + `,
		(SELECT count(*) FROM categories k WHERE k.parent_id = c.id)`
}

func scanNode(s interface{ Scan(...any) error }, lang string) (CategoryNode, error) {
	var n CategoryNode
	err := s.Scan(&n.ID, &n.ParentID, &n.Slug, &n.Level, &n.IsActive, &n.Name, &n.ChildrenCount)
	n.Code, n.IsLeaf = n.Slug, n.ChildrenCount == 0
	n.PlacementStatus, n.DataClass, n.Source = statusConfirmed, classReal, source
	n.NameLocale, n.NameTranslationMethod, n.NameReviewStatus = lang, methodManual, reviewApproved
	return n, err
}

// nodes: the categories matching where; tail is the order and limit (fixed
// text from this file only), the tree order when empty.
func (r *Repository) nodes(ctx context.Context, lang, where, tail string, args ...any) ([]CategoryNode, error) {
	if tail == "" {
		tail = `ORDER BY c.sort_order, ` + name(lang, "c") + `, c.id`
	}
	rows, err := r.db.QueryContext(ctx, levels+`SELECT `+nodeColumns(lang)+` FROM categories c JOIN lv ON lv.id = c.id
		WHERE `+where+` `+tail, args...)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	out := []CategoryNode{}
	for rows.Next() {
		n, err := scanNode(rows, lang)
		if err != nil {
			return nil, err
		}
		out = append(out, n)
	}
	return out, rows.Err()
}

// Categories: the roots, or the categories found by q (name in either language or slug).
func (r *Repository) Categories(ctx context.Context, lang, q string, all bool, limit int) (Page[CategoryNode], error) {
	where, args := `c.parent_id IS NULL AND (c.is_active OR $1)`, []any{all}
	if q != "" {
		where = `(c.is_active OR $1) AND (c.name_kk ILIKE $2 OR c.name_ru ILIKE $2 OR c.slug ILIKE $2)`
		args = append(args, like(q))
	}
	items, err := r.nodes(ctx, lang, where, fmt.Sprintf(`ORDER BY c.sort_order, %s, c.id LIMIT %d`, name(lang, "c"), limit), args...)
	if err != nil {
		return Page[CategoryNode]{}, err
	}
	return Page[CategoryNode]{Items: items, Total: len(items)}, nil
}

func (r *Repository) Children(ctx context.Context, lang string, id int64, all bool, limit int) (Page[CategoryNode], error) {
	items, err := r.nodes(ctx, lang, `c.parent_id = $1 AND (c.is_active OR $2)`,
		fmt.Sprintf(`ORDER BY c.sort_order, %s, c.id LIMIT %d`, name(lang, "c"), limit), id, all)
	if err != nil {
		return Page[CategoryNode]{}, err
	}
	return Page[CategoryNode]{Items: items, Total: len(items)}, nil
}

func (r *Repository) Category(ctx context.Context, lang string, id int64) (*CategoryDetail, error) {
	var d CategoryDetail
	var kk, ru string
	err := r.db.QueryRowContext(ctx, levels+`SELECT `+nodeColumns(lang)+`, c.name_kk, c.name_ru,
			(SELECT count(*) FROM products p WHERE p.category_id = c.id)
		FROM categories c JOIN lv ON lv.id = c.id WHERE c.id = $1`, id).Scan(
		&d.ID, &d.ParentID, &d.Slug, &d.Level, &d.IsActive, &d.Name, &d.ChildrenCount, &kk, &ru, &d.ProductsCount)
	if errors.Is(err, sql.ErrNoRows) {
		return nil, errCategoryNotFound
	}
	if err != nil {
		return nil, err
	}
	d.Code, d.IsLeaf = d.Slug, d.ChildrenCount == 0
	d.PlacementStatus, d.DataClass, d.Source = statusConfirmed, classReal, source
	d.NameLocale, d.NameTranslationMethod, d.NameReviewStatus = lang, methodManual, reviewApproved
	d.Translations, d.MissingLocales = translations(kk, ru), []string{}
	d.ExternalMappings, d.Synonyms = []struct{}{}, []struct{}{}
	if d.Path, err = r.path(ctx, lang, id); err != nil {
		return nil, err
	}
	d.Metadata = map[string]any{}
	var code string
	var version sql.NullInt64
	var units, packages []byte
	var gtinOptional sql.NullBool
	err = r.db.QueryRowContext(ctx, `
		SELECT t.code, v.version, array_to_json(v.units), array_to_json(v.packages), v.gtin_optional,
			(SELECT count(*) FROM template_attributes ta WHERE ta.version_id = v.id)
		FROM category_templates ct JOIN attribute_templates t ON t.id = ct.template_id
		LEFT JOIN attribute_template_versions v ON v.template_id = t.id AND v.status = 'active'
		WHERE ct.category_id = $1`, id).Scan(&code, &version, &units, &packages, &gtinOptional, &d.EffectiveAttributesCount)
	switch {
	case errors.Is(err, sql.ErrNoRows):
	case err != nil:
		return nil, err
	default:
		d.Metadata["template"] = code
		if version.Valid {
			d.Metadata["template_version"] = version.Int64
			d.Metadata["units"] = json.RawMessage(units)
			d.Metadata["packages"] = json.RawMessage(packages)
			d.Metadata["gtin_optional"] = gtinOptional.Bool
		}
	}
	return &d, nil
}

// path: the ancestors of a category from the root, itself included.
func (r *Repository) path(ctx context.Context, lang string, id int64) ([]CategoryNode, error) {
	return r.nodes(ctx, lang, `c.id IN (WITH RECURSIVE up AS (
		SELECT id, parent_id FROM categories WHERE id = $1
		UNION ALL SELECT p.id, p.parent_id FROM categories p JOIN up ON p.id = up.parent_id) SELECT id FROM up)`,
		`ORDER BY lv.level`, id)
}

func (r *Repository) Stats(ctx context.Context, id int64) (map[string]int, error) {
	var own, subtree int
	err := r.db.QueryRowContext(ctx, `
		WITH RECURSIVE down AS (SELECT id FROM categories WHERE id = $1
			UNION ALL SELECT c.id FROM categories c JOIN down ON c.parent_id = down.id)
		SELECT count(*) FILTER (WHERE p.category_id = $1), count(*)
		FROM products p WHERE p.category_id IN (SELECT id FROM down)`, id).Scan(&own, &subtree)
	return map[string]int{"products": own, "products_in_subtree": subtree}, err
}

// CategoryAttributes: the active template version of the category, in its order.
func (r *Repository) CategoryAttributes(ctx context.Context, lang string, id int64) (*CategoryAttributes, error) {
	var slug string
	if err := r.db.QueryRowContext(ctx, `SELECT slug FROM categories WHERE id = $1`, id).Scan(&slug); errors.Is(err, sql.ErrNoRows) {
		return nil, errCategoryNotFound
	} else if err != nil {
		return nil, err
	}
	rows, err := r.db.QueryContext(ctx, `
		SELECT a.id, a.code, `+name(lang, "a")+`, a.value_type, `+unitCol(lang, "a")+`, a.min_value::text, a.max_value::text, a.max_length,
			ta.required, ta.filter <> 'none', ta.searchable, ta.variant, t.managed
		FROM category_templates ct
		JOIN attribute_templates t ON t.id = ct.template_id
		JOIN attribute_template_versions v ON v.template_id = t.id AND v.status = 'active'
		JOIN template_attributes ta ON ta.version_id = v.id
		JOIN attributes a ON a.id = ta.attribute_id
		WHERE ct.category_id = $1 ORDER BY ta.position`, id)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	out := &CategoryAttributes{CategoryID: id, Locale: lang, Items: []CategoryAttribute{}}
	for rows.Next() {
		var a CategoryAttribute
		var kind string
		var lo, hi sql.NullString
		var maxLen sql.NullInt64
		if err := rows.Scan(&a.ID, &a.Code, &a.Name, &kind, &a.Unit, &lo, &hi, &maxLen,
			&a.IsRequired, &a.IsFilterable, &a.IsSearchable, &a.IsVariant, &a.Source); err != nil {
			return nil, err
		}
		a.DataType, a.IsMultiple = dataType(kind), kind == "multi_enum"
		if listOptions(kind) {
			a.OptionsPolicy = "closed"
		}
		a.DefinedInCategoryID, a.DefinedInCategoryCode = id, slug
		a.ValidationRules = rules(lo, hi, maxLen)
		a.BindingStatus, a.AttributeStatus, a.DataClass = "active", "active", classReal
		out.Items = append(out.Items, a)
	}
	if err := rows.Err(); err != nil {
		return nil, err
	}
	rows.Close()
	group := AttributeGroupView{Required: []CategoryAttribute{}, Optional: []CategoryAttribute{}}
	for i := range out.Items {
		a := &out.Items[i]
		if a.DataType == "enum" || a.DataType == "multi_enum" {
			if a.Options, err = r.options(ctx, lang, a.ID, a.Source); err != nil {
				return nil, err
			}
		}
		if a.IsRequired {
			out.Required++
			group.Required = append(group.Required, *a)
		} else {
			group.Optional = append(group.Optional, *a)
		}
	}
	out.Total = len(out.Items)
	out.Groups = []AttributeGroupView{group}
	return out, nil
}

func rules(lo, hi sql.NullString, maxLen sql.NullInt64) map[string]any {
	m := map[string]any{}
	if lo.Valid {
		m["min"] = json.Number(lo.String)
	}
	if hi.Valid {
		m["max"] = json.Number(hi.String)
	}
	if maxLen.Valid {
		m["max_length"] = maxLen.Int64
	}
	return m
}

func (r *Repository) options(ctx context.Context, lang string, attr int64, managed string) ([]OptionInfo, error) {
	rows, err := r.db.QueryContext(ctx, `SELECT o.id, o.code, `+name(lang, "o")+`, o.position, o.is_active, o.name_kk, o.name_ru
		FROM attribute_options o WHERE o.attribute_id = $1 ORDER BY o.position, o.id`, attr)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	out := []OptionInfo{}
	for rows.Next() {
		var o OptionInfo
		var kk, ru string
		if err := rows.Scan(&o.ID, &o.Code, &o.Name, &o.SortOrder, &o.IsActive, &kk, &ru); err != nil {
			return nil, err
		}
		o.Source, o.Translations = managed, translations(kk, ru)
		out = append(out, o)
	}
	return out, rows.Err()
}

// ---------- attributes ----------

// boundSQL counts the categories whose active template has the attribute a.
const boundSQL = `(SELECT count(DISTINCT ct.category_id) FROM template_attributes ta
	JOIN attribute_template_versions v ON v.id = ta.version_id AND v.status = 'active'
	JOIN category_templates ct ON ct.template_id = v.template_id WHERE ta.attribute_id = a.id)`

func attrColumns(lang string) string {
	return `a.id, a.code, ` + name(lang, "a") + `, a.value_type, ` + unitCol(lang, "a") + `, a.managed,
		attribute_published(a.id), ` + boundSQL + `, (SELECT count(*) FROM attribute_options o WHERE o.attribute_id = a.id)`
}

func scanAttr(s interface{ Scan(...any) error }, extra ...any) (AttributeRef, string, error) {
	var a AttributeRef
	var kind string
	var published bool
	err := s.Scan(append([]any{&a.ID, &a.Code, &a.Name, &kind, &a.Unit, &a.Source, &published, &a.BoundCategories, &a.OptionsCount}, extra...)...)
	a.DataType, a.DataClass = dataType(kind), classReal
	a.Status = "draft"
	if published {
		a.Status = "active"
	}
	if listOptions(kind) {
		a.OptionsPolicy = "closed"
	}
	return a, kind, err
}

func (r *Repository) Attributes(ctx context.Context, lang, q, typ string, limit, offset int) (Page[AttributeRef], error) {
	rows, err := r.db.QueryContext(ctx, `SELECT `+attrColumns(lang)+`, count(*) OVER ()
		FROM attributes a
		WHERE ($1 = '' OR a.code ILIKE $2 OR a.name_kk ILIKE $2 OR a.name_ru ILIKE $2) AND ($3 = '' OR a.value_type = $3)
		ORDER BY `+name(lang, "a")+`, a.id LIMIT $4 OFFSET $5`, q, like(q), kindOf(typ), limit, offset)
	if err != nil {
		return Page[AttributeRef]{}, err
	}
	defer rows.Close()
	out := Page[AttributeRef]{Items: []AttributeRef{}}
	for rows.Next() {
		a, _, err := scanAttr(rows, &out.Total)
		if err != nil {
			return out, err
		}
		out.Items = append(out.Items, a)
	}
	return out, rows.Err()
}

func (r *Repository) Attribute(ctx context.Context, lang string, id int64) (*AttributeDetail, error) {
	var kk, ru string
	var lo, hi sql.NullString
	var maxLen sql.NullInt64
	var unitCode sql.NullString
	a, kind, err := scanAttr(r.db.QueryRowContext(ctx, `SELECT `+attrColumns(lang)+`, a.name_kk, a.name_ru,
		a.min_value::text, a.max_value::text, a.max_length, a.unit_code FROM attributes a WHERE a.id = $1`, id),
		&kk, &ru, &lo, &hi, &maxLen, &unitCode)
	if errors.Is(err, sql.ErrNoRows) {
		return nil, errAttributeNotFound
	}
	if err != nil {
		return nil, err
	}
	d := &AttributeDetail{AttributeRef: a, Translations: translations(kk, ru), Synonyms: []struct{}{}, Mappings: []struct{}{}}
	d.Metadata = rules(lo, hi, maxLen)
	d.Metadata["value_type"], d.Metadata["managed"] = kind, a.Source
	if unitCode.Valid {
		d.Metadata["unit_code"] = unitCode.String
	}
	d.Options = []OptionInfo{}
	if listOptions(kind) {
		if d.Options, err = r.options(ctx, lang, id, a.Source); err != nil {
			return nil, err
		}
	}
	return d, nil
}

// Bindings: the categories whose active template has the attribute.
func (r *Repository) Bindings(ctx context.Context, lang string, id int64) (Items[Binding], error) {
	rows, err := r.db.QueryContext(ctx, `
		WITH RECURSIVE up AS (
			SELECT c.id AS start, c.id, c.parent_id, `+name(lang, "c")+` AS name, 0 AS depth FROM categories c
			UNION ALL SELECT up.start, p.id, p.parent_id, `+name(lang, "p")+`, up.depth + 1 FROM categories p JOIN up ON p.id = up.parent_id)
		SELECT c.id, c.slug, `+name(lang, "c")+`,
			(SELECT string_agg(up.name, ' / ' ORDER BY up.depth DESC) FROM up WHERE up.start = c.id),
			ta.required, ta.filter <> 'none', ta.variant, a.value_type = 'multi_enum', t.managed,
			(SELECT count(*) FROM product_attribute_values pv JOIN products p ON p.id = pv.product_id
				WHERE pv.attribute_id = a.id AND p.category_id = c.id)
		FROM attributes a
		JOIN template_attributes ta ON ta.attribute_id = a.id
		JOIN attribute_template_versions v ON v.id = ta.version_id AND v.status = 'active'
		JOIN attribute_templates t ON t.id = v.template_id
		JOIN category_templates ct ON ct.template_id = t.id
		JOIN categories c ON c.id = ct.category_id
		WHERE a.id = $1 ORDER BY 4`, id)
	if err != nil {
		return Items[Binding]{}, err
	}
	defer rows.Close()
	out := Items[Binding]{Items: []Binding{}}
	for rows.Next() {
		var b Binding
		if err := rows.Scan(&b.CategoryID, &b.CategoryCode, &b.CategoryName, &b.CategoryPath,
			&b.IsRequired, &b.IsFilterable, &b.IsVariant, &b.IsMultiple, &b.Source, &b.ProductsWithValues); err != nil {
			return out, err
		}
		b.ID, b.Status, b.EffectiveInCategories = b.CategoryID, "active", 1
		out.Items = append(out.Items, b)
	}
	return out, rows.Err()
}

// ---------- units, brands, countries ----------

func (r *Repository) Units(ctx context.Context) (Items[Unit], error) {
	rows, err := r.db.QueryContext(ctx, `SELECT code, quantity, is_base, symbol_kk, symbol_ru, to_base::text
		FROM measure_units ORDER BY quantity, to_base, code`)
	if err != nil {
		return Items[Unit]{}, err
	}
	defer rows.Close()
	out := Items[Unit]{Items: []Unit{}}
	for rows.Next() {
		var u Unit
		var kk, ru string
		if err := rows.Scan(&u.Code, &u.Quantity, &u.IsBase, &kk, &ru, &u.toBase); err != nil {
			return out, err
		}
		u.ID = len(out.Items) + 1
		u.Symbols = map[string]string{"kk": kk, "ru": ru}
		u.Names = u.Symbols
		out.Items = append(out.Items, u)
	}
	return out, rows.Err()
}

// Convert: the value in another unit of the same quantity; PostgreSQL NUMERIC, no float.
func (r *Repository) Convert(ctx context.Context, value, from, to string) (map[string]any, error) {
	if _, err := strconv.ParseFloat(value, 64); err != nil || len(value) > 40 {
		return nil, errValue
	}
	units, err := r.Units(ctx)
	if err != nil {
		return nil, err
	}
	var f, t *Unit
	for i := range units.Items {
		switch units.Items[i].Code {
		case from:
			f = &units.Items[i]
		case to:
			t = &units.Items[i]
		}
	}
	if f == nil || t == nil {
		return nil, errUnitNotFound
	}
	if f.Quantity != t.Quantity {
		return nil, errUnitsDiffer
	}
	var result string
	if err := r.db.QueryRowContext(ctx, `SELECT trim_scale($1::numeric * $2::numeric / $3::numeric)::text`, value, f.toBase, t.toBase).Scan(&result); err != nil {
		return nil, errValue
	}
	return map[string]any{"result": json.Number(result), "from": f, "to": t}, nil
}

func (r *Repository) Brands(ctx context.Context, q string, limit, offset int) (Page[Brand], error) {
	rows, err := r.db.QueryContext(ctx, `
		SELECT b.id, b.name, NULLIF(b.country, ''), b.is_published,
			(SELECT count(*) FROM products p WHERE p.brand_id = b.id),
			(SELECT count(DISTINCT p.category_id) FROM products p WHERE p.brand_id = b.id),
			count(*) OVER ()
		FROM brands b WHERE ($1 = '' OR b.name ILIKE $2)
		ORDER BY lower(b.name) LIMIT $3 OFFSET $4`, q, like(q), limit, offset)
	if err != nil {
		return Page[Brand]{}, err
	}
	defer rows.Close()
	out := Page[Brand]{Items: []Brand{}}
	for rows.Next() {
		var b Brand
		if err := rows.Scan(&b.ID, &b.Name, &b.CountryCode, &b.IsActive, &b.Products, &b.Categories, &out.Total); err != nil {
			return out, err
		}
		b.Slug, b.Source = strconv.FormatInt(b.ID, 10), source
		if b.CountryCode != nil && details.Lookup(b.CountryCode) == nil {
			b.CountryCode = nil // brands.country is display text, not always a code
		}
		out.Items = append(out.Items, b)
	}
	return out, rows.Err()
}

func Countries(lang string) Items[Country] {
	all := details.Countries()
	out := Items[Country]{Items: make([]Country, 0, len(all))}
	for _, c := range all {
		n := c.NameKK
		if lang == "ru" {
			n = c.NameRU
		}
		out.Items = append(out.Items, Country{Code: c.Code, Name: n})
	}
	return out
}

// ---------- overview ----------

func (r *Repository) Overview(ctx context.Context) (*Overview, error) {
	o := &Overview{ProductsByStatus: map[string]int{}, Confirmation: []struct{}{}, RecentImports: []struct{}{}}
	var published, archived, blocked int
	err := r.db.QueryRowContext(ctx, `SELECT
		(SELECT count(*) FROM categories),
		(SELECT count(*) FROM categories WHERE parent_id IS NULL),
		(SELECT count(*) FROM categories c WHERE NOT EXISTS (SELECT 1 FROM categories k WHERE k.parent_id = c.id)),
		(SELECT count(*) FROM attributes),
		(SELECT count(*) FROM attribute_options),
		(SELECT count(*) FROM products),
		(SELECT count(*) FROM products WHERE is_active AND blocked_at IS NULL),
		(SELECT count(*) FROM products WHERE NOT is_active AND blocked_at IS NULL),
		(SELECT count(*) FROM products WHERE blocked_at IS NOT NULL),
		(SELECT count(*) FROM brands),
		(SELECT count(*) FROM companies WHERE is_supplier AND status = 'active'),
		(SELECT count(*) FROM offers WHERE is_demo OR owner_state = 'published'),
		(SELECT count(*) FROM measure_units)`).Scan(
		&o.Categories, &o.RootCategories, &o.LeafCategories, &o.Attributes, &o.AttributeOptions,
		&o.Products, &published, &archived, &blocked, &o.Brands, &o.Sellers, &o.Offers, &o.Units)
	o.Subcategories = o.Categories - o.RootCategories
	o.Variants = o.Products
	o.ProductsByStatus["published"], o.ProductsByStatus["archived"], o.ProductsByStatus["blocked"] = published, archived, blocked
	o.CategoriesByClass = map[string]int{classReal: o.Categories}
	return o, err
}

// ---------- products ----------

// statusSQL: the KASPIGOODS status of a card p.
const statusSQL = `CASE WHEN p.blocked_at IS NOT NULL THEN 'blocked' WHEN p.is_active THEN 'published' ELSE 'archived' END`

// priceSQL: the lowest retail price and the number of public offers of p (real
// ones only through offers.PublicView, demo ones by offers.DemoCondition).
const priceSQL = `LEFT JOIN LATERAL (SELECT min(x.price_tiyn) AS min_tiyn, count(*) AS n FROM (
		SELECT o.price_tiyn FROM ` + offers.PublicView + ` o WHERE o.product_id = p.id
		UNION ALL SELECT o.price_tiyn FROM offers o JOIN companies s ON s.id = o.supplier_company_id
			WHERE o.product_id = p.id AND ` + offers.DemoCondition + `) x) pr ON TRUE`

// productSorts: the only orders a client may ask for.
var productSorts = map[string]string{
	"updated": "p.updated_at DESC, p.id DESC",
	"created": "p.created_at DESC, p.id DESC",
	"name":    "2, p.id",
	"id":      "p.id DESC",
}

type ProductFilter struct {
	Q        string
	Status   string
	BrandID  int64
	Demo     string // "", "true", "false"
	Category int64
	Sort     string
	Limit    int
	Offset   int
}

func (r *Repository) Products(ctx context.Context, lang string, f ProductFilter) (Page[ProductListItem], error) {
	order, ok := productSorts[f.Sort]
	if !ok {
		order = productSorts["updated"]
	}
	rows, err := r.db.QueryContext(ctx, `
		WITH RECURSIVE down AS (SELECT id FROM categories WHERE id = $5
			UNION ALL SELECT c.id FROM categories c JOIN down ON c.parent_id = down.id)
		SELECT p.id, `+name(lang, "p")+`, p.catalog_no, p.slug, p.brand, NULLIF(p.model, ''), p.category_id, cat.slug, `+name(lang, "cat")+`,
			`+statusSQL+`, p.is_demo, p.updated_at,
			(SELECT count(*) FROM product_attribute_values v WHERE v.product_id = p.id), pr.min_tiyn, pr.n, count(*) OVER ()
		FROM products p JOIN categories cat ON cat.id = p.category_id `+priceSQL+`
		WHERE ($1 = '' OR p.name_kk ILIKE $2 OR p.name_ru ILIKE $2 OR p.catalog_no ILIKE $2 OR p.gtin ILIKE $2 OR p.mpn ILIKE $2 OR p.model ILIKE $2 OR p.slug ILIKE $2)
			AND ($3 = '' OR `+statusSQL+` = $3)
			AND ($4 = 0 OR p.brand_id = $4)
			AND ($5 = 0 OR p.category_id IN (SELECT id FROM down))
			AND ($6 = '' OR p.is_demo = ($6 = 'true'))
		ORDER BY `+order+` LIMIT $7 OFFSET $8`,
		f.Q, like(f.Q), f.Status, f.BrandID, f.Category, f.Demo, f.Limit, f.Offset)
	if err != nil {
		return Page[ProductListItem]{}, err
	}
	defer rows.Close()
	out := Page[ProductListItem]{Items: []ProductListItem{}}
	for rows.Next() {
		var p ProductListItem
		var minTiyn sql.NullInt64
		if err := rows.Scan(&p.ID, &p.Name, &p.SKU, &p.Slug, &p.Brand, &p.Model, &p.PrimaryCategoryID, &p.PrimaryCategoryCode,
			&p.PrimaryCategoryName, &p.Status, &p.IsDemo, &p.UpdatedAt, &p.AttributeValues, &minTiyn, &p.Offers, &out.Total); err != nil {
			return out, err
		}
		if minTiyn.Valid {
			n := tenge(minTiyn.Int64)
			p.MinPrice = &n
		}
		p.Variants, p.Source = 1, source
		out.Items = append(out.Items, p)
	}
	return out, rows.Err()
}

func (r *Repository) Product(ctx context.Context, lang string, id int64) (*ProductCard, error) {
	var c ProductCard
	var kk, ru, descKK, descRU, unit, manufacturer string
	var gtin, gtinKind, gtinSource, requestCompany sql.NullString
	var cat CategoryRef
	var templateVersion, requestID sql.NullInt64
	var byModerator bool
	var d details.Details
	err := r.db.QueryRowContext(ctx, levels+`SELECT p.id, p.catalog_no, p.slug, p.brand_id, p.brand, NULLIF(p.mpn, ''), p.country_code,
			`+statusSQL+`, p.version, p.is_demo, p.created_at, p.updated_at, `+name(lang, "p")+`, p.name_kk, p.name_ru,
			p.description_kk, p.description_ru, p.unit, p.manufacturer, NULLIF(p.model, ''), p.gtin, p.template_version_id,
			p.gtin_source_kind, p.gtin_source, rq.id, rq.company,
			EXISTS (SELECT 1 FROM catalog_events e WHERE e.product_id = p.id AND e.action = 'card_created'),
			`+details.Columns("p")+`,
			cat.id, cat.slug, `+name(lang, "cat")+`, cat.is_active, NOT EXISTS (SELECT 1 FROM categories k WHERE k.parent_id = cat.id)
		FROM products p JOIN categories cat ON cat.id = p.category_id
		LEFT JOIN LATERAL (SELECT r.id, co.name AS company FROM catalog_requests r JOIN companies co ON co.id = r.company_id
			WHERE r.product_id = p.id AND r.kind = 'new' ORDER BY r.id LIMIT 1) rq ON TRUE
		WHERE p.id = $1`, id).Scan(append(append([]any{
		&c.ID, &c.SKU, &c.Slug, &c.BrandID, &c.Brand, &c.ManufacturerPartNumber, &c.CountryOfOrigin,
		&c.Status, &c.Version, &c.IsDemo, &c.CreatedAt, &c.UpdatedAt, &c.Name, &kk, &ru,
		&descKK, &descRU, &unit, &manufacturer, &c.Model, &gtin, &templateVersion,
		&gtinKind, &gtinSource, &requestID, &requestCompany, &byModerator}, d.Dest()...),
		&cat.ID, &cat.Code, &cat.Name, &cat.IsActive, &cat.IsLeaf)...)
	if errors.Is(err, sql.ErrNoRows) {
		return nil, errProductNotFound
	}
	if err != nil {
		return nil, err
	}
	if manufacturer != "" {
		c.Manufacturer = &manufacturer
	}
	c.Source, c.SourceName = source, sourceName
	path, err := r.path(ctx, lang, cat.ID)
	if err != nil {
		return nil, err
	}
	names := make([]string, len(path))
	for i, n := range path {
		names[i] = n.Name
	}
	cat.Path, cat.IsPrimary, cat.DataClass, cat.Source = strings.Join(names, " / "), true, classReal, source
	if c.IsDemo {
		cat.DataClass = classDemo
	}
	c.PrimaryCategory, c.Categories = cat, []CategoryRef{cat}
	c.Translations = []ProductTranslation{
		{Locale: "kk", Name: kk, Description: &descKK, TranslationMethod: methodManual, ReviewStatus: reviewApproved},
		{Locale: "ru", Name: ru, Description: &descRU, TranslationMethod: methodManual, ReviewStatus: reviewApproved},
	}
	c.ExtraAttributes = map[string]any{"unit": unit}
	if templateVersion.Valid {
		c.ExtraAttributes["template_version_id"] = templateVersion.Int64
	}
	// The details of internal/details the KASPIGOODS card has no field for.
	for k, v := range map[string]*int64{"net_weight_g": d.NetWeightG, "gross_weight_g": d.GrossWeightG,
		"package_length_mm": d.LengthMM, "package_width_mm": d.WidthMM, "package_height_mm": d.HeightMM} {
		if v != nil {
			c.ExtraAttributes[k] = *v
		}
	}
	if c.Values, err = r.values(ctx, lang, id); err != nil {
		return nil, err
	}
	var barcodes []string
	c.Identifiers = []Identifier{}
	if c.SKU != nil {
		src := source // the number is given by QURYLYS
		c.Identifiers = append(c.Identifiers, Identifier{ID: 1, Kind: "identifier", Type: "other", Scope: "catalog_no", Value: *c.SKU, IsPrimary: true, Source: &src})
	}
	if c.ManufacturerPartNumber != nil {
		c.Identifiers = append(c.Identifiers, Identifier{ID: 2, Kind: "identifier", Type: "mpn", Scope: "global", Value: *c.ManufacturerPartNumber})
	}
	if gtin.Valid {
		valid := true // only confirmed GTIN-14 reach a card
		c.Identifiers = append(c.Identifiers, Identifier{ID: 3, Kind: "barcode", Type: "GTIN14", Scope: "global", Value: gtin.String,
			GTIN14: &gtin.String, CheckDigitValid: &valid, IsPrimary: true})
		if gtinKind.Valid { // who confirmed it: the kind of the source (cards.ConfirmGTIN)
			c.Identifiers[len(c.Identifiers)-1].Source = &gtinKind.String
		}
		barcodes = append(barcodes, gtin.String)
	}
	// A QURYLYS card is one variant: another size or colour is another card
	// with its own GTIN. Its axes are the values of the variant characteristics.
	axes := []AttrValue{}
	for _, v := range c.Values {
		if v.isVariant {
			axes = append(axes, v)
		}
	}
	c.Variants = []Variant{{ID: c.ID, SKU: c.SKU, IsDefault: true, Status: c.Status, Values: axes, Barcodes: append([]string{}, barcodes...)}}
	if c.Media, err = r.media(ctx, id); err != nil {
		return nil, err
	}
	if c.Offers, err = r.publicOffers(ctx, id); err != nil {
		return nil, err
	}
	c.Sources = sources(lang, c.IsDemo, requestID, requestCompany, byModerator, gtinKind, gtinSource, len(c.Media))
	c.Validation = []Violation{}
	return &c, nil
}

// values: the characteristics of a card, one row per chosen option of a list.
func (r *Repository) values(ctx context.Context, lang string, id int64) ([]AttrValue, error) {
	rows, err := r.db.QueryContext(ctx, `
		SELECT a.id, a.code, `+name(lang, "a")+`, a.value_type, `+unitCol(lang, "a")+`, v.value, v.value_number::text, v.value_base::text,
			COALESCE(ta.position, 100000 + a.id::int % 100000), ta.attribute_id IS NOT NULL,
			o.id, o.code, `+name(lang, "o")+`, COALESCE(ta.variant, FALSE)
		FROM product_attribute_values v
		JOIN products p ON p.id = v.product_id
		JOIN attributes a ON a.id = v.attribute_id
		LEFT JOIN template_attributes ta ON ta.version_id = p.template_version_id AND ta.attribute_id = a.id
		LEFT JOIN product_attribute_options po ON po.product_id = v.product_id AND po.attribute_id = v.attribute_id
		LEFT JOIN attribute_options o ON o.id = po.option_id
		WHERE v.product_id = $1 ORDER BY 9, o.position NULLS FIRST`, id)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	out := []AttrValue{}
	for rows.Next() {
		var v AttrValue
		var kind, text string
		var number, base, optName sql.NullString
		if err := rows.Scan(&v.AttributeID, &v.AttributeCode, &v.AttributeName, &kind, &v.AttributeUnit, &text, &number, &base,
			&v.Position, &v.InCategory, &v.OptionID, &v.OptionCode, &optName, &v.isVariant); err != nil {
			return nil, err
		}
		v.ID, v.DataType, v.Unit = v.AttributeID, dataType(kind), v.AttributeUnit
		if base.Valid {
			v.ValueNormalized = &base.String
		}
		switch kind {
		case "enum", "multi_enum":
			v.Display = optName.String
		case "boolean":
			b := text == "true"
			v.ValueBoolean = &b
			v.Display = yesNo(lang, b)
		case "integer":
			n := json.Number(number.String)
			v.ValueInteger = &n
			v.Display = withUnit(text, v.AttributeUnit)
		case "number":
			v.ValueDecimal = &number.String
			v.Display = withUnit(text, v.AttributeUnit)
		default: // text, groups
			s := text
			v.ValueString = &s
			v.Display = withUnit(text, v.AttributeUnit)
		}
		out = append(out, v)
	}
	return out, rows.Err()
}

func yesNo(lang string, b bool) string {
	switch {
	case lang == "ru" && b:
		return "Да"
	case lang == "ru":
		return "Нет"
	case b:
		return "Иә"
	default:
		return "Жоқ"
	}
}

func withUnit(v string, unit *string) string {
	if unit == nil {
		return v
	}
	return v + " " + *unit
}

func (r *Repository) media(ctx context.Context, id int64) ([]Media, error) {
	rows, err := r.db.QueryContext(ctx, `SELECT i.id, i.width, i.height, l.position
		FROM product_image_links l JOIN product_images i ON i.id = l.image_id WHERE l.product_id = $1 ORDER BY l.position`, id)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	out := []Media{}
	for rows.Next() {
		var m Media
		var w, h int
		if err := rows.Scan(&m.ID, &w, &h, &m.SortOrder); err != nil {
			return nil, err
		}
		url, mime, src := fmt.Sprintf("/api/v1/product-images/%d", m.ID), "image/jpeg", source
		m.MediaType, m.SourceURL, m.MimeType, m.Width, m.Height = "image", &url, &mime, &w, &h
		// QURYLYS keeps no licence of a photo: the type stays empty, not guessed.
		m.IsPrimary, m.Alt, m.Source = m.SortOrder == 1, map[string]string{}, &src
		out = append(out, m)
	}
	return out, rows.Err()
}

// sources: what QURYLYS recorded about the origin of the card. A card that
// came from neither a request, a moderator nor the seed has no product row.
func sources(lang string, demo bool, request sql.NullInt64, company sql.NullString, byModerator bool,
	gtinKind, gtinSource sql.NullString, photos int) []SourceUse {
	ru := lang == "ru"
	say := func(kk, r string) string {
		if ru {
			return r
		}
		return kk
	}
	out := []SourceUse{}
	switch {
	case demo:
		out = append(out, SourceUse{Source: "demo", Name: say("Демо-деректер (seed)", "Демо-данные (seed)"), Kind: "demo", IsDemo: true, Entity: "product", Count: 1})
	case request.Valid:
		out = append(out, SourceUse{Source: "request", Name: fmt.Sprintf(say("№%d өтінім · %s", "Заявка №%d · %s"), request.Int64, company.String),
			Kind: "supplier", Entity: "product", Count: 1})
	case byModerator:
		out = append(out, SourceUse{Source: "moderator", Name: say("Каталог модераторы жасады", "Создана модератором каталога"), Kind: "manual", Entity: "product", Count: 1})
	}
	if gtinKind.Valid {
		out = append(out, SourceUse{Source: gtinKind.String, Name: gtinSource.String, Kind: "gtin", IsDemo: demo, Entity: "barcodes", Count: 1})
	}
	if photos > 0 {
		out = append(out, SourceUse{Source: source, Name: say("QURYLYS-ке жүктелген", "Загружены в QURYLYS"), Kind: "upload", IsDemo: demo, Entity: "media", Count: photos})
	}
	return out
}

// publicOffers: exactly what the public card shows (offers.ListByProduct).
func (r *Repository) publicOffers(ctx context.Context, id int64) ([]Offer, error) {
	list, err := r.offers.ListByProduct(ctx, id)
	if err != nil {
		return nil, err
	}
	out := make([]Offer, 0, len(list))
	for _, o := range list {
		oid, status, method := o.ID, "published", methodManual
		out = append(out, Offer{
			SellerID: o.Supplier.ID, SellerCode: o.Supplier.Slug, Seller: o.Supplier.Name,
			MatchStatus: statusConfirmed, MatchMethod: &method, OfferID: &oid, Status: &status,
			StockAvailable: json.Number(o.StockQuantity),
			Prices: []Price{{City: o.City, PriceType: "retail", Amount: tenge(o.Retail.Price.AmountTiyn),
				Currency: o.Retail.Price.Currency, ValidFrom: o.UpdatedAt, IsCurrent: true}},
			Source: source, SourceIsDemo: o.IsDemo,
		})
	}
	return out, nil
}

// Manufacturers: the distinct names of cards, the most used first.
func (r *Repository) Manufacturers(ctx context.Context, q string) ([]Manufacturer, error) {
	rows, err := r.db.QueryContext(ctx, `
		SELECT manufacturer, count(*) FROM products
		WHERE manufacturer <> '' AND ($1 = '' OR manufacturer ILIKE $2)
		GROUP BY manufacturer ORDER BY count(*) DESC, manufacturer LIMIT 200`, q, like(q))
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	out := []Manufacturer{}
	for rows.Next() {
		var m Manufacturer
		if err := rows.Scan(&m.Name, &m.Products); err != nil {
			return nil, err
		}
		out = append(out, m)
	}
	return out, rows.Err()
}

// GTINCard: the card with this normalized GTIN, nil if there is none.
func (r *Repository) GTINCard(ctx context.Context, lang, g string) (*GTINCard, error) {
	var c GTINCard
	err := r.db.QueryRowContext(ctx, `SELECT p.id, `+name(lang, "p")+`, p.catalog_no, p.is_demo FROM products p WHERE p.gtin = $1`, g).
		Scan(&c.ID, &c.Name, &c.SKU, &c.IsDemo)
	if errors.Is(err, sql.ErrNoRows) {
		return nil, nil
	}
	return &c, err
}
