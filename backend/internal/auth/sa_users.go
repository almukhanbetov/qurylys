package auth

import (
	"context"
	"database/sql"
	"errors"
	"fmt"
	"net/http"
	"time"

	"github.com/qurylys/qurylys/backend/internal/audit"
	"github.com/qurylys/qurylys/backend/internal/database"
	"github.com/qurylys/qurylys/backend/internal/delivery"
	"github.com/qurylys/qurylys/backend/internal/httpx"
	"github.com/qurylys/qurylys/backend/internal/ratelimit"
	"github.com/qurylys/qurylys/backend/internal/validate"
)

// What the super administrator changes on an existing account
// (docs/plans/sa-user-company-management.md, 2.4): the name at once; the
// email only through a link to the new address; the phone can only be
// removed; a password only through a link the person opens. Passwords and
// hashes are never shown or set by the SA.

var (
	errNoEmail     = httpx.NewError(http.StatusConflict, "no_email", "The account has no email to send the link to")
	errLastContact = httpx.NewError(http.StatusConflict, "last_contact", "The phone is the only contact of the account")
	errSameEmail   = httpx.NewError(http.StatusConflict, "same_email", "This is already the email of the account")
	errNoChange    = httpx.Invalid("fields", "nothing to change")
)

// WithSite sets PUBLIC_SITE_URL, the address of the links in emails.
func (s *Service) WithSite(site string) *Service {
	s.site = site
	return s
}

// LinksAvailable: the site address is known and email can be sent.
func (s *Service) LinksAvailable() bool { return s.site != "" && s.sender.Available(validate.Email) }

// SendLink sends the message of a link after its transaction committed and
// records it. A failure is not an error of the request: the link exists, the
// SA sees "not sent" and sends it again.
func (s *Service) SendLink(ctx context.Context, id int64, kind, email, token string) bool {
	err := s.limit.Hit(ctx, ratelimit.Rule{Key: EmailDailyKey, Max: s.dailyCap(), Window: 24 * time.Hour})
	if err == nil {
		err = s.sender.Send(ctx, delivery.Message{Channel: validate.Email, To: email, Kind: kind, Link: LinkURL(s.site, token)})
	}
	if err == nil {
		err = MarkLinkSent(ctx, s.repo.db, id)
	}
	if err != nil {
		s.log.ErrorContext(ctx, "link delivery failed", "kind", kind, "link", id, "error", err)
		return false
	}
	return true
}

// SendNotice sends a message with a link to a page of the site (no token),
// such as the invitations of an account.
func (s *Service) SendNotice(ctx context.Context, kind, email, path string) bool {
	err := s.limit.Hit(ctx, ratelimit.Rule{Key: EmailDailyKey, Max: s.dailyCap(), Window: 24 * time.Hour})
	if err == nil {
		err = s.sender.Send(ctx, delivery.Message{Channel: validate.Email, To: email, Kind: kind, Link: s.site + path})
	}
	if err != nil {
		s.log.ErrorContext(ctx, "notice delivery failed", "kind", kind, "error", err)
		return false
	}
	return true
}

// dailyCap: the SA's messages count against the same daily cap as codes;
// without a cap (0) a high bound still stops runaway loops.
func (s *Service) dailyCap() int {
	if s.emailDailyLimit > 0 {
		return s.emailDailyLimit
	}
	return 10000
}

// Profile is the SA's change of an account: nil fields stay.
type Profile struct {
	FullName    *string `json:"full_name"`
	RemovePhone bool    `json:"remove_phone"`
}

// UpdateProfile changes the name and/or removes the phone of an account that
// is not deleted. The journal names the fields, not their values.
func (s *Service) UpdateProfile(ctx context.Context, actorID, userID int64, p Profile) error {
	var name string
	if p.FullName != nil {
		var err error
		if name, err = validate.Text("full_name", *p.FullName, 120); err != nil {
			return err
		}
	}
	if p.FullName == nil && !p.RemovePhone {
		return errNoChange
	}
	return database.WithTx(ctx, s.repo.db, func(tx *sql.Tx) error {
		if err := stillSA(ctx, tx, actorID); err != nil {
			return err
		}
		status, err := lockUser(ctx, tx, userID)
		if err != nil {
			return err
		}
		if status == statusDeleted {
			return errDeleted
		}
		var oldName string
		var email, phone *string
		if err := tx.QueryRowContext(ctx, `SELECT full_name, email, phone FROM users WHERE id = $1`, userID).Scan(&oldName, &email, &phone); err != nil {
			return err
		}
		fields := []string{}
		if p.FullName != nil && name != oldName {
			if _, err := tx.ExecContext(ctx, `UPDATE users SET full_name = $2 WHERE id = $1`, userID, name); err != nil {
				return err
			}
			fields = append(fields, "full_name")
		}
		if p.RemovePhone && phone != nil {
			if email == nil {
				return errLastContact
			}
			if _, err := tx.ExecContext(ctx, `UPDATE users SET phone = NULL, phone_verified_at = NULL WHERE id = $1`, userID); err != nil {
				return err
			}
			fields = append(fields, "phone")
		}
		if len(fields) == 0 {
			return nil
		}
		return audit.Write(ctx, tx, audit.Event{ActorID: actorID, TargetUserID: userID, Action: "user.updated",
			Details: map[string]any{"fields": fields}})
	})
}

