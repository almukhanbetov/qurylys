package auth

import (
	"context"
	"database/sql"
	"errors"
	"net/http"
	"strings"
	"time"

	"github.com/qurylys/qurylys/backend/internal/audit"
	"github.com/qurylys/qurylys/backend/internal/consent"
	"github.com/qurylys/qurylys/backend/internal/database"
	"github.com/qurylys/qurylys/backend/internal/httpx"
	"github.com/qurylys/qurylys/backend/internal/ratelimit"
	"github.com/qurylys/qurylys/backend/internal/validate"
)

// Links sent by email on behalf of the super administrator (migration 00022,
// docs/plans/sa-user-company-management.md). The token is only in the email;
// the database keeps its SHA-256. The link points to /account/activate with
// the token after "#", so it never reaches a server or its logs: the page
// sends it in the body of POST /auth/links/inspect and /auth/links/use.
const (
	LinkActivate      = "activate"
	LinkResetPassword = "reset_password"
	LinkChangeEmail   = "change_email"

	// Decision Q8: activation (and the invitation it carries) 7 days, the others 1 hour.
	ActivateLinkTTL = 7 * 24 * time.Hour
	ShortLinkTTL    = time.Hour

	// LinkPage is the page of the site that opens every link.
	LinkPage = "/account/activate"
)

var (
	errLinkInvalid        = httpx.NewError(http.StatusNotFound, "link_invalid", "The link is wrong, already used or expired")
	errAccountExists      = httpx.NewError(http.StatusConflict, "account_exists", "An account with this email already exists: sign in")
	errCompanyUnavailable = httpx.NewError(http.StatusConflict, "company_unavailable", "The company of the invitation is not available")
	errConsent            = httpx.NewError(http.StatusBadRequest, "consent_required", "Both consents are required")
	// ErrLinksUnavailable: PUBLIC_SITE_URL or the mail is not configured.
	ErrLinksUnavailable = httpx.NewError(http.StatusServiceUnavailable, "links_unavailable", "Links by email are not available: the site address or the mail is not configured")
)

// LinkSpec is a link to issue. Activate: Email and FullName, optionally a
// company with a role. Reset and email change: UserID and Email (the current
// email for a reset, the new one for a change).
type LinkSpec struct {
	Purpose     string
	Email       string
	FullName    string
	UserID      int64
	CompanyID   int64
	CompanyRole string
	CreatedBy   int64
}

func linkTTL(purpose string) time.Duration {
	if purpose == LinkActivate {
		return ActivateLinkTTL
	}
	return ShortLinkTTL
}

// IssueLink stores a new link in the transaction and returns its id and
// token. Open links for the same email and purpose, and for the same account
// and purpose, stop working: only the newest link is valid.
func IssueLink(ctx context.Context, tx *sql.Tx, s LinkSpec) (id int64, token string, err error) {
	if _, err := tx.ExecContext(ctx, `
		UPDATE auth_links SET cancelled_at = now()
		WHERE consumed_at IS NULL AND cancelled_at IS NULL AND purpose = $1
			AND (email = $2 OR ($3::bigint <> 0 AND user_id = $3))`, s.Purpose, s.Email, s.UserID); err != nil {
		return 0, "", err
	}
	token = newToken()
	err = tx.QueryRowContext(ctx, `
		INSERT INTO auth_links (purpose, token_hash, email, user_id, full_name, company_id, company_role, created_by, expires_at)
		VALUES ($1, $2, $3, NULLIF($4::bigint, 0), NULLIF($5, ''), NULLIF($6::bigint, 0), NULLIF($7, ''), NULLIF($8::bigint, 0),
			now() + make_interval(secs => $9))
		RETURNING id`,
		s.Purpose, hashToken(token), s.Email, s.UserID, s.FullName, s.CompanyID, s.CompanyRole, s.CreatedBy,
		linkTTL(s.Purpose).Seconds()).Scan(&id)
	return id, token, err
}

// MarkLinkSent records that the sender accepted the message of a link.
func MarkLinkSent(ctx context.Context, q database.Querier, id int64) error {
	_, err := q.ExecContext(ctx, `UPDATE auth_links SET sent_at = now(), send_count = send_count + 1 WHERE id = $1`, id)
	return err
}

// LinkURL is the address in the email: the site, the link page and the token
// after "#" (a fragment is not sent to the server).
func LinkURL(site, token string) string { return site + LinkPage + "#" + token }

// EmailTaken reports whether an account (in any status, deleted included:
// decision Q6) has this email.
func EmailTaken(ctx context.Context, q database.Querier, email string) (id int64, taken bool, err error) {
	err = q.QueryRowContext(ctx, `SELECT id FROM users WHERE email = $1`, email).Scan(&id)
	if errors.Is(err, sql.ErrNoRows) {
		return 0, false, nil
	}
	return id, err == nil, err
}

