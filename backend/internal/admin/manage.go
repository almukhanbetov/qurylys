package admin

import (
	"context"
	"database/sql"
	"errors"
	"fmt"
	"net/http"
	"time"

	"github.com/qurylys/qurylys/backend/internal/audit"
	"github.com/qurylys/qurylys/backend/internal/auth"
	"github.com/qurylys/qurylys/backend/internal/companies"
	"github.com/qurylys/qurylys/backend/internal/database"
	"github.com/qurylys/qurylys/backend/internal/delivery"
	"github.com/qurylys/qurylys/backend/internal/httpx"
	"github.com/qurylys/qurylys/backend/internal/ratelimit"
	"github.com/qurylys/qurylys/backend/internal/validate"
)

// The super administrator creates people and companies and manages the staff
// of companies (docs/plans/sa-user-company-management.md, stages 2–3).
//
// A person is never created as a users row by the SA: a new person gets an
// activation link by email and the account appears when they open it, set a
// password and give the consents (2.1). An existing account is invited into a
// company and accepts itself (decision Q2). Each change is one transaction
// with its journal entry; the email goes out after the commit, and a failed
// delivery leaves the link to be sent again.

const (
	ScenarioStandalone      = "standalone"
	ScenarioNewCompany      = "new_company"
	ScenarioExistingCompany = "existing_company"

	OutcomeActivation = "activation" // a new person got an activation link
	OutcomeInvitation = "invitation" // an existing account was invited into the company
)

var (
	errScenario         = httpx.Invalid("scenario", "must be standalone, new_company or existing_company")
	errRole             = httpx.Invalid("role", "must be owner or employee")
	errContactTaken     = httpx.NewError(http.StatusConflict, "contact_taken", "An account with this email already exists")
	errAlreadyInvited   = httpx.NewError(http.StatusConflict, "already_invited", "This email already has an activation link that works")
	errAlreadyMember    = httpx.NewError(http.StatusConflict, "already_member", "The account is already a member of the company")
	errUserDeleted      = httpx.NewError(http.StatusConflict, "user_deleted", "The account with this email is deleted; restore it first")
	errCompanySuspended = httpx.NewError(http.StatusConflict, "company_suspended", "The company is suspended")
	errBINTaken         = httpx.NewError(http.StatusConflict, "bin_taken", "A company with this BIN is already registered")
)

// Person is whom the SA adds: name and email of a new person, or the email of
// an existing account (the name is then ignored).
type Person struct {
	FullName string `json:"full_name"`
	Email    string `json:"email"`
}

// Created is the result of a creation: what was made and whether the email went out.
type Created struct {
	Outcome   string `json:"outcome"`
	InviteID  int64  `json:"invite_id,omitempty"`
	UserID    int64  `json:"user_id,omitempty"`
	CompanyID int64  `json:"company_id,omitempty"`
	Sent      bool   `json:"sent"`
}

// Manager does the SA's changes; it is nil when the router did not give it.
type Manager struct {
	db    *sql.DB
	links *auth.Service
	limit *ratelimit.Limiter
}

func NewManager(db *sql.DB, links *auth.Service, limit *ratelimit.Limiter) *Manager {
	return &Manager{db: db, links: links, limit: limit}
}

func (m *Manager) checkPerson(p Person, needName bool) (Person, error) {
	kind, email, err := validate.Contact(p.Email)
	if err != nil || kind != validate.Email {
		return p, httpx.Invalid("email", "must be a valid email")
	}
	p.Email = email
	if needName {
		if p.FullName, err = validate.Text("full_name", p.FullName, 120); err != nil {
			return p, err
		}
	}
	return p, nil
}

// limitCreate bounds what one SA creates a day, against a runaway script.
func (m *Manager) limitCreate(ctx context.Context, actorID int64) error {
	return m.limit.Hit(ctx, ratelimit.Rule{Key: fmt.Sprintf("sa:create:%d", actorID), Max: 300, Window: 24 * time.Hour})
}

func stillSA(ctx context.Context, tx *sql.Tx, actorID int64) error {
	ok, err := auth.HasRole(ctx, tx, actorID, auth.RoleSA)
	if err == nil && !ok {
		err = errForbidden
	}
	return err
}

// pending is what attach made; the message goes out after the commit.
type pending struct {
	created Created
	linkID  int64
	token   string
	email   string
}