// RequestEmailChange sends a link to the new address; the email of the
// account changes only when the link is opened (the old one works until then).
func (s *Service) RequestEmailChange(ctx context.Context, actorID, userID int64, raw string) (sent bool, err error) {
	if !s.LinksAvailable() {
		return false, ErrLinksUnavailable
	}
	kind, email, err := validate.Contact(raw)
	if err != nil || kind != validate.Email {
		return false, httpx.Invalid("email", "must be a valid email")
	}
	var id int64
	var token string
	err = database.WithTx(ctx, s.repo.db, func(tx *sql.Tx) error {
		if err := stillSA(ctx, tx, actorID); err != nil {
			return err
		}
		status, err := lockUser(ctx, tx, userID)
		if err != nil {
			return err
		}
		if status == statusDeleted {
			return errDeleted
		}
		owner, taken, err := EmailTaken(ctx, tx, email)
		switch {
		case err != nil:
			return err
		case taken && owner == userID:
			return errSameEmail
		case taken:
			return errContactTaken
		}
		if open, err := OpenActivation(ctx, tx, email); err != nil || open {
			if err == nil {
				err = errContactTaken
			}
			return err
		}
		if id, token, err = IssueLink(ctx, tx, LinkSpec{Purpose: LinkChangeEmail, Email: email, UserID: userID, CreatedBy: actorID}); err != nil {
			return err
		}
		return audit.Write(ctx, tx, audit.Event{ActorID: actorID, TargetUserID: userID, Action: "user.email_change_requested"})
	})
	if err != nil {
		return false, err
	}
	return s.SendLink(ctx, id, delivery.KindConfirmNewEmail, email, token), nil
}

// RequestPasswordReset sends a link to the email of an active account.
func (s *Service) RequestPasswordReset(ctx context.Context, actorID, userID int64) (sent bool, err error) {
	if !s.LinksAvailable() {
		return false, ErrLinksUnavailable
	}
	var id int64
	var email, token string
	err = database.WithTx(ctx, s.repo.db, func(tx *sql.Tx) error {
		if err := stillSA(ctx, tx, actorID); err != nil {
			return err
		}
		status, err := lockUser(ctx, tx, userID)
		if err != nil {
			return err
		}
		switch status {
		case statusDeleted:
			return errDeleted
		case "blocked":
			return errBlocked
		}
		var e *string
		if err := tx.QueryRowContext(ctx, `SELECT email FROM users WHERE id = $1`, userID).Scan(&e); err != nil {
			return err
		}
		if e == nil {
			return errNoEmail
		}
		email = *e
		if id, token, err = IssueLink(ctx, tx, LinkSpec{Purpose: LinkResetPassword, Email: email, UserID: userID, CreatedBy: actorID}); err != nil {
			return err
		}
		return audit.Write(ctx, tx, audit.Event{ActorID: actorID, TargetUserID: userID, Action: "user.password_reset_requested"})
	})
	if err != nil {
		return false, err
	}
	return s.SendLink(ctx, id, delivery.KindAdminPasswordReset, email, token), nil
}

// Invite is an activation link as the SA sees it: email in full (the SA sees
// contacts, decision SA14), never the token.
type Invite struct {
	ID          int64      `json:"id"`
	Email       string     `json:"email"`
	FullName    string     `json:"full_name"`
	Company     *InviteRef `json:"company"`
	CompanyRole *string    `json:"company_role"`
	CreatedBy   *InviteRef `json:"created_by"`
	CreatedAt   time.Time  `json:"created_at"`
	ExpiresAt   time.Time  `json:"expires_at"`
	SentAt      *time.Time `json:"sent_at"`
	SendCount   int        `json:"send_count"`
	Expired     bool       `json:"expired"`
}

type InviteRef struct {
	ID   int64  `json:"id"`
	Name string `json:"name"`
}

