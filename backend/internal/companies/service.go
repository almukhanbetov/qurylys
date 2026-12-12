package companies

import (
	"context"
	"crypto/rand"
	"fmt"
	"regexp"
	"slices"
	"strings"
	"time"

	"github.com/qurylys/qurylys/backend/internal/auth"
	"github.com/qurylys/qurylys/backend/internal/database"
	"github.com/qurylys/qurylys/backend/internal/httpx"
	"github.com/qurylys/qurylys/backend/internal/locations"
	"github.com/qurylys/qurylys/backend/internal/ratelimit"
	"github.com/qurylys/qurylys/backend/internal/validate"
)

type Service struct {
	repo  *Repository
	limit *ratelimit.Limiter
}

func NewService(repo *Repository, limit *ratelimit.Limiter) *Service {
	return &Service{repo: repo, limit: limit}
}

// clean validates and normalises company details.
func clean(d Details) (Details, error) {
	var err error
	for _, f := range []struct {
		field string
		value *string
		max   int
	}{
		{"name", &d.Name, 200}, {"city", &d.City, 100},
		{"legal_address", &d.LegalAddress, 300}, {"actual_address", &d.ActualAddress, 300},
		{"representative_name", &d.Representative, 120},
	} {
		if *f.value, err = validate.Text(f.field, *f.value, f.max); err != nil {
			return d, err
		}
	}
	if d.BIN, err = validate.BIN(d.BIN); err != nil {
		return d, err
	}
	if d.WorkPhone, err = validate.PhoneNumber("work_phone", d.WorkPhone); err != nil {
		return d, err
	}
	if !d.IsBuyer && !d.IsSupplier {
		return d, httpx.Invalid("company_type", "choose buyer, supplier or both")
	}
	d.Registration, err = cleanRegistration(d.Registration)
	return d, err
}

// cleanRegistration checks the fields that were sent; nil stays nil.
// Whether the codes exist is checked against the reference tables.
func cleanRegistration(r Registration) (Registration, error) {
	if r.LegalForm != nil && !slices.Contains(legalForms, *r.LegalForm) {
		return r, httpx.Invalid("legal_form", "must be ip or too")
	}
	if r.OKED != nil {
		v := strings.TrimSpace(*r.OKED)
		if !okedRe.MatchString(v) {
			return r, httpx.Invalid("oked", "must look like NN.NN.N")
		}
		r.OKED = &v
	}
	if r.TaxRegime != nil {
		v := strings.TrimSpace(*r.TaxRegime)
		if v == "" {
			return r, httpx.Invalid("tax_regime", "is required")
		}
		r.TaxRegime = &v
	}
	if r.CommercialName != nil {
		v := strings.TrimSpace(*r.CommercialName)
		if v != "" {
			var err error
			if v, err = validate.Text("commercial_name", v, 200); err != nil {
				return r, err
			}
		}
		r.CommercialName = &v
	}
	if r.ContactPosition != nil && !slices.Contains(positions, *r.ContactPosition) {
		return r, httpx.Invalid("contact_position", "unknown position")
	}
	if r.ContactEmail != nil {
		kind, v, err := validate.Contact(*r.ContactEmail)
		if err != nil || kind != validate.Email {
			return r, httpx.Invalid("contact_email", "must be a valid email")
		}
		r.ContactEmail = &v
	}
	return r, nil
}

var okedRe = regexp.MustCompile(`^[0-9]{2}\.[0-9]{2}\.[0-9]$`)

// registration is the business registration form: every field, a БИН/ИИН with
// a valid control digit and both consents. The commercial name is required
// here only (12.12.2026): companies created before, by older clients or
// without it keep working and are processed as before.
func registration(d Details, c Consents) error {
	if _, err := validate.CheckedBIN(d.BIN); err != nil {
		return err
	}
	for _, f := range []struct {
		field string
		set   bool
	}{
		{"legal_form", d.LegalForm != nil}, {"oked", d.OKED != nil}, {"vat_payer", d.VATPayer != nil},
		{"tax_regime", d.TaxRegime != nil}, {"contact_position", d.ContactPosition != nil}, {"contact_email", d.ContactEmail != nil},
	} {
		if !f.set {
			return httpx.Invalid(f.field, "is required")
		}
	}
	if d.CommercialName == nil || *d.CommercialName == "" {
		return httpx.Invalid("commercial_name", "is required")
	}
	if !c.PersonalData {
		return httpx.Invalid("consent_personal_data", "is required")
	}
	if !c.Terms {
		return httpx.Invalid("consent_terms", "is required")
	}
	return nil
}