// attach adds a person to a company (companyID 0: to no company) with a role:
// an existing account gets an invitation, a new person an activation link.
func attach(ctx context.Context, tx *sql.Tx, actorID, companyID int64, p Person, role string) (pending, error) {
	out := pending{email: p.Email}
	var userID int64
	var status string
	err := tx.QueryRowContext(ctx, `SELECT id, status FROM users WHERE email = $1`, p.Email).Scan(&userID, &status)
	switch {
	case errors.Is(err, sql.ErrNoRows):
	case err != nil:
		return out, err
	case companyID == 0:
		return out, errContactTaken
	case status == "deleted":
		return out, errUserDeleted
	default:
		var member bool
		if err := tx.QueryRowContext(ctx, `SELECT EXISTS (SELECT 1 FROM company_members WHERE company_id = $1 AND user_id = $2)`,
			companyID, userID).Scan(&member); err != nil {
			return out, err
		}
		if member {
			return out, errAlreadyMember
		}
		out.created = Created{Outcome: OutcomeInvitation, UserID: userID, CompanyID: companyID}
		return out, auth.InviteToCompany(ctx, tx, companyID, p.Email, role, actorID)
	}
	if open, err := auth.OpenActivation(ctx, tx, p.Email); err != nil || open {
		if err == nil {
			err = errAlreadyInvited
		}
		return out, err
	}
	name, err := validate.Text("full_name", p.FullName, 120)
	if err != nil {
		return out, err
	}
	p.FullName = name
	spec := auth.LinkSpec{Purpose: auth.LinkActivate, Email: p.Email, FullName: p.FullName, CompanyID: companyID, CreatedBy: actorID}
	if companyID != 0 {
		spec.CompanyRole = role
	}
	id, token, err := auth.IssueLink(ctx, tx, spec)
	if err != nil {
		return out, err
	}
	out.linkID, out.token = id, token
	out.created = Created{Outcome: OutcomeActivation, InviteID: id, CompanyID: companyID}
	details := map[string]any{"source": "sa"}
	if companyID != 0 {
		details["role"] = role
	}
	return out, writeAudit(ctx, tx, actorID, companyID, 0, "user.invited", details)
}

func writeAudit(ctx context.Context, tx *sql.Tx, actorID, companyID, targetID int64, action string, details map[string]any) error {
	return audit.Write(ctx, tx, audit.Event{ActorID: actorID, CompanyID: companyID, TargetUserID: targetID, Action: action, Details: details})
}

// deliver sends the message of what attach made.
func (m *Manager) deliver(ctx context.Context, p pending) Created {
	c := p.created
	switch c.Outcome {
	case OutcomeActivation:
		c.Sent = m.links.SendLink(ctx, p.linkID, delivery.KindAccountInvite, p.email, p.token)
	case OutcomeInvitation:
		c.Sent = m.links.SendNotice(ctx, delivery.KindCompanyInvite, p.email, "/account/invitations")
	}
	return c
}

// lockUsable locks a company the SA may add people to: it exists, is not
// deleted, suspended or demo.
func lockUsable(ctx context.Context, tx *sql.Tx, id int64) error {
	status, demo, err := companies.LockForSA(ctx, tx, id)
	switch {
	case err != nil:
		if companies.IsNotFound(err) {
			return errNotFound
		}
		return err
	case demo:
		return errDemo
	case status == statusDeleted:
		return errDeleted
	case status != "active":
		return errCompanySuspended
	}
	return nil
}

// CreateUser: scenario standalone (a person without a company),
// existing_company (into a company with a role) or new_company (a new company
// with the person as its owner).
func (m *Manager) CreateUser(ctx context.Context, actorID int64, scenario string, p Person, companyID int64, role string, d *companies.Details) (Created, error) {
	switch scenario {
	case ScenarioStandalone:
		companyID, role = 0, ""
	case ScenarioExistingCompany:
		if role != companies.RoleOwner && role != companies.RoleEmployee {
			return Created{}, errRole
		}
		if companyID <= 0 {
			return Created{}, httpx.Invalid("company_id", "is required")
		}
	case ScenarioNewCompany:
		if d == nil {
			return Created{}, httpx.Invalid("company", "is required")
		}
		return m.CreateCompany(ctx, actorID, *d, p)
	default:
		return Created{}, errScenario
	}
	if !m.links.LinksAvailable() {
		return Created{}, auth.ErrLinksUnavailable
	}
	p, err := m.checkPerson(p, false)
	if err != nil {
		return Created{}, err
	}
	if err := m.limitCreate(ctx, actorID); err != nil {
		return Created{}, err
	}
	var made pending
	err = database.WithTx(ctx, m.db, func(tx *sql.Tx) error {
		if err := stillSA(ctx, tx, actorID); err != nil {
			return err
		}
		if companyID != 0 {
			if err := lockUsable(ctx, tx, companyID); err != nil {
				return err
			}
		}
		var err error
		made, err = attach(ctx, tx, actorID, companyID, p, role)
		return err
	})
	if err != nil {
		return Created{}, err
	}
	return m.deliver(ctx, made), nil
}

