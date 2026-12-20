// Package admin is the administrator's read-only view of users, platform staff
// and company membership. Grants are changed in package auth; companies manage
// their own members (package companies). No passwords, hashes, tokens or codes
// are ever selected here.
package admin

import (
	"net/http"
	"time"

	"github.com/qurylys/qurylys/backend/internal/auth"
	"github.com/qurylys/qurylys/backend/internal/httpx"
)

const pageSize = 20

var (
	errNotFound  = httpx.NewError(http.StatusNotFound, "not_found", "Not found")
	errForbidden = httpx.NewError(http.StatusForbidden, "forbidden", "Not allowed")
	errDemo      = httpx.NewError(http.StatusConflict, "demo_company", "Demo companies are changed only by the seed")
	errInReview  = httpx.NewError(http.StatusConflict, "company_in_review", "The company is under review: wait for the MRX decision")
	errDeleted   = httpx.NewError(http.StatusConflict, "company_deleted", "The company is deleted; restore it first")
)

// Deletion is the logical deletion of a user or company (migration 00021):
// when, by whom, why and the status a restore returns to.
type Deletion struct {
	DeletedAt      time.Time `json:"deleted_at"`
	DeletedBy      *Ref      `json:"deleted_by"`
	Reason         string    `json:"reason"`
	PreviousStatus string    `json:"previous_status"`
}

// UserFilter values come from fixed sets (see the handler); q is a parameter.
type UserFilter struct {
	Q          string
	Access     string // "", staff, none, admin, mrx or a grantable permission
	Membership string // "", with, without
	Status     string // "": all but deleted; active, blocked, deleted
	Page       int
}

type UserItem struct {
	ID            int64     `json:"id"`
	FullName      string    `json:"full_name"`
	Email         *string   `json:"email"`
	Phone         *string   `json:"phone"`
	Status        string    `json:"status"`
	CreatedAt     time.Time `json:"created_at"`
	PlatformRoles []string  `json:"platform_roles"`
	Permissions   []string  `json:"platform_permissions"`
	CompanyCount  int       `json:"company_count"`
}

type Page[T any] struct {
	Items      []T `json:"items"`
	Page       int `json:"page"`
	Total      int `json:"total"`
	TotalPages int `json:"total_pages"`
}

// Grant is a role or permission held now.
type Grant struct {
	Kind      string    `json:"kind"` // role | permission
	Value     string    `json:"value"`
	GrantedAt time.Time `json:"granted_at"`
}

type GrantEvent struct {
	Action    string    `json:"action"` // platform_role.granted, platform_permission.revoked, ...
	Value     string    `json:"value"`
	Actor     string    `json:"actor"` // empty: operator command
	CreatedAt time.Time `json:"created_at"`
}

type Membership struct {
	CompanyID    int64     `json:"company_id"`
	Name         string    `json:"name"`
	Role         string    `json:"role"`
	Status       string    `json:"status"`
	IsDemo       bool      `json:"is_demo"`
	Verification string    `json:"verification"`
	JoinedAt     time.Time `json:"joined_at"`
}

// User is the profile an administrator sees. Contacts are always confirmed:
// an unconfirmed contact is never stored on the user.
type User struct {
	ID              int64      `json:"id"`
	FullName        string     `json:"full_name"`
	Email           *string    `json:"email"`
	EmailVerifiedAt *time.Time `json:"email_verified_at"`
	Phone           *string    `json:"phone"`
	PhoneVerifiedAt *time.Time `json:"phone_verified_at"`
	Status          string     `json:"status"`
	Deletion        *Deletion  `json:"deletion"`
	CreatedAt       time.Time  `json:"created_at"`
	LastSeenAt      *time.Time `json:"last_seen_at"`
	// Live sessions (not expired, not idle too long); no tokens or addresses.
	Sessions    int          `json:"sessions"`
	Grants      []Grant      `json:"grants"`
	History     []GrantEvent `json:"history"`
	Memberships []Membership `json:"memberships"`
	// PendingLinks: open password reset and email change links (00022).
	PendingLinks []auth.PendingLink `json:"pending_links"`
}