// OpenActivation reports an activation link for the email that still works.
func OpenActivation(ctx context.Context, q database.Querier, email string) (bool, error) {
	var ok bool
	err := q.QueryRowContext(ctx, `
		SELECT EXISTS (SELECT 1 FROM auth_links WHERE email = $1 AND purpose = 'activate'
			AND consumed_at IS NULL AND cancelled_at IS NULL AND expires_at > now())`, email).Scan(&ok)
	return ok, err
}

// LinkInfo is what the link page shows before it is used. The email is
// masked; nothing else of the account is shown.
type LinkInfo struct {
	Purpose     string    `json:"purpose"`
	FullName    string    `json:"full_name,omitempty"`
	Email       string    `json:"email"`
	CompanyName *string   `json:"company_name"`
	CompanyRole *string   `json:"company_role"`
	ExpiresAt   time.Time `json:"expires_at"`
}

type link struct {
	ID          int64
	Purpose     string
	Email       string
	UserID      sql.NullInt64
	FullName    sql.NullString
	CompanyID   sql.NullInt64
	CompanyRole sql.NullString
	CreatedBy   sql.NullInt64
}

// maskEmail keeps the first character of the name and the domain: a***@mail.kz.
func maskEmail(email string) string {
	at := strings.LastIndex(email, "@")
	if at < 1 {
		return "***"
	}
	return email[:1] + "***" + email[at:]
}

const openLinkSQL = `
	SELECT id, purpose, email, user_id, full_name, company_id, company_role, created_by FROM auth_links
	WHERE token_hash = $1 AND consumed_at IS NULL AND cancelled_at IS NULL AND expires_at > now()`

func scanLink(row *sql.Row) (link, error) {
	var l link
	err := row.Scan(&l.ID, &l.Purpose, &l.Email, &l.UserID, &l.FullName, &l.CompanyID, &l.CompanyRole, &l.CreatedBy)
	if errors.Is(err, sql.ErrNoRows) {
		return l, errLinkInvalid
	}
	return l, err
}

func (s *Service) limitLink(ctx context.Context, ip string) error {
	return s.limit.Hit(ctx, ratelimit.Rule{Key: "link:ip:" + ip, Max: 30, Window: 15 * time.Minute})
}

// tokenOK rejects what is not a token of newToken before any query.
func tokenOK(token string) bool {
	if len(token) != 43 {
		return false
	}
	for _, r := range token {
		if !(r >= 'a' && r <= 'z' || r >= 'A' && r <= 'Z' || r >= '0' && r <= '9' || r == '-' || r == '_') {
			return false
		}
	}
	return true
}

// InspectLink answers the same way for a wrong, used and expired token.
func (s *Service) InspectLink(ctx context.Context, token, ip string) (LinkInfo, error) {
	if err := s.limitLink(ctx, ip); err != nil {
		return LinkInfo{}, err
	}
	if !tokenOK(token) {
		return LinkInfo{}, errLinkInvalid
	}
	var info LinkInfo
	var fullName sql.NullString
	err := s.repo.db.QueryRowContext(ctx, `
		SELECT l.purpose, l.full_name, l.email, c.name, l.company_role, l.expires_at
		FROM auth_links l LEFT JOIN companies c ON c.id = l.company_id
		WHERE l.token_hash = $1 AND l.consumed_at IS NULL AND l.cancelled_at IS NULL AND l.expires_at > now()`,
		hashToken(token)).Scan(&info.Purpose, &fullName, &info.Email, &info.CompanyName, &info.CompanyRole, &info.ExpiresAt)
	if errors.Is(err, sql.ErrNoRows) {
		return info, errLinkInvalid
	}
	info.FullName, info.Email = fullName.String, maskEmail(info.Email)
	return info, err
}

// UseLinkResult: a session token after an activation (the person is signed
// in), empty otherwise.
type UseLinkResult struct{ Session string }

