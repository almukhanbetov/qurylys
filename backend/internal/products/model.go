package products

import (
	"encoding/json"
	"time"

	"github.com/qurylys/qurylys/backend/internal/details"
)

// Units allowed by the products_unit_valid constraint (migration 00004).
var Units = []string{"piece", "set", "kg", "tonne", "bag", "m", "m2", "m3", "litre", "pack", "roll", "sheet", "pallet"}

// Money is an exact amount in tiyn (1 KZT = 100 tiyn). See docs/money.md.
type Money struct {
	AmountTiyn int64  `json:"amount_tiyn"`
	Currency   string `json:"currency"`
}

type CategoryRef struct {
	ID     int64  `json:"id"`
	Slug   string `json:"slug"`
	NameKK string `json:"name_kk"`
	NameRU string `json:"name_ru"`
}

// ListItem is a product card in the catalogue list.
type ListItem struct {
	ID   int64  `json:"id"`
	Slug string `json:"slug"`
	// CatalogNo is the platform article of the card; not the seller's SKU.
	CatalogNo string `json:"catalog_no"`
	// GTIN is shown only when confirmed.
	GTIN   *string `json:"gtin"`
	NameKK string  `json:"name_kk"`
	NameRU string  `json:"name_ru"`
	Brand  *string `json:"brand"`
	// BrandID is set only for cards explicitly linked to the brand directory.
	BrandID  *int64      `json:"brand_id"`
	Unit     string      `json:"unit"`
	IsDemo   bool        `json:"is_demo"`
	Category CategoryRef `json:"category"`
	// MinPrice is the lowest retail price (РРЦ, per base unit) among real
	// public offers whose retail level is in stock; null when there are none.
	// Demo offers never count (C5, R7). Rule: docs/catalog.md.
	MinPrice *Money `json:"min_price"`
	// OfferCount counts the same offers as MinPrice.
	OfferCount int `json:"offer_count"`
	// DemoMinPrice and DemoOfferCount: the same over demo offers, shown apart
	// with a "demo price" label and never compared with real prices.
	DemoMinPrice   *Money `json:"demo_min_price"`
	DemoOfferCount int    `json:"demo_offer_count"`
	// StockQuantity is the total stock, in base units, of the offers counted in
	// OfferCount; null when there are none.
	StockQuantity *string `json:"stock_quantity"`
	// ImageID is the main photo (GET /product-images/:id), null when there is none.
	ImageID    *int64      `json:"image_id"`
	Attributes []Attribute `json:"attributes"`
	CreatedAt  time.Time   `json:"created_at"`
}

type Attribute struct {
	Key    string `json:"key"`
	NameKK string `json:"name_kk"`
	NameRU string `json:"name_ru"`
	// Value is the text of older and demo cards and of clients without the
	// two fields below; a card filled in by a template has the text by language.
	Value   string `json:"value"`
	ValueKK string `json:"value_kk,omitempty"`
	ValueRU string `json:"value_ru,omitempty"`
}

// Detail is the full product card for GET /products/:id.
type Detail struct {
	ListItem
	DescriptionKK string          `json:"description_kk"`
	DescriptionRU string          `json:"description_ru"`
	Details       details.Details `json:"details"`
	// Country is the name of details.country_code.
	Country *details.Country `json:"country"`
	// ImageIDs: all photos, the main one first.
	ImageIDs []int64 `json:"image_ids"`
	// CategoryPath goes from the root category down to the product's category.
	CategoryPath []CategoryRef `json:"category_path"`
	UpdatedAt    time.Time     `json:"updated_at"`
}

// Sort is a whitelisted sort key; see sortClauses in repository.go.
type Sort string

const (
	SortNewest    Sort = "newest"
	SortPriceAsc  Sort = "price_asc"
	SortPriceDesc Sort = "price_desc"
	SortOffers    Sort = "offers"
)

const (
	DefaultPageSize = 12
	MaxPageSize     = 48
	MaxQueryLength  = 100
	MaxSearchTerms  = 5
)

// ListFilter is the validated input of the list query.
type ListFilter struct {
	// Terms are search words; a product matches when every term is found in
	// its Kazakh or Russian name, brand, catalogue article, confirmed GTIN or
	// the seller article of one of its public offers (C3).
	Terms        []string
	CategorySlug string
	// BrandID: only cards linked to this brand (0 = any).
	BrandID int64
	// SupplierID: only cards with a public offer of this supplier; price and
	// count are then that supplier's own (0 = any).
	SupplierID int64
	// GTIN: the 14-digit form of a scanned or typed barcode, exact match ("" = any).
	GTIN string
	// PriceMin and PriceMax limit MinPrice, in tiyn (0 = no limit). Cards
	// without real offers in stock, demo cards included, never match (R7).
	PriceMin, PriceMax int64
	// InStock: only cards with a real public offer whose retail level is in stock.
	InStock bool
	// Attrs: filters by the characteristics of the category template; only
	// with CategorySlug (filters.go).
	Attrs    []AttrFilter
	Sort     Sort
	Page     int
	PageSize int
	// categoryIDs: CategorySlug and its active subtree, resolved by the
	// service (Repository.CategoryIDs) before any query.
	categoryIDs []int64
	// termOptions: per search term, the values of lists (attribute_options)
	// whose kk or ru name contains it; resolved by the service.
	termOptions [][]int64
}

type Page struct {
	Items      []ListItem `json:"items"`
	Page       int        `json:"page"`
	PageSize   int        `json:"page_size"`
	Total      int        `json:"total"`
	TotalPages int        `json:"total_pages"`
}

func decodeAttributes(raw []byte) ([]Attribute, error) {
	attrs := []Attribute{}
	if len(raw) == 0 {
		return attrs, nil
	}
	if err := json.Unmarshal(raw, &attrs); err != nil {
		return nil, err
	}
	return attrs, nil
}