type CompanyItem struct {
	ID           int64   `json:"id"`
	Name         string  `json:"name"`
	BIN          *string `json:"bin"`
	City         *string `json:"city"`
	IsBuyer      bool    `json:"is_buyer"`
	IsSupplier   bool    `json:"is_supplier"`
	Status       string  `json:"status"`
	IsDemo       bool    `json:"is_demo"`
	Verification string  `json:"verification"`
	MemberCount  int     `json:"member_count"`
}

// Member is what an administrator may see of a company's staff: no contacts,
// invitations or company documents.
type Member struct {
	UserID   int64     `json:"user_id"`
	FullName string    `json:"full_name"`
	Role     string    `json:"role"`
	JoinedAt time.Time `json:"joined_at"`
}

type CompanyMembers struct {
	Company CompanyItem `json:"company"`
	Members []Member    `json:"members"`
}

// Dashboard holds the counts on the SA home page. Demo companies, cards and
// offers are counted apart, so that real figures are never mixed with them.
type Dashboard struct {
	Users struct {
		Total          int `json:"total"`
		Active         int `json:"active"`
		Blocked        int `json:"blocked"`
		Deleted        int `json:"deleted"`
		New7d          int `json:"new_7d"`
		WithoutCompany int `json:"without_company"`
	} `json:"users"`
	Access struct {
		SA         int            `json:"sa"`
		MRX        int            `json:"mrx"`
		Permission map[string]int `json:"permissions"`
	} `json:"access"`
	Companies struct {
		Total     int `json:"total"`
		Buyers    int `json:"buyers"`
		Suppliers int `json:"suppliers"`
		Verified  int `json:"verified"`
		Suspended int `json:"suspended"`
		Deleted   int `json:"deleted"`
		Demo      int `json:"demo"`
	} `json:"companies"`
	Verification struct {
		InReview     int `json:"in_review"`
		NeedsChanges int `json:"needs_changes"`
	} `json:"verification"`
	Catalog struct {
		Requests     int `json:"requests_in_review"`
		Cards        int `json:"cards"`
		NeedsReview  int `json:"cards_needs_review"`
		Blocked      int `json:"cards_blocked"`
		PublicOffers int `json:"public_offers"`
		DemoCards    int `json:"demo_cards"`
	} `json:"catalog"`
}

// CompanyFilter values come from fixed sets (see the handler); q is a parameter.
type CompanyFilter struct {
	Q            string
	Type         string // "", buyer, supplier
	Status       string // "": all but deleted; active, suspended, deleted
	Verification string // "", none, draft, in_review, needs_changes, rejected, approved, reverification
	Demo         string // "", real, demo
	Page         int
}

// Named is a reference value with its names; nil when the code is empty.
type Named struct {
	Code   string `json:"code"`
	NameKK string `json:"name_kk"`
	NameRU string `json:"name_ru"`
}

// CardMember is a company member as the SA sees it (decision SA14): confirmed
// contacts are those of the user's own account.
type CardMember struct {
	UserID     int64     `json:"user_id"`
	FullName   string    `json:"full_name"`
	Email      *string   `json:"email"`
	Phone      *string   `json:"phone"`
	UserStatus string    `json:"user_status"`
	Role       string    `json:"role"`
	JoinedAt   time.Time `json:"joined_at"`
}

// CardInvitation is a pending invitation to the company (stage 2).
type CardInvitation struct {
	ID          int64     `json:"id"`
	Contact     string    `json:"contact"`
	Role        string    `json:"role"`
	InvitedBy   *string   `json:"invited_by"`
	InvitedBySA bool      `json:"invited_by_sa"`
	CreatedAt   time.Time `json:"created_at"`
	ExpiresAt   time.Time `json:"expires_at"`
}

