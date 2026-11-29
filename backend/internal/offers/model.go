package offers

import (
	"net/http"
	"time"

	"github.com/qurylys/qurylys/backend/internal/httpx"
	"github.com/qurylys/qurylys/backend/internal/quantity"
)

// PublicView is the single definition of a publicly shown real offer
// (migration 00013, docs/catalog.md). Alias it as o. It has no closed prices.
const PublicView = "public_offers"

// RetailInStock: the stock covers the retail minimum, so the retail level can
// be ordered. Expects the offer as o. It decides min_price and offer_count;
// the display itself does not depend on stock (C6).
const RetailInStock = `o.stock_quantity >= o.min_order_quantity`

// DemoCondition is a demo offer shown separately with a "demo price" label
// (C5, R7). Expects the offer as o and its company as s. Demo offers never
// take part in real prices, comparison or sorting.
const DemoCondition = `o.is_demo AND o.is_active AND s.is_supplier AND s.status = 'active'`

var (
	errProductRequired = httpx.NewError(http.StatusBadRequest, "invalid_product_id", "product_id: must be a positive integer")
	errNotBuyer        = httpx.NewError(http.StatusForbidden, "wholesale_not_allowed",
		"Wholesale prices are shown to members of a verified buyer company")
	errProductNotFound = httpx.NewError(http.StatusNotFound, "product_not_found", "Product not found")
)

type Money struct {
	AmountTiyn int64  `json:"amount_tiyn"`
	Currency   string `json:"currency"`
}

type Supplier struct {
	ID   int64   `json:"id"`
	Slug string  `json:"slug"`
	Name string  `json:"name"`
	City *string `json:"city"`
	// Verified is true for every real supplier shown here; demo companies are
	// never verified (C5).
	Verified bool `json:"verified"`
	IsDemo   bool `json:"is_demo"`
}

// Level is one price level of an offer: the price per base unit, how it is
// sold and how much at least. Amounts are calculated by the server, half up,
// once (N4). The pack price is shown apart from the unit price, never mixed.
type Level struct {
	Price    Money  `json:"price"`
	SaleMode string `json:"sale_mode"`
	Min      string `json:"min_quantity"`
	Step     string `json:"step_quantity"`
	// PackPrice = price × pack size; null without a pack.
	PackPrice *Money `json:"pack_price"`
	// MinTotal = price × minimum quantity.
	MinTotal *Money `json:"min_total"`
	// InStock: the shared stock covers this level's minimum (C6).
	InStock bool `json:"in_stock"`
}

func (l *Level) calculate(pack, stock string) {
	minQ, _ := quantity.Parse(l.Min)
	stockQ, _ := quantity.Parse(stock)
	l.InStock = stockQ >= minQ
	if v, ok := quantity.Total(l.Price.AmountTiyn, minQ); ok {
		l.MinTotal = &Money{AmountTiyn: v, Currency: l.Price.Currency}
	}
	if packQ, ok := quantity.Parse(pack); ok && pack != "" {
		if v, ok := quantity.Total(l.Price.AmountTiyn, packQ); ok {
			l.PackPrice = &Money{AmountTiyn: v, Currency: l.Price.Currency}
		}
	}
}

// Offer is a public offer. Real offers come from PublicView, demo offers are
// marked is_demo and listed after the real ones.
type Offer struct {
	ID       int64    `json:"id"`
	Supplier Supplier `json:"supplier"`
	IsDemo   bool     `json:"is_demo"`
	// Retail is the recommended retail price (РРЦ), shown to everyone (N1).
	Retail Level `json:"retail"`
	// PackSize is base units per pack; empty when the offer has no pack.
	PackSize      string  `json:"pack_size"`
	StockQuantity string  `json:"stock_quantity"`
	VATStatus     *string `json:"vat_status"`
	// Price, MinOrderQuantity and IsAvailable repeat the retail level for
	// clients released before step 3.4.
	Price             Money     `json:"price"`
	MinOrderQuantity  string    `json:"min_order_quantity"`
	IsAvailable       bool      `json:"is_available"`
	DeliveryAvailable bool      `json:"delivery_available"`
	DeliveryDaysMin   *int      `json:"delivery_days_min"`
	DeliveryDaysMax   *int      `json:"delivery_days_max"`
	DeliveryTermsKK   string    `json:"delivery_terms_kk"`
	DeliveryTermsRU   string    `json:"delivery_terms_ru"`
	City              *string   `json:"city"`
	UpdatedAt         time.Time `json:"updated_at"`
}

// ClosedLevels are the wholesale levels of one public offer, for a member of a
// verified buyer company only (N1).
type ClosedLevels struct {
	OfferID        int64  `json:"offer_id"`
	Wholesale      *Level `json:"wholesale"`
	LargeWholesale *Level `json:"large_wholesale"`
}

type Prices struct {
	CompanyID int64          `json:"company_id"`
	ProductID int64          `json:"product_id"`
	Offers    []ClosedLevels `json:"offers"`
}
