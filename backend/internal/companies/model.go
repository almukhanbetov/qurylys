package companies

import (
	"net/http"
	"time"

	"github.com/qurylys/qurylys/backend/internal/consent"
	"github.com/qurylys/qurylys/backend/internal/httpx"
	"github.com/qurylys/qurylys/backend/internal/locations"
)

const (
	RoleOwner    = "owner"
	RoleEmployee = "employee"

	statusActive       = "active"
	invitationLifetime = 14 * 24 * time.Hour
	maxPendingInvites  = 50
)

var (
	errNotFound        = httpx.NewError(http.StatusNotFound, "company_not_found", "Company not found")
	errMemberNotFound  = httpx.NewError(http.StatusNotFound, "not_found", "Not found")
	errForbidden       = httpx.NewError(http.StatusForbidden, "forbidden", "Not allowed")
	errContext         = httpx.NewError(http.StatusConflict, "company_context_mismatch", "Another company is selected")
	errSuspended       = httpx.NewError(http.StatusForbidden, "company_suspended", "The company is suspended")
	errBINTaken        = httpx.NewError(http.StatusConflict, "bin_taken", "A company with this BIN is already registered")
	errLastOwner       = httpx.NewError(http.StatusConflict, "last_owner", "The company must keep at least one owner")
	errInReview        = httpx.NewError(http.StatusConflict, "company_in_review", "Key details cannot change while the company is being verified")
	errInvited         = httpx.NewError(http.StatusConflict, "already_invited", "This contact is already invited or the limit is reached")
	errAlreadyMember   = httpx.NewError(http.StatusConflict, "already_member", "Already a member")
	errConsentRequired = httpx.NewError(http.StatusBadRequest, "consent_required", "Both consents are required to become the owner")
	errUnknownOKED     = httpx.Invalid("oked", "unknown code")
	errUnknownRegime   = httpx.Invalid("tax_regime", "unknown tax regime")
	errNoLocation      = httpx.Invalid("location_region", "is required")
)

// Details are the fields a company owner fills in.
type Details struct {
	Name           string `json:"name"`
	BIN            string `json:"bin"`
	City           string `json:"city"`
	LegalAddress   string `json:"legal_address"`
	ActualAddress  string `json:"actual_address"`
	WorkPhone      string `json:"work_phone"`
	Representative string `json:"representative_name"`
	IsBuyer        bool   `json:"is_buyer"`
	IsSupplier     bool   `json:"is_supplier"`
	// Location by КАТО (migration 00017). nil means "not sent": a client that
	// predates it sends the city as text, as before. When sent, the server
	// checks the codes and writes the city from the classifier.
	Location *locations.Choice `json:"location"`
	// LocationUnits are the names of the chosen location, top down; empty when
	// the city is free text. Read only: a client that sends back what it read
	// is not refused, the value is ignored.
	LocationUnits []locations.Unit `json:"location_units"`
	Registration
	kato string // the checked code to store; "" keeps or clears it (see update)
}

// Registration are the fields of the business registration (migration 00016).
// nil means "not sent": the stored value stays, so clients that predate these
// fields keep working. Read back, nil means the company never filled it in.
type Registration struct {
	LegalForm       *string `json:"legal_form"`
	OKED            *string `json:"oked"`
	VATPayer        *bool   `json:"vat_payer"`
	TaxRegime       *string `json:"tax_regime"`
	CommercialName  *string `json:"commercial_name"`
	ContactPosition *string `json:"contact_position"`
	ContactEmail    *string `json:"contact_email"`
}

// Consents of the person registering a company. Both are required by the
// business registration form; the versions name the wording that was shown.
type Consents struct {
	PersonalData bool `json:"personal_data"`
	Terms        bool `json:"terms"`
}

// Versions of the consent wording, recorded in user_consents (package consent).
const (
	PersonalDataVersion = consent.PersonalDataVersion
	TermsVersion        = consent.TermsVersion
)

// Legal forms and contact positions; the same lists are CHECKs in migration 00016.
var (
	legalForms = []string{"ip", "too"}
	positions  = []string{"director", "deputy_director", "founder", "chief_accountant", "procurement_manager", "sales_manager", "other"}
)

// Option is an entry of a reference list (ОКЭД, tax regimes).
type Option struct {
	Code   string `json:"code"`
	NameKK string `json:"name_kk"`
	NameRU string `json:"name_ru"`
}

// Options are the lists the registration form chooses from.
type Options struct {
	OKED       []Option `json:"oked"`
	TaxRegimes []Option `json:"tax_regimes"`
	LegalForms []string `json:"legal_forms"`
	Positions  []string `json:"contact_positions"`
}

type Company struct {
	ID int64 `json:"id"`
	Details
	Status string `json:"status"`
	// Verification: see the company_verification view.
	Verification string `json:"verification"`
	// Role of the requesting user.
	Role string `json:"role"`
}

type Member struct {
	UserID   int64  `json:"user_id"`
	FullName string `json:"full_name"`
	Role     string `json:"role"`
	// Contacts are shown to owners only.
	Email *string `json:"email,omitempty"`
	Phone *string `json:"phone,omitempty"`
	IsMe  bool    `json:"is_me"`
}

type Invitation struct {
	ID        int64     `json:"id"`
	Contact   string    `json:"contact"`
	ExpiresAt time.Time `json:"expires_at"`
}

type MyInvitation struct {
	ID          int64     `json:"id"`
	CompanyName string    `json:"company_name"`
	BIN         *string   `json:"bin"`
	InvitedBy   *string   `json:"invited_by"`
	ExpiresAt   time.Time `json:"expires_at"`
	// Role the invitation gives (owner only from the SA).
	Role string `json:"role"`
	// NeedsConsents: accepting needs both consents (owner invited by the SA).
	NeedsConsents bool `json:"needs_consents"`
}