// CreateCompany creates a company with its owner (decision Q11: the owner is
// required): a new person gets an activation link as owner, an existing
// account an owner invitation.
func (m *Manager) CreateCompany(ctx context.Context, actorID int64, d companies.Details, owner Person) (Created, error) {
	if !m.links.LinksAvailable() {
		return Created{}, auth.ErrLinksUnavailable
	}
	owner, err := m.checkPerson(owner, false)
	if err != nil {
		return Created{}, err
	}
	d, err = companies.CheckForSA(ctx, m.db, d)
	if err != nil {
		return Created{}, err
	}
	if err := m.limitCreate(ctx, actorID); err != nil {
		return Created{}, err
	}
	var made pending
	err = database.WithTx(ctx, m.db, func(tx *sql.Tx) error {
		if err := stillSA(ctx, tx, actorID); err != nil {
			return err
		}
		id, err := companies.CreateForSA(ctx, tx, actorID, d)
		if err != nil {
			if companies.IsBINTaken(err) {
				return errBINTaken
			}
			return err
		}
		made, err = attach(ctx, tx, actorID, id, owner, companies.RoleOwner)
		made.created.CompanyID = id
		return err
	})
	if err != nil {
		return Created{}, err
	}
	return m.deliver(ctx, made), nil
}

// AddMember adds a person to a company with a role (same as existing_company).
func (m *Manager) AddMember(ctx context.Context, actorID, companyID int64, p Person, role string) (Created, error) {
	return m.CreateUser(ctx, actorID, ScenarioExistingCompany, p, companyID, role, nil)
}

// UpdateCompany changes the details of a company that is not deleted or demo.
func (m *Manager) UpdateCompany(ctx context.Context, actorID, id int64, d companies.Details) error {
	return database.WithTx(ctx, m.db, func(tx *sql.Tx) error {
		if err := stillSA(ctx, tx, actorID); err != nil {
			return err
		}
		status, demo, err := companies.LockForSA(ctx, tx, id)
		switch {
		case err != nil:
			if companies.IsNotFound(err) {
				return errNotFound
			}
			return err
		case demo:
			return errDemo
		case status == statusDeleted:
			return errDeleted
		}
		err = companies.UpdateForSA(ctx, tx, actorID, id, d)
		if companies.IsBINTaken(err) {
			return errBINTaken
		}
		return err
	})
}

// member runs a change of the staff of a usable company.
func (m *Manager) member(ctx context.Context, actorID, companyID int64, change func(tx *sql.Tx) error) error {
	return database.WithTx(ctx, m.db, func(tx *sql.Tx) error {
		if err := stillSA(ctx, tx, actorID); err != nil {
			return err
		}
		if err := lockUsable(ctx, tx, companyID); err != nil {
			return err
		}
		return change(tx)
	})
}

func (m *Manager) SetMemberRole(ctx context.Context, actorID, companyID, userID int64, role string) error {
	return m.member(ctx, actorID, companyID, func(tx *sql.Tx) error {
		return companies.SetMemberRoleForSA(ctx, tx, actorID, companyID, userID, role)
	})
}

func (m *Manager) RemoveMember(ctx context.Context, actorID, companyID, userID int64) error {
	return m.member(ctx, actorID, companyID, func(tx *sql.Tx) error {
		return companies.RemoveMemberForSA(ctx, tx, actorID, companyID, userID)
	})
}

// CancelInvitation cancels a pending invitation of an existing account; the
// company may be suspended (the invitation is then waiting anyway).
func (m *Manager) CancelInvitation(ctx context.Context, actorID, companyID, invitationID int64) error {
	return database.WithTx(ctx, m.db, func(tx *sql.Tx) error {
		if err := stillSA(ctx, tx, actorID); err != nil {
			return err
		}
		if _, _, err := companies.LockForSA(ctx, tx, companyID); err != nil {
			if companies.IsNotFound(err) {
				return errNotFound
			}
			return err
		}
		return companies.CancelInvitationForSA(ctx, tx, actorID, companyID, invitationID)
	})
}