// UseLink does what the link is for. password: activation and reset;
// consents: activation (decision Q9, both required).
func (s *Service) UseLink(ctx context.Context, token, password string, consents Consents, ip, ua string) (UseLinkResult, error) {
	if err := s.limitLink(ctx, ip); err != nil {
		return UseLinkResult{}, err
	}
	if !tokenOK(token) {
		return UseLinkResult{}, errLinkInvalid
	}
	l, err := scanLink(s.repo.db.QueryRowContext(ctx, openLinkSQL, hashToken(token)))
	if err != nil {
		return UseLinkResult{}, err
	}
	switch l.Purpose {
	case LinkActivate:
		if !consents.PersonalData || !consents.Terms {
			return UseLinkResult{}, errConsent
		}
		if err := CheckPassword(password, l.Email); err != nil {
			return UseLinkResult{}, err
		}
		session := newToken()
		if err := s.repo.activate(ctx, hashToken(token), HashPassword(password), hashToken(session), clipAgent(ua)); err != nil {
			return UseLinkResult{}, err
		}
		return UseLinkResult{Session: session}, nil
	case LinkResetPassword:
		if err := CheckPassword(password, l.Email); err != nil {
			return UseLinkResult{}, err
		}
		if err := s.repo.resetByLink(ctx, hashToken(token), HashPassword(password)); err != nil {
			return UseLinkResult{}, err
		}
		return UseLinkResult{}, s.limit.Reset(ctx, "login:contact:"+l.Email, "login:pair:"+ip+":"+l.Email)
	case LinkChangeEmail:
		return UseLinkResult{}, s.repo.changeEmailByLink(ctx, hashToken(token))
	}
	return UseLinkResult{}, errLinkInvalid
}

// Consents of the person activating an account.
type Consents struct {
	PersonalData bool `json:"personal_data"`
	Terms        bool `json:"terms"`
}

// lockLink locks an open link of the purpose; errLinkInvalid otherwise.
func lockLink(ctx context.Context, tx *sql.Tx, tokenHash []byte, purpose string) (link, error) {
	l, err := scanLink(tx.QueryRowContext(ctx, openLinkSQL+` AND purpose = $2 FOR UPDATE`, tokenHash, purpose))
	return l, err
}

func consumeLink(ctx context.Context, tx *sql.Tx, id int64) error {
	_, err := tx.ExecContext(ctx, `UPDATE auth_links SET consumed_at = now() WHERE id = $1`, id)
	return err
}

// activate creates the account of an activation link: the email is confirmed
// by the opening, the password and both consents are the person's own, the
// membership has the role the SA chose, and the session starts. If an account
// with the email appeared meanwhile (the person registered alone), no second
// account is made: the link is spent, the company membership becomes an
// invitation the account accepts itself (decision Q2), and the answer says to
// sign in.
func (r *Repository) activate(ctx context.Context, tokenHash []byte, hash string, sessionHash []byte, ua string) error {
	exists := false
	err := database.WithTx(ctx, r.db, func(tx *sql.Tx) error {
		l, err := lockLink(ctx, tx, tokenHash, LinkActivate)
		if err != nil {
			return err
		}
		var companyID int64
		if l.CompanyID.Valid {
			var status string
			if err := tx.QueryRowContext(ctx, `SELECT status FROM companies WHERE id = $1 FOR SHARE`, l.CompanyID.Int64).Scan(&status); err != nil {
				return err
			}
			if status == "deleted" {
				return errCompanyUnavailable
			}
			companyID = l.CompanyID.Int64
		}
		if err := consumeLink(ctx, tx, l.ID); err != nil {
			return err
		}
		existing, taken, err := EmailTaken(ctx, tx, l.Email)
		if err != nil {
			return err
		}
		if taken {
			exists = true
			if companyID != 0 {
				if err := InviteToCompany(ctx, tx, companyID, l.Email, l.CompanyRole.String, l.CreatedBy.Int64); err != nil {
					return err
				}
			}
			return audit.Write(ctx, tx, audit.Event{TargetUserID: existing, CompanyID: companyID, Action: "user.activation_account_exists"})
		}
		id, err := insertUser(ctx, tx, l.FullName.String, validate.Email, l.Email, hash)
		if err != nil {
			return err
		}
		if companyID != 0 {
			if _, err := tx.ExecContext(ctx, `INSERT INTO company_members (company_id, user_id, role) VALUES ($1, $2, $3)`,
				companyID, id, l.CompanyRole.String); err != nil {
				return err
			}
		}
		if _, err := tx.ExecContext(ctx, `
			INSERT INTO user_consents (user_id, company_id, kind, version)
			VALUES ($1, NULLIF($2::bigint, 0), 'personal_data', $3), ($1, NULLIF($2::bigint, 0), 'terms', $4)`,
			id, companyID, consent.PersonalDataVersion, consent.TermsVersion); err != nil {
			return err
		}
		details := map[string]any{"source": "sa_invite"}
		if companyID != 0 {
			details["role"] = l.CompanyRole.String
		}
		if err := audit.Write(ctx, tx, audit.Event{ActorID: id, TargetUserID: id, CompanyID: companyID, Action: "user.activated", Details: details}); err != nil {
			return err
		}
		return insertSession(ctx, tx, id, companyID, sessionHash, ua, false)
	})
	if err == nil && exists {
		return errAccountExists
	}
	return err
}

