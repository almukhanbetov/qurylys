// Package catalog handles suppliers' requests for new shared product cards and
// their moderation. Offers are not created or published here.
package catalog

import (
	"encoding/json"
	"net/http"
	"time"

	"github.com/qurylys/qurylys/backend/internal/details"
	"github.com/qurylys/qurylys/backend/internal/httpx"
	"github.com/qurylys/qurylys/backend/internal/images"
	"github.com/qurylys/qurylys/backend/internal/templates"
)

const (
	StatusDraft        = "draft"
	StatusInReview     = "in_review"
	StatusNeedsChanges = "needs_changes"
	StatusApproved     = "approved"
	StatusRejected     = "rejected"

	KindNew    = "new"
	KindChange = "change" // a supplier's change of an existing card (K2A.3)

	maxOpen    = 50 // unfinished requests per company
	maxComment = 2000
	pageSize   = 20
)

var (
	errNotFound    = httpx.NewError(http.StatusNotFound, "not_found", "Not found")
	errNotSupplier = httpx.NewError(http.StatusForbidden, "not_supplier", "The company is not a supplier")
	errNotEditable = httpx.NewError(http.StatusConflict, "catalog_request_not_editable", "The request cannot be changed now")
	errTooMany     = httpx.NewError(http.StatusConflict, "too_many_requests_open", "Too many unfinished requests")
	errStale       = httpx.NewError(http.StatusConflict, "catalog_request_conflict", "The request has changed or is already decided")
	errConflict    = httpx.NewError(http.StatusForbidden, "conflict_of_interest", "You are or were a member of this company")
	errGTINExists  = httpx.NewError(http.StatusConflict, "gtin_exists", "A catalogue card with this GTIN already exists")
	errUnconfirmed = httpx.NewError(http.StatusConflict, "gtin_unconfirmed", "Confirm the GTIN first")
	errGTINChoice  = httpx.Invalid("no_gtin_reason", "a product has either a GTIN or a reason why it has none")
	errCategory    = httpx.Invalid("category", "unknown category")
	// errOwnGTIN: another unfinished request of the company has the GTIN (K2A.2).
	errOwnGTIN       = httpx.NewError(http.StatusConflict, "gtin_in_own_request", "Another unfinished request of the company has this GTIN")
	errChangeDenied  = httpx.NewError(http.StatusForbidden, "change_not_allowed", "The company neither offers this card nor may sell its brand")
	errChangeOpen    = httpx.NewError(http.StatusConflict, "change_request_open", "The company already has an unfinished change request of this card")
	errChangeNoOffer = httpx.Invalid("offer", "a change request has no offer")
)

// Fields are filled in by the supplier.
type Fields struct {
	CategoryID *int64 `json:"category_id"`
	NameKK     string `json:"name_kk"`
	NameRU     string `json:"name_ru"`
	Brand      string `json:"brand"`
	// BrandID is a brand the company may choose (company_brands); the server
	// writes Brand from it. nil with a Brand text: older requests and clients
	// that send only the text, see chooseBrand.
	BrandID       *int64  `json:"brand_id"`
	Unit          string  `json:"unit"`
	DescriptionKK string  `json:"description_kk"`
	DescriptionRU string  `json:"description_ru"`
	GTIN          *string `json:"gtin"`
	SourceKind    *string `json:"gtin_source_kind"`
	Source        string  `json:"gtin_source"`
	// NoGTINReason instead of the GTIN, where the category allows it (T1).
	// Absent in an update without a GTIN (older clients): unchanged.
	NoGTINReason *string `json:"no_gtin_reason"`
	// Characteristics by the template of the category; absent in an update: unchanged.
	Characteristics templates.Values `json:"characteristics"`
	// Details and ImageIDs: absent in an update (older clients): unchanged.
	Details  *details.Details `json:"details"`
	ImageIDs images.IDs       `json:"image_ids"`
}

// Input is a request with the offer the supplier drafts together with it.
type Input struct {
	Fields
	// TargetProductID on creation starts a change request of that card: the
	// server fills it in from the card and ignores the other fields.
	TargetProductID *int64 `json:"target_product_id"`
	// Offer: absent — unchanged, null — removed, otherwise the body of
	// POST /companies/:id/offers without product_id.
	Offer json.RawMessage `json:"offer"`
}