// Invites lists the open activation links (expired ones too, marked), newest first.
func (s *Service) Invites(ctx context.Context, companyID int64) ([]Invite, error) {
	rows, err := s.repo.db.QueryContext(ctx, `
		SELECT l.id, l.email, l.full_name, c.id, c.name, l.company_role, u.id, u.full_name,
			l.created_at, l.expires_at, l.sent_at, l.send_count, l.expires_at <= now()
		FROM auth_links l
		LEFT JOIN companies c ON c.id = l.company_id
		LEFT JOIN users u ON u.id = l.created_by
		WHERE l.purpose = 'activate' AND l.consumed_at IS NULL AND l.cancelled_at IS NULL
			AND ($1::bigint = 0 OR l.company_id = $1)
		ORDER BY l.id DESC LIMIT 200`, companyID)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	out := []Invite{}
	for rows.Next() {
		var i Invite
		var cID, uID sql.NullInt64
		var cName, uName sql.NullString
		if err := rows.Scan(&i.ID, &i.Email, &i.FullName, &cID, &cName, &i.CompanyRole, &uID, &uName,
			&i.CreatedAt, &i.ExpiresAt, &i.SentAt, &i.SendCount, &i.Expired); err != nil {
			return nil, err
		}
		if cID.Valid {
			i.Company = &InviteRef{cID.Int64, cName.String}
		}
		if uID.Valid {
			i.CreatedBy = &InviteRef{uID.Int64, uName.String}
		}
		out = append(out, i)
	}
	return out, rows.Err()
}

// ResendInvite replaces an open activation link by a new one (new token, new
// term; the old link stops working) and sends it.
func (s *Service) ResendInvite(ctx context.Context, actorID, id int64) (sent bool, err error) {
	if !s.LinksAvailable() {
		return false, ErrLinksUnavailable
	}
	var newID int64
	var email, token string
	err = database.WithTx(ctx, s.repo.db, func(tx *sql.Tx) error {
		if err := stillSA(ctx, tx, actorID); err != nil {
			return err
		}
		var spec LinkSpec
		var companyID sql.NullInt64
		var role sql.NullString
		err := tx.QueryRowContext(ctx, `
			SELECT email, full_name, company_id, company_role FROM auth_links
			WHERE id = $1 AND purpose = 'activate' AND consumed_at IS NULL AND cancelled_at IS NULL FOR UPDATE`, id).
			Scan(&spec.Email, &spec.FullName, &companyID, &role)
		if errors.Is(err, sql.ErrNoRows) {
			return errNotFound
		}
		if err != nil {
			return err
		}
		if _, taken, err := EmailTaken(ctx, tx, spec.Email); err != nil || taken {
			if err == nil {
				err = errContactTaken
			}
			return err
		}
		spec.Purpose, spec.CompanyID, spec.CompanyRole, spec.CreatedBy = LinkActivate, companyID.Int64, role.String, actorID
		email = spec.Email
		if newID, token, err = IssueLink(ctx, tx, spec); err != nil {
			return err
		}
		return audit.Write(ctx, tx, audit.Event{ActorID: actorID, CompanyID: companyID.Int64, Action: "user.invite_resent"})
	})
	if err != nil {
		return false, err
	}
	return s.SendLink(ctx, newID, delivery.KindAccountInvite, email, token), nil
}

// CancelInvite stops an open activation link.
func (s *Service) CancelInvite(ctx context.Context, actorID, id int64) error {
	return database.WithTx(ctx, s.repo.db, func(tx *sql.Tx) error {
		if err := stillSA(ctx, tx, actorID); err != nil {
			return err
		}
		var companyID sql.NullInt64
		err := tx.QueryRowContext(ctx, `
			UPDATE auth_links SET cancelled_at = now()
			WHERE id = $1 AND purpose = 'activate' AND consumed_at IS NULL AND cancelled_at IS NULL
			RETURNING company_id`, id).Scan(&companyID)
		if errors.Is(err, sql.ErrNoRows) {
			return errNotFound
		}
		if err != nil {
			return err
		}
		return audit.Write(ctx, tx, audit.Event{ActorID: actorID, CompanyID: companyID.Int64, Action: "user.invite_cancelled"})
	})
}

// PendingLink is an open reset or email-change link of an account.
type PendingLink struct {
	ID        int64      `json:"id"`
	Purpose   string     `json:"purpose"`
	Email     string     `json:"email"`
	ExpiresAt time.Time  `json:"expires_at"`
	SentAt    *time.Time `json:"sent_at"`
}

// PendingLinks of an account, for its SA card.
func PendingLinks(ctx context.Context, q database.Querier, userID int64) ([]PendingLink, error) {
	rows, err := q.QueryContext(ctx, `
		SELECT id, purpose, email, expires_at, sent_at FROM auth_links
		WHERE user_id = $1 AND consumed_at IS NULL AND cancelled_at IS NULL AND expires_at > now()
		ORDER BY id DESC`, userID)
	if err != nil {
		return nil, fmt.Errorf("pending links: %w", err)
	}
	defer rows.Close()
	out := []PendingLink{}
	for rows.Next() {
		var l PendingLink
		if err := rows.Scan(&l.ID, &l.Purpose, &l.Email, &l.ExpiresAt, &l.SentAt); err != nil {
			return nil, err
		}
		out = append(out, l)
	}
	return out, rows.Err()
}
