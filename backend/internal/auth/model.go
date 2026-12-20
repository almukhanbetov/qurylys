package auth

import (
	"net/http"
	"slices"
	"time"

	"github.com/qurylys/qurylys/backend/internal/httpx"
)

const (
	RoleMRX = "mrx"
	// RoleSA is the super administrator (TZ code SA). It acts only in a session
	// opened with the SA code and a second factor (sessions.mfa_at).
	RoleSA = "sa"

	// Permissions are not roles: no role implies them. The super administrator grants
	// and revokes them (GrantablePermissions); keep in sync with platform_permissions_valid.
	PermCatalogModerate   = "catalog.moderate"   // requests, shared cards, GTIN, blocking
	PermCatalogCategories = "catalog.categories" // category tree
	PermCatalogBrands     = "catalog.brands"     // brand directory

	purposeRegister   = "register"
	purposeReset      = "reset_password"
	purposeAddContact = "add_contact"
	purposeLoginMFA   = "login_mfa"

	sessionLifetime = 30 * 24 * time.Hour
	sessionIdle     = 7 * 24 * time.Hour
	challengeTTL    = 15 * time.Minute
	maxCodeAttempts = 5
)

// GrantablePermissions are what an administrator may grant; roles are not among them.
var GrantablePermissions = []string{PermCatalogModerate, PermCatalogCategories, PermCatalogBrands}

var (
	errUnauthorized  = httpx.NewError(http.StatusUnauthorized, "unauthorized", "Sign in to continue")
	errForbidden     = httpx.NewError(http.StatusForbidden, "forbidden", "Not allowed")
	errCredentials   = httpx.NewError(http.StatusUnauthorized, "invalid_credentials", "Wrong contact or password")
	errBadCode       = httpx.NewError(http.StatusBadRequest, "invalid_code", "The code is wrong or has expired")
	errContactTaken  = httpx.NewError(http.StatusConflict, "contact_taken", "This contact is already in use")
	errNoDelivery    = httpx.NewError(http.StatusServiceUnavailable, "delivery_unavailable", "Contact confirmation is not available")
	errChannel       = httpx.NewError(http.StatusBadRequest, "channel_unavailable", "This type of contact cannot be confirmed")
	errNotFound      = httpx.NewError(http.StatusNotFound, "not_found", "Not found")
	errWrongPassword = httpx.NewError(http.StatusBadRequest, "wrong_password", "The current password is wrong")
	errRoleCode      = httpx.NewError(http.StatusBadRequest, "invalid_role_code", "Unknown role code")
	errRoleMissing   = httpx.NewError(http.StatusForbidden, "role_not_assigned", "This role is not assigned to the account")
	errLastSA        = httpx.NewError(http.StatusConflict, "last_super_admin", "The last active super administrator cannot lose the role or be blocked")
	errSelf          = httpx.NewError(http.StatusConflict, "self_action", "You cannot do this to your own account")
	errBlocked       = httpx.NewError(http.StatusConflict, "user_blocked", "The account is blocked")
	errDeleted       = httpx.NewError(http.StatusConflict, "user_deleted", "The account is deleted; restore it first")
	errLastOwner     = httpx.NewError(http.StatusConflict, "last_owner", "The account is the only owner of a company: transfer the ownership or delete the company first")
)

// Role codes accepted at sign-in (docs/migration/didar-login.md). A code is
// public: it only says which assigned role the session starts with and never
// grants anything. Codes are system_roles.code; the other TZ codes exist but
// cannot be assigned yet, so they always fail with role_not_assigned.
const (
	RoleCodeBuyer  = "MP"  // member of an active buyer company
	RoleCodeSeller = "SL"  // member of an active supplier company
	RoleCodeMRX    = "MRX" // platform role mrx
	RoleCodeSA     = "SA"  // platform role sa; needs a second factor
)

// roleCodesHeld are the codes an account can hold now, in display order.
var roleCodesHeld = []string{RoleCodeBuyer, RoleCodeSeller, RoleCodeMRX, RoleCodeSA}

// Principal is the authenticated user of a request.
// EmailDailyKey is the rate-limit key of the daily cap on emails sent with
// codes (EMAIL_DAILY_LIMIT); the SA settings page reads how much is used.
const EmailDailyKey = "send:email:all"

type Principal struct {
	UserID          int64
	SessionID       int64
	ActiveCompanyID int64 // 0 = none; always a company the user belongs to
	Roles           []string
	Permissions     []string
}

// Can reports a separately granted permission.
func (p Principal) Can(permission string) bool { return slices.Contains(p.Permissions, permission) }

func (p Principal) Has(role string) bool { return slices.Contains(p.Roles, role) }

type user struct {
	ID           int64
	PasswordHash string
	Status       string
}

type Membership struct {
	ID         int64  `json:"id"`
	Name       string `json:"name"`
	Role       string `json:"role"`
	IsBuyer    bool   `json:"is_buyer"`
	IsSupplier bool   `json:"is_supplier"`
	Status     string `json:"status"`
	// Verification: see the company_verification view.
	Verification string `json:"verification"`
}

type Me struct {
	ID                 int64        `json:"id"`
	FullName           string       `json:"full_name"`
	Email              *string      `json:"email"`
	Phone              *string      `json:"phone"`
	PlatformRoles      []string     `json:"platform_roles"`
	Permissions        []string     `json:"platform_permissions"`
	Companies          []Membership `json:"companies"`
	ActiveCompanyID    *int64       `json:"active_company_id"`
	PendingInvitations int          `json:"pending_invitations"`
	RoleCodes          []string     `json:"role_codes"`
}

type Session struct {
	ID         int64     `json:"id"`
	UserAgent  string    `json:"user_agent"`
	CreatedAt  time.Time `json:"created_at"`
	LastSeenAt time.Time `json:"last_seen_at"`
	Current    bool      `json:"current"`
}

type challenge struct {
	ID           int64
	Purpose      string
	ContactType  string
	Contact      string
	UserID       *int64
	FullName     *string
	PasswordHash *string
	CodeHash     []byte
}