type Request struct {
	ID           int64  `json:"id"`
	Status       string `json:"status"`
	SubmissionNo int    `json:"submission_no"`
	// Kind is new or change; TargetProductID is the card a change request changes.
	Kind            string `json:"kind"`
	TargetProductID *int64 `json:"target_product_id"`
	Fields
	CategoryKK    string `json:"category_kk"`
	CategoryRU    string `json:"category_ru"`
	GTINConfirmed bool   `json:"gtin_confirmed"`
	// NoGTINConfirmed: the moderator agreed that the product has no GTIN.
	NoGTINConfirmed bool `json:"no_gtin_confirmed"`
	// Attributes are the characteristics as people read them (single requests only).
	Attributes  []templates.Shown `json:"attributes,omitempty"`
	Comment     string            `json:"comment"`
	ProductID   *int64            `json:"product_id"`
	CatalogNo   *string           `json:"catalog_no"`
	SubmittedAt *time.Time        `json:"submitted_at"`
	DecidedAt   *time.Time        `json:"decided_at"`
	UpdatedAt   time.Time         `json:"updated_at"`

	companyID   int64
	companyName string
	authorID    int64
	version     *int64 // template version since the last submission
	// targetVersion: the version of the card a change request was written against.
	targetVersion *int
}

type Event struct {
	ID           int64     `json:"id"`
	SubmissionNo int       `json:"submission_no"`
	Action       string    `json:"action"`
	Actor        string    `json:"actor"` // empty for moderators in the company's view
	Comment      string    `json:"comment"`
	CreatedAt    time.Time `json:"created_at"`
}

type CompanyRequest struct {
	Request
	// Offer is seen by the company only: moderators must not see prices (S3).
	Offer json.RawMessage `json:"offer"`
	// OfferID: the company's offer of the approved card.
	OfferID *int64  `json:"offer_id"`
	Events  []Event `json:"events"`
	// Target and CardChanged: as in Review, for a change request.
	Target      *Target `json:"target,omitempty"`
	CardChanged bool    `json:"card_changed"`
}

type ListItem struct {
	Request
	CompanyName string `json:"company_name"`
	Conflict    bool   `json:"conflict"`
}

type ListPage struct {
	Items      []ListItem `json:"items"`
	Page       int        `json:"page"`
	Total      int        `json:"total"`
	TotalPages int        `json:"total_pages"`
}

type SimilarProduct struct {
	ID        int64   `json:"id"`
	CatalogNo string  `json:"catalog_no"`
	NameKK    string  `json:"name_kk"`
	NameRU    string  `json:"name_ru"`
	Brand     *string `json:"brand"`
	GTIN      *string `json:"gtin"`
	SameGTIN  bool    `json:"same_gtin"`
	IsDemo    bool    `json:"is_demo"`
}

type Review struct {
	Request
	CompanyName     string           `json:"company_name"`
	ConfirmedKind   *string          `json:"confirmed_source_kind"`
	ConfirmedSource *string          `json:"confirmed_source"`
	Similar         []SimilarProduct `json:"similar"`
	// SameGTINRequests counts other requests under review with the same GTIN.
	SameGTINRequests int     `json:"same_gtin_requests"`
	Events           []Event `json:"events"`
	// Target is the card as it is now, for a change request: the moderator
	// compares it with the proposed fields. CardChanged: it changed after the
	// request was written, so it cannot be applied as it is.
	Target      *Target `json:"target,omitempty"`
	CardChanged bool    `json:"card_changed"`
}

// Target is the current state of the card of a change request.
type Target struct {
	ID              int64             `json:"id"`
	CatalogNo       string            `json:"catalog_no"`
	CategoryID      int64             `json:"category_id"`
	CategoryKK      string            `json:"category_kk"`
	CategoryRU      string            `json:"category_ru"`
	NameKK          string            `json:"name_kk"`
	NameRU          string            `json:"name_ru"`
	Brand           *string           `json:"brand"`
	BrandID         *int64            `json:"brand_id"`
	Unit            string            `json:"unit"`
	DescriptionKK   string            `json:"description_kk"`
	DescriptionRU   string            `json:"description_ru"`
	GTIN            *string           `json:"gtin"`
	Characteristics templates.Values  `json:"characteristics"`
	Attributes      []templates.Shown `json:"attributes"`
	Details         details.Details   `json:"details"`
	ImageIDs        images.IDs        `json:"image_ids"`
	Version         int               `json:"version"`
	Offers          int               `json:"offer_count"`
}

// GTINCheck tells a supplier, before submitting, where a GTIN already is (K2A.2).
type GTINCheck struct {
	GTIN string `json:"gtin"`
	// Card with this GTIN; Usable: it can take an offer now. Other cards are
	// named only by their catalogue number.
	Card *GTINCard `json:"card"`
	// Request: an unfinished request of the company itself.
	Request *GTINRequest `json:"request"`
}

type GTINCard struct {
	ID        int64   `json:"id"`
	CatalogNo string  `json:"catalog_no"`
	NameKK    *string `json:"name_kk"`
	NameRU    *string `json:"name_ru"`
	Usable    bool    `json:"usable"`
	HasOffer  bool    `json:"has_offer"`
}

type GTINRequest struct {
	ID     int64  `json:"id"`
	Status string `json:"status"`
}
