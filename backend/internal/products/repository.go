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

// buildWhere returns the CTE prefix (for category subtree), the WHERE clause and args.
func buildWhere(f ListFilter) (cte string, where string, b *queryBuilder) {
	b = &queryBuilder{}
	conds := []string{PublicCardSQL}

	if f.CategorySlug != "" {
		cte = `WITH RECURSIVE subtree AS (
			SELECT id FROM categories WHERE slug = ` + b.arg(f.CategorySlug) + ` AND is_active
			UNION ALL
			SELECT c.id FROM categories c JOIN subtree t ON c.parent_id = t.id WHERE c.is_active
		) `
		conds = append(conds, "p.category_id IN (SELECT id FROM subtree)")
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

	// Seller articles are searched only among public offers: a hidden offer
	// changes neither the result nor the total (C3).
	for _, term := range f.Terms {
		ph := b.arg("%" + escapeLike(term) + "%")
		gtin := ""
		if g := gtinTerm(term); g != "" {
			gtin = " OR p.gtin = " + b.arg(g)
		}
		conds = append(conds, fmt.Sprintf(
			"(p.name_kk ILIKE %[1]s OR p.name_ru ILIKE %[1]s OR p.brand ILIKE %[1]s OR p.catalog_no ILIKE %[1]s OR p.mpn ILIKE %[1]s"+
				" OR EXISTS (SELECT 1 FROM "+offers.PublicView+" so WHERE so.product_id = p.id AND so.seller_sku ILIKE %[1]s)%[2]s)", ph, gtin))
	}

	return cte, "WHERE " + strings.Join(conds, " AND "), b
}

func (r *Repository) List(ctx context.Context, f ListFilter) ([]ListItem, int, error) {
	order, ok := sortClauses[f.Sort]
	if !ok {
		return nil, 0, fmt.Errorf("unsupported sort %q", f.Sort)
	}

	cte, where, b := buildWhere(f)

	countSQL := cte + `SELECT COUNT(*) FROM products p
		JOIN categories cat ON cat.id = p.category_id ` + where
	var total int
	if err := r.db.QueryRowContext(ctx, countSQL, b.args...).Scan(&total); err != nil {
		return nil, 0, fmt.Errorf("count products: %w", err)
	}
	if total == 0 {
		return []ListItem{}, 0, nil
	}

	supplier := ""
	if f.SupplierID > 0 {
		supplier = b.arg(f.SupplierID)
	}
	limit := b.arg(f.PageSize)
	offset := b.arg((f.Page - 1) * f.PageSize)
	listSQL := cte + `SELECT p.id, p.slug, p.catalog_no, p.gtin, p.name_kk, p.name_ru, p.brand, ` + publicBrandIDSQL + `, p.unit, p.is_demo,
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

// CategoryExists reports whether an active category with the slug exists.
func (r *Repository) CategoryExists(ctx context.Context, slug string) (bool, error) {
	var ok bool
	err := r.db.QueryRowContext(ctx,
		`SELECT EXISTS (SELECT 1 FROM categories WHERE slug = $1 AND is_active)`, slug).Scan(&ok)
	if err != nil {
		return false, fmt.Errorf("check category: %w", err)
	}
	return ok, nil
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