// InviteToCompany invites an existing account (by its email) into a company
// with a role, on behalf of the SA: the account accepts it in its cabinet
// (decision Q2). An invitation already pending for the email is replaced, so
// the newest role counts. Nothing happens if the account is already a member.
func InviteToCompany(ctx context.Context, tx *sql.Tx, companyID int64, email, role string, by int64) error {
	var member bool
	if err := tx.QueryRowContext(ctx, `
		SELECT EXISTS (SELECT 1 FROM company_members m JOIN users u ON u.id = m.user_id
			WHERE m.company_id = $1 AND u.email = $2)`, companyID, email).Scan(&member); err != nil {
		return err
	}
	if member {
		return nil
	}
	if _, err := tx.ExecContext(ctx, `
		UPDATE company_invitations SET status = 'cancelled' WHERE company_id = $1 AND contact = $2 AND status = 'pending'`,
		companyID, email); err != nil {
		return err
	}
	if _, err := tx.ExecContext(ctx, `
		INSERT INTO company_invitations (company_id, contact_type, contact, invited_by, expires_at, role, invited_by_sa)
		VALUES ($1, 'email', $2, NULLIF($3::bigint, 0), now() + make_interval(secs => $4), $5, TRUE)`,
		companyID, email, by, ActivateLinkTTL.Seconds(), role); err != nil {
		return err
	}
	return audit.Write(ctx, tx, audit.Event{ActorID: by, CompanyID: companyID, Action: "company.member_invited",
		Details: map[string]any{"role": role, "source": "sa"}})
}

// resetByLink sets the new password of an active account whose email is still
// the one the link was sent to; all sessions end and open codes stop working,
// as with the reset by code.
func (r *Repository) resetByLink(ctx context.Context, tokenHash []byte, hash string) error {
	return database.WithTx(ctx, r.db, func(tx *sql.Tx) error {
		l, err := lockLink(ctx, tx, tokenHash, LinkResetPassword)
		if err != nil {
			return err
		}
		res, err := tx.ExecContext(ctx, `UPDATE users SET password_hash = $2 WHERE id = $1 AND status = 'active' AND email = $3`,
			l.UserID.Int64, hash, l.Email)
		if err != nil {
			return err
		}
		if n, _ := res.RowsAffected(); n != 1 {
			return errLinkInvalid
		}
		if err := consumeLink(ctx, tx, l.ID); err != nil {
			return err
		}
		if _, err := tx.ExecContext(ctx, `UPDATE auth_challenges SET consumed_at = now() WHERE user_id = $1 AND consumed_at IS NULL`, l.UserID.Int64); err != nil {
			return err
		}
		if _, err := tx.ExecContext(ctx, `DELETE FROM sessions WHERE user_id = $1`, l.UserID.Int64); err != nil {
			return err
		}
		return audit.Write(ctx, tx, audit.Event{ActorID: l.UserID.Int64, TargetUserID: l.UserID.Int64, Action: "user.password_reset",
			Details: map[string]any{"source": "link"}})
	})
}

// changeEmailByLink replaces the email of the account by the confirmed new
// one. Open password-reset links went to the old address and stop working.
func (r *Repository) changeEmailByLink(ctx context.Context, tokenHash []byte) error {
	return database.WithTx(ctx, r.db, func(tx *sql.Tx) error {
		l, err := lockLink(ctx, tx, tokenHash, LinkChangeEmail)
		if err != nil {
			return err
		}
		res, err := tx.ExecContext(ctx, `UPDATE users SET email = $2, email_verified_at = now() WHERE id = $1 AND status <> 'deleted'`,
			l.UserID.Int64, l.Email)
		if database.UniqueViolation(err) != "" {
			return errContactTaken
		}
		if err != nil {
			return err
		}
		if n, _ := res.RowsAffected(); n != 1 {
			return errLinkInvalid
		}
		if err := consumeLink(ctx, tx, l.ID); err != nil {
			return err
		}
		if _, err := tx.ExecContext(ctx, `
			UPDATE auth_links SET cancelled_at = now()
			WHERE user_id = $1 AND purpose = 'reset_password' AND consumed_at IS NULL AND cancelled_at IS NULL`, l.UserID.Int64); err != nil {
			return err
		}
		return audit.Write(ctx, tx, audit.Event{ActorID: l.UserID.Int64, TargetUserID: l.UserID.Int64, Action: "user.email_changed",
			Details: map[string]any{"source": "link"}})
	})
}

// cancelUserLinks stops the open links of an account (blocking, deletion).
func cancelUserLinks(ctx context.Context, tx *sql.Tx, userID int64) error {
	_, err := tx.ExecContext(ctx, `
		UPDATE auth_links SET cancelled_at = now() WHERE user_id = $1 AND consumed_at IS NULL AND cancelled_at IS NULL`, userID)
	return err
}
