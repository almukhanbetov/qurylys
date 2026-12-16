// Package brands is the brand / manufacturer directory (field 05 of the product
// form). Holders of catalog.brands maintain it. Old cards keep their brand text
// until someone links that exact text to a brand: similar spellings are never
// merged automatically. Brand details and the logo (decision A9) are for
// administrators; public pages get only the id, the name, the card count and the
// logo of a published brand (A10).
package brands

import (
	"net/http"
	"time"

	"github.com/qurylys/qurylys/backend/internal/httpx"
)

const pageSize = 30

var (
	errNotFound  = httpx.NewError(http.StatusNotFound, "not_found", "Not found")
	errForbidden = httpx.NewError(http.StatusForbidden, "forbidden", "Not allowed")
	errExists    = httpx.NewError(http.StatusConflict, "brand_exists", "A brand with this name already exists")
	errStale     = httpx.NewError(http.StatusConflict, "brand_conflict", "The brand has changed, reload it")
	errInUse     = httpx.NewError(http.StatusConflict, "brand_in_use", "Product cards refer to the brand")
	// A brand without public cards does not exist for public pages.
	errPublicNotFound = httpx.NewError(http.StatusNotFound, "brand_not_found", "Brand not found")
	errNoCards        = httpx.NewError(http.StatusConflict, "brand_text_not_found", "No unlinked cards have this brand text")
	errLogoType       = httpx.NewError(http.StatusUnsupportedMediaType, "logo_type", "The logo must be a JPEG, PNG or WebP image")
	errLogoSize       = httpx.NewError(http.StatusRequestEntityTooLarge, "logo_too_large", "The logo must be at most 3 MB")
	errNoLogo         = httpx.NewError(http.StatusNotFound, "logo_not_found", "The brand has no logo")
)

// MaxLogoSize is the logo limit (3 MB), checked on the server and by a CHECK.
const MaxLogoSize = 3 << 20

// BrandRef is a brand in short form: pickers and hints.
type BrandRef struct {
	ID       int64  `json:"id"`
	Name     string `json:"name"`
	Products int    `json:"product_count"`
	Version  int    `json:"version"`
}

// Brand is a directory entry as administrators see it.
type Brand struct {
	BrandRef
	CategoryID   *int64   `json:"category_id"`
	CategoryKK   string   `json:"category_kk"`
	CategoryRU   string   `json:"category_ru"`
	Country      string   `json:"country"`
	Distributor  string   `json:"official_distributor"`
	Aliases      []string `json:"aliases"`
	Certificates []string `json:"certificates"`
	Published    bool     `json:"is_published"`
	Logo         *Logo    `json:"logo"`
}

// Logo describes the stored logo; the bytes are served by GET /admin/brands/:id/logo.
type Logo struct {
	ContentType string `json:"content_type"`
	Size        int    `json:"size"`
	SHA256      string `json:"sha256"`
}

// Details are the editable fields besides the name.
type Details struct {
	CategoryID   *int64
	Country      string
	Distributor  string
	Aliases      []string
	Certificates []string
	Published    bool
}

type Page struct {
	Items      []Brand `json:"items"`
	Page       int     `json:"page"`
	Total      int     `json:"total"`
	TotalPages int     `json:"total_pages"`
}

// LegacyText is a brand text of real cards that are not linked to a brand yet.
type LegacyText struct {
	Text     string `json:"text"`
	Products int    `json:"product_count"`
	// Match is the brand whose name equals the text ignoring case and spaces.
	// It is only a hint: linking is always an explicit action.
	Match *BrandRef `json:"match"`
}

// PublicBrand is everything public pages get about a brand: no versions,
// unlinked texts or administrative counts.
type PublicBrand struct {
	ID       int64  `json:"id"`
	Name     string `json:"name"`
	Products int    `json:"product_count"`
}

// CatalogBrand is a published brand in the brand block of the catalogue (A10),
// with or without products. Logo is a version key of the logo file served by
// GET /brands/:id/logo, null without a logo.
type CatalogBrand struct {
	PublicBrand
	Logo *string `json:"logo"`
}

type PublicPage struct {
	Items      []PublicBrand `json:"items"`
	Page       int           `json:"page"`
	PageSize   int           `json:"page_size"`
	Total      int           `json:"total"`
	TotalPages int           `json:"total_pages"`
}

// Option is a directory brand offered for a choice: the reviewer's search and
// the brands a supplier may choose. Hidden brands are included: visibility in
// the public catalogue does not depend on permissions.
type Option struct {
	ID        int64  `json:"id"`
	Name      string `json:"name"`
	Published bool   `json:"is_published"`
}

// Allowed is a brand a company may choose (table company_brands).
type Allowed struct {
	Option
	GrantedAt time.Time `json:"granted_at"`
}

var (
	// ErrUnknown: a brand id that is not in the directory.
	ErrUnknown = httpx.Invalid("brand_ids", "unknown brand")
	// ErrNotAllowed: the company has no permission for the brand (or it does not exist).
	ErrNotAllowed = httpx.NewError(http.StatusForbidden, "brand_not_allowed", "The company may not use this brand")
)