// CompanyCard: requisites, people, verification and catalogue figures of one
// company for the SA (decision SA14). No documents here: they are opened in
// the verification section, and each opening is audited.
type CompanyCard struct {
	CompanyItem
	Slug                  string       `json:"slug"`
	Deletion              *Deletion    `json:"deletion"`
	LegalForm             *string      `json:"legal_form"`
	CommercialName        *string      `json:"commercial_name"`
	OKED                  *Named       `json:"oked"`
	VATPayer              *bool        `json:"vat_payer"`
	TaxRegime             *Named       `json:"tax_regime"`
	KATO                  *Named       `json:"kato"`
	LegalAddress          *string      `json:"legal_address"`
	ActualAddress         *string      `json:"actual_address"`
	WorkPhone             *string      `json:"work_phone"`
	ContactEmail          *string      `json:"contact_email"`
	Representative        *string      `json:"representative_name"`
	ContactPosition       *string      `json:"contact_position"`
	CreatedAt             time.Time    `json:"created_at"`
	UpdatedAt             time.Time    `json:"updated_at"`
	VerificationRequestID *int64       `json:"verification_request_id"`
	SubmittedRequestID    *int64       `json:"submitted_request_id"`
	Members               []CardMember `json:"members"`
	// Invitations: pending invitations of existing accounts. Activation links
	// of new people are listed by GET /admin/invites?company=.
	Invitations []CardInvitation `json:"invitations"`
	Offers      struct {
		Total     int `json:"total"`
		Published int `json:"published"`
		Public    int `json:"public"`
	} `json:"offers"`
	CatalogRequests struct {
		Total    int `json:"total"`
		InReview int `json:"in_review"`
	} `json:"catalog_requests"`
}

// Journal sources. "offers" is shown only when asked for (decision SA15).
const (
	SourceSecurity     = "security"
	SourceVerification = "verification"
	SourceCatalog      = "catalog"
	SourceOffers       = "offers"
)

// AuditFilter: ids and dates are parsed by the handler; action is a parameter.
type AuditFilter struct {
	Source  string // "" = security, verification and catalog
	Action  string
	UserID  int64 // as actor, or as target where the event has one
	Company int64
	From    *time.Time // inclusive
	To      *time.Time // exclusive
	Page    int
}

type Ref struct {
	ID   int64  `json:"id"`
	Name string `json:"name"`
}

// AuditEntry is one journal row. Details keep only whitelisted keys
// (auditDetailKeys): no secrets, requisites or offer prices.
type AuditEntry struct {
	Source    string         `json:"source"`
	ID        int64          `json:"id"`
	CreatedAt time.Time      `json:"created_at"`
	Action    string         `json:"action"`
	Actor     *Ref           `json:"actor"` // nil: server command
	Company   *Ref           `json:"company"`
	Target    *Ref           `json:"target"`
	Comment   string         `json:"comment"`
	Details   map[string]any `json:"details"`
}

type AuditAction struct {
	Source string `json:"source"`
	Action string `json:"action"`
}

// Settings is the read-only platform state for the SA. It never carries
// passwords, tokens, keys, user names of mail accounts or the environment.
type Settings struct {
	BackendVersion string `json:"backend_version"`
	Environment    string `json:"environment"`
	Migrations     struct {
		Applied  int64 `json:"applied"`
		Expected int64 `json:"expected"`
	} `json:"migrations"`
	Mail struct {
		Mode       string `json:"mode"` // disabled, smtp, local
		Host       string `json:"host"`
		Port       string `json:"port"`
		TLS        string `json:"tls"`
		DailyLimit int    `json:"daily_limit"`
		SentToday  int    `json:"sent_today"`
	} `json:"mail"`
	SMS struct {
		Mode string `json:"mode"` // none, local
	} `json:"sms"`
	SASessions []SASession `json:"sa_sessions"`
}

type SASession struct {
	UserID     int64     `json:"user_id"`
	FullName   string    `json:"full_name"`
	Device     string    `json:"device"`
	SignedInAt time.Time `json:"signed_in_at"`
	LastSeenAt time.Time `json:"last_seen_at"`
	Current    bool      `json:"current"`
}