// locate checks a location choice and takes the city from the classifier.
// keep is the code the company has now (see locations.Resolve).
func locate(ctx context.Context, q database.Querier, d *Details, keep string) error {
	if d.Location == nil {
		return nil
	}
	res, err := locations.Resolve(ctx, q, *d.Location, keep)
	if err != nil {
		return err
	}
	d.Location = &res.Choice
	d.City, d.kato = res.City, res.Code
	return nil
}

// needLocation: the business registration chooses the location from КАТО
// once the classifier is loaded; until then the city is typed, as before.
func needLocation(ctx context.Context, q database.Querier, d Details) error {
	if d.Location != nil {
		return nil
	}
	loaded, err := locations.Loaded(ctx, q)
	if err != nil {
		return err
	}
	if loaded {
		return errNoLocation
	}
	return nil
}

// Create makes the company. With consents it is the business registration:
// the stricter rules of registration apply and the consents are recorded.
func (s *Service) Create(ctx context.Context, p auth.Principal, d Details, consents *Consents) (int64, error) {
	if err := locate(ctx, s.repo.db, &d, ""); err != nil {
		return 0, err
	}
	d, err := clean(d)
	if err != nil {
		return 0, err
	}
	// A new number must have a valid control digit.
	if d.BIN, err = validate.CheckedBIN(d.BIN); err != nil {
		return 0, err
	}
	if consents != nil {
		if err := registration(d, *consents); err != nil {
			return 0, err
		}
		if err := needLocation(ctx, s.repo.db, d); err != nil {
			return 0, err
		}
	}
	if err := s.limit.Hit(ctx, ratelimit.Rule{Key: fmt.Sprintf("company:create:%d", p.UserID), Max: 20, Window: 24 * time.Hour}); err != nil {
		return 0, err
	}
	// The slug is a random technical key: it must not depend on editable names.
	return s.repo.create(ctx, p, "c-"+strings.ToLower(rand.Text()), d, consents)
}

// Check validates a registration before the account exists, so a guest does
// not confirm the email only to learn that a field is wrong. It does not tell
// whether the БИН/ИИН is taken: that is answered to the account owner only.
func (s *Service) Check(ctx context.Context, ip string, d Details, c Consents) error {
	if err := s.limit.Hit(ctx, ratelimit.Rule{Key: "company:check:" + ip, Max: 120, Window: time.Hour}); err != nil {
		return err
	}
	if err := locate(ctx, s.repo.db, &d, ""); err != nil {
		return err
	}
	d, err := clean(d)
	if err != nil {
		return err
	}
	if err := registration(d, c); err != nil {
		return err
	}
	if err := needLocation(ctx, s.repo.db, d); err != nil {
		return err
	}
	return references(ctx, s.repo.db, 0, d.Registration)
}

func (s *Service) Options(ctx context.Context) (Options, error) {
	o, err := s.repo.options(ctx)
	o.LegalForms, o.Positions = legalForms, positions
	return o, err
}

func (s *Service) Update(ctx context.Context, p auth.Principal, id int64, d Details) error {
	// Authorise before validating, so a stranger learns nothing from the answer.
	if _, err := Authorize(ctx, s.repo.db, p, id, true, false); err != nil {
		return err
	}
	if d.Location != nil {
		keep, err := s.repo.katoCode(ctx, id)
		if err != nil {
			return err
		}
		if err := locate(ctx, s.repo.db, &d, keep); err != nil {
			return err
		}
	}
	d, err := clean(d)
	if err != nil {
		return err
	}
	return s.repo.update(ctx, p, id, d)
}

func (s *Service) SetRole(ctx context.Context, p auth.Principal, id, userID int64, role string) error {
	if role != RoleOwner && role != RoleEmployee {
		return httpx.Invalid("role", "must be owner or employee")
	}
	return s.repo.setRole(ctx, p, id, userID, role)
}

func (s *Service) Invite(ctx context.Context, p auth.Principal, id int64, contact string) error {
	kind, contact, err := validate.Contact(contact)
	if err != nil {
		return err
	}
	if err := s.limit.Hit(ctx, ratelimit.Rule{Key: fmt.Sprintf("invite:%d", p.UserID), Max: 100, Window: 24 * time.Hour}); err != nil {
		return err
	}
	return s.repo.invite(ctx, p, id, kind, contact)
}
