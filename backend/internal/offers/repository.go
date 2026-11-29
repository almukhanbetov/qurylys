package offers

import (
	"context"
	"database/sql"
	"fmt"

	"github.com/qurylys/qurylys/backend/internal/auth"
	"github.com/qurylys/qurylys/backend/internal/companies"
)

type Repository struct {
	db *sql.DB
}

func NewRepository(db *sql.DB) *Repository { return &Repository{db: db} }

// productVisible is the public card rule (products.PublicCardSQL; the
// products package depends on this one, so the text is repeated here).
const productVisible = `SELECT EXISTS (
	SELECT 1 FROM products p JOIN categories cat ON cat.id = p.category_id
	WHERE p.id = $1 AND p.is_active AND p.blocked_at IS NULL AND cat.is_active)`

// ProductVisible reports whether the product exists and is shown in the catalogue.
func (r *Repository) ProductVisible(ctx context.Context, productID int64) (bool, error) {
	var ok bool
	if err := r.db.QueryRowContext(ctx, productVisible, productID).Scan(&ok); err != nil {
		return false, fmt.Errorf("check product: %w", err)
	}
	return ok, nil
}

// offerColumns are the public columns of a real (public_offers) or demo
// (offers) row aliased o, with the company as s.
const offerColumns = `o.id AS offer_id, s.id AS supplier_id, s.slug, s.name, NULLIF(btrim(s.city), ''),
	o.price_tiyn, o.currency, o.retail_sale_mode, trim_scale(o.min_order_quantity)::text, trim_scale(o.retail_step)::text,
	COALESCE(trim_scale(o.pack_size)::text, ''), trim_scale(o.stock_quantity)::text, o.vat_status,
	o.delivery_available, o.delivery_days_min, o.delivery_days_max, o.delivery_terms_kk, o.delivery_terms_ru,
	o.city, o.updated_at`

// ListByProduct returns the real public offers, then the demo offers. Within
// each group: retail in stock first, then by retail price per base unit.
func (r *Repository) ListByProduct(ctx context.Context, productID int64) ([]Offer, error) {
	q := `SELECT * FROM (
		SELECT ` + offerColumns + `, FALSE AS is_demo, (` + RetailInStock + `) AS in_stock
		FROM ` + PublicView + ` o JOIN companies s ON s.id = o.supplier_company_id
		WHERE o.product_id = $1
		UNION ALL
		SELECT ` + offerColumns + `, TRUE, (` + RetailInStock + `)
		FROM offers o JOIN companies s ON s.id = o.supplier_company_id
		WHERE o.product_id = $1 AND ` + DemoCondition + `
	) x ORDER BY is_demo, in_stock DESC, price_tiyn ASC, offer_id ASC`
	rows, err := r.db.QueryContext(ctx, q, productID)
	if err != nil {
		return nil, fmt.Errorf("list offers: %w", err)
	}
	defer rows.Close()
	out := []Offer{}
	for rows.Next() {
		var o Offer
		var inStock bool
		if err := rows.Scan(&o.ID, &o.Supplier.ID, &o.Supplier.Slug, &o.Supplier.Name, &o.Supplier.City,
			&o.Retail.Price.AmountTiyn, &o.Retail.Price.Currency, &o.Retail.SaleMode, &o.Retail.Min, &o.Retail.Step,
			&o.PackSize, &o.StockQuantity, &o.VATStatus,
			&o.DeliveryAvailable, &o.DeliveryDaysMin, &o.DeliveryDaysMax, &o.DeliveryTermsKK, &o.DeliveryTermsRU,
			&o.City, &o.UpdatedAt, &o.IsDemo, &inStock); err != nil {
			return nil, fmt.Errorf("scan offer: %w", err)
		}
		o.Retail.calculate(o.PackSize, o.StockQuantity)
		o.Supplier.IsDemo, o.Supplier.Verified = o.IsDemo, !o.IsDemo
		o.Price, o.MinOrderQuantity, o.IsAvailable = o.Retail.Price, o.Retail.Min, o.Retail.InStock
		out = append(out, o)
	}
	return out, rows.Err()
}

// verifiedBuyer is the condition for closed prices (N1, N7), alias b: an
// active real buyer company with a current verification.
const verifiedBuyer = `b.status = 'active' AND b.is_buyer AND b.verified_request_id IS NOT NULL AND NOT b.is_demo`

// Prices returns the wholesale levels of the product's public offers for a
// member of the selected verified buyer company. Checked on every request:
// membership, the selected company, then the company itself; the price query
// repeats the company condition, so a verification lost meanwhile returns none.
func (r *Repository) Prices(ctx context.Context, p auth.Principal, companyID, productID int64) (*Prices, error) {
	if _, err := companies.Authorize(ctx, r.db, p, companyID, false, false); err != nil {
		return nil, err
	}
	var allowed bool
	if err := r.db.QueryRowContext(ctx, `SELECT EXISTS (SELECT 1 FROM companies b WHERE b.id = $1 AND `+verifiedBuyer+`)`,
		companyID).Scan(&allowed); err != nil {
		return nil, err
	}
	if !allowed {
		return nil, errNotBuyer
	}
	visible, err := r.ProductVisible(ctx, productID)
	if err != nil {
		return nil, err
	}
	if !visible {
		return nil, errProductNotFound
	}
	rows, err := r.db.QueryContext(ctx, `
		SELECT o.id, t.level, t.price_tiyn, o.currency, t.sale_mode, trim_scale(t.min_quantity)::text, trim_scale(t.step_quantity)::text,
			COALESCE(trim_scale(o.pack_size)::text, ''), trim_scale(o.stock_quantity)::text
		FROM `+PublicView+` o JOIN offer_price_tiers t ON t.offer_id = o.id
		WHERE o.product_id = $1 AND EXISTS (SELECT 1 FROM companies b WHERE b.id = $2 AND `+verifiedBuyer+`)
		ORDER BY o.id, t.level`, productID, companyID)
	if err != nil {
		return nil, fmt.Errorf("closed prices: %w", err)
	}
	defer rows.Close()
	out := &Prices{CompanyID: companyID, ProductID: productID, Offers: []ClosedLevels{}}
	for rows.Next() {
		var id int64
		var level, pack, stock string
		var l Level
		if err := rows.Scan(&id, &level, &l.Price.AmountTiyn, &l.Price.Currency, &l.SaleMode, &l.Min, &l.Step, &pack, &stock); err != nil {
			return nil, err
		}
		l.calculate(pack, stock)
		if n := len(out.Offers); n == 0 || out.Offers[n-1].OfferID != id {
			out.Offers = append(out.Offers, ClosedLevels{OfferID: id})
		}
		c := &out.Offers[len(out.Offers)-1]
		if level == "wholesale" {
			c.Wholesale = &l
		} else {
			c.LargeWholesale = &l
		}
	}
	return out, rows.Err()
}
