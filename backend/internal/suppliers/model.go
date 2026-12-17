// Package suppliers is the public list of suppliers. It publishes an explicit,
// short set of fields (decisions A8 and A13): the company's names, its city and
// region, the fact that the platform verified it, and what its public offers
// already show: how many there are and whether any offers delivery. No
// contacts, addresses, BIN, members, documents, dates, comments, verification
// history or ERP data.
package suppliers

import (
	"net/http"

	"github.com/qurylys/qurylys/backend/internal/httpx"
)

const pageSize = 24

var errNotFound = httpx.NewError(http.StatusNotFound, "supplier_not_found", "Supplier not found")

// newDays: how long after the approval of its current verification a supplier
// is shown as new (A13).
const newDays = 30

// Region is a region or a city of republican significance by КАТО.
type Region struct {
	Code   string `json:"code"`
	NameKK string `json:"name_kk"`
	NameRU string `json:"name_ru"`
}

// Supplier is the whole public record. Add a field only with a decision that
// it may be published.
type Supplier struct {
	ID int64 `json:"id"`
	// Name is the registered name.
	Name           string  `json:"name"`
	CommercialName *string `json:"commercial_name"`
	City           *string `json:"city"`
	// Region is null for companies registered before КАТО.
	Region *Region `json:"region"`
	// Verified is always true for a listed supplier: unverified companies are
	// not public at all. It confirms the company check, not goods or deals.
	Verified bool `json:"verified"`
	IsNew    bool `json:"is_new"`
	// ProductCount equals the total of GET /products?supplier=:id.
	ProductCount int `json:"product_count"`
	// Delivery: at least one public offer has delivery.
	Delivery bool `json:"delivery"`
}

type Page struct {
	Items      []Supplier `json:"items"`
	Page       int        `json:"page"`
	PageSize   int        `json:"page_size"`
	Total      int        `json:"total"`
	TotalPages int        `json:"total_pages"`
	// Cities of public suppliers, for the filter.
	Cities []string `json:"cities"`
}

// Filter: values of one group are alternatives, groups narrow each other.
type Filter struct {
	Q          string
	Cities     []string
	Regions    []string
	Categories []string // slugs; subcategories are included
	BrandID    int64
	New        bool
	Sort       string
	Page       int
}

type RegionCount struct {
	Region
	Count int `json:"count"`
}

type CityCount struct {
	City string `json:"city"`
	// Region is the region's code, "" when unknown.
	Region string `json:"region"`
	Count  int    `json:"count"`
}

type CategoryCount struct {
	Slug  string `json:"slug"`
	Count int    `json:"count"`
}

// Filters describes all public suppliers: totals and the number of suppliers
// per filter value, regardless of the chosen filters.
type Filters struct {
	Suppliers  int             `json:"suppliers"`
	New        int             `json:"new"`
	Products   int             `json:"products"`
	Regions    []RegionCount   `json:"regions"`
	Cities     []CityCount     `json:"cities"`
	Categories []CategoryCount `json:"categories"`
}
