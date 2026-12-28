package catalog

import (
	"context"
	"fmt"
	"slices"
	"strings"
	"time"
	"unicode"
	"unicode/utf8"

	"github.com/qurylys/qurylys/backend/internal/auth"
	"github.com/qurylys/qurylys/backend/internal/gtin"
	"github.com/qurylys/qurylys/backend/internal/httpx"
	"github.com/qurylys/qurylys/backend/internal/images"
	"github.com/qurylys/qurylys/backend/internal/products"
	"github.com/qurylys/qurylys/backend/internal/ratelimit"
)

type Service struct {
	repo  *Repository
	limit *ratelimit.Limiter
}

func NewService(repo *Repository, limit *ratelimit.Limiter) *Service {
	return &Service{repo: repo, limit: limit}
}

// SourceKinds are the accepted sources of a GTIN confirmation (S4.4); the list
// itself is gtin.SourceKinds, which cards uses too.
var SourceKinds = gtin.SourceKinds

// text allows an empty value (drafts); multiline keeps line breaks.
func text(field, raw string, max int, multiline bool) (string, error) {
	v := strings.TrimSpace(raw)
	bad := strings.ContainsFunc(v, func(r rune) bool {
		return unicode.IsControl(r) && !(multiline && (r == '\n' || r == '\r' || r == '\t'))
	})
	if bad || utf8.RuneCountInString(v) > max {
		return "", httpx.Invalid(field, "invalid or too long")
	}
	return v, nil
}

func (f Fields) noGTIN() string {
	if f.NoGTINReason == nil {
		return ""
	}
	return *f.NoGTINReason
}

// clean validates what is filled in; completeness is checked on submission.
func clean(f Fields) (Fields, error) {
	var err error
	reason := f.noGTIN()
	for _, x := range []struct {
		field string
		value *string
		max   int
		multi bool
	}{
		{"name_kk", &f.NameKK, 200, false}, {"name_ru", &f.NameRU, 200, false}, {"brand", &f.Brand, 100, false},
		{"description_kk", &f.DescriptionKK, 2000, true}, {"description_ru", &f.DescriptionRU, 2000, true},
		{"gtin_source", &f.Source, 500, false}, {"no_gtin_reason", &reason, 500, false},
	} {
		if *x.value, err = text(x.field, *x.value, x.max, x.multi); err != nil {
			return f, err
		}
	}
	if f.NoGTINReason != nil {
		f.NoGTINReason = &reason
	}
	if f.Details != nil {
		d, err := f.Details.Clean()
		if err != nil {
			return f, err
		}
		f.Details = &d
	}
	if f.Unit != "" && !slices.Contains(products.Units, f.Unit) {
		return f, httpx.Invalid("unit", "unknown unit")
	}
	if f.GTIN != nil && strings.TrimSpace(*f.GTIN) == "" {
		f.GTIN = nil
	}
	if f.GTIN != nil {
		v, ok := gtin.Normalize(*f.GTIN)
		if !ok {
			return f, httpx.Invalid("gtin", "must be a GTIN with a correct check digit")
		}
		f.GTIN = &v
	}
	if f.SourceKind != nil && *f.SourceKind == "" {
		f.SourceKind = nil
	}
	if f.SourceKind != nil && !slices.Contains(SourceKinds, *f.SourceKind) {
		return f, httpx.Invalid("gtin_source", "unknown source")
	}
	if f.GTIN != nil && reason != "" {
		return f, errGTINChoice
	}
	f.Characteristics, err = f.Characteristics.Trim()
	return f, err
}

// complete lists what a moderator needs. The GTIN is declared, not yet confirmed;
// a change request keeps the card's GTIN and has none of its own.
func (f Fields) complete(change bool) error {
	switch {
	case f.CategoryID == nil:
		return errCategory
	case f.NameKK == "":
		return httpx.Invalid("name_kk", "is required")
	case f.NameRU == "":
		return httpx.Invalid("name_ru", "is required")
	case f.Unit == "":
		return httpx.Invalid("unit", "is required")
	case change || f.noGTIN() != "":
		return nil
	case f.GTIN == nil:
		return httpx.Invalid("gtin", "is required")
	case f.SourceKind == nil || f.Source == "":
		return httpx.Invalid("gtin_source", "is required")
	}
	return nil
}

// completeNew is what a submission needs beyond complete: the PDF asks for a
// description, a photo and the manufacturer of a branded product. It is not
// asked again on the decision: older requests under review stay decidable.
func (f Fields) completeNew() error {
	switch {
	case f.DescriptionKK == "":
		return httpx.Invalid("description_kk", "is required")
	case f.DescriptionRU == "":
		return httpx.Invalid("description_ru", "is required")
	case f.Brand != "" && (f.Details == nil || f.Details.Manufacturer == ""):
		return httpx.Invalid("manufacturer", "is required for a branded product")
	case len(f.ImageIDs) == 0:
		return images.ErrRequired
	}
	return nil
}

func (s *Service) Create(ctx context.Context, p auth.Principal, companyID int64, f Input) (int64, error) {
	var err error
	f.Fields, err = clean(f.Fields)
	if err != nil {
		return 0, err
	}
	if err := s.limit.Hit(ctx, ratelimit.Rule{Key: fmt.Sprintf("catalog:create:%d", p.UserID), Max: 100, Window: 24 * time.Hour}); err != nil {
		return 0, err
	}
	return s.repo.create(ctx, p, companyID, f)
}

func (s *Service) Update(ctx context.Context, p auth.Principal, companyID, id int64, f Input) error {
	var err error
	f.Fields, err = clean(f.Fields)
	if err != nil {
		return err
	}
	return s.repo.update(ctx, p, companyID, id, f)
}

func (s *Service) GTINCheck(ctx context.Context, p auth.Principal, companyID int64, raw string) (*GTINCheck, error) {
	v, ok := gtin.Normalize(raw)
	if !ok {
		return nil, httpx.Invalid("gtin", "must be a GTIN with a correct check digit")
	}
	return s.repo.gtinCheck(ctx, p, companyID, v)
}

func (s *Service) ConfirmGTIN(ctx context.Context, p auth.Principal, id int64, submissionNo int, kind, source string) error {
	source, err := text("gtin_source", source, 500, false)
	if err != nil {
		return err
	}
	if source == "" || !slices.Contains(SourceKinds, kind) {
		return httpx.Invalid("gtin_source", "the verified source is required")
	}
	return s.repo.confirmGTIN(ctx, p, id, submissionNo, kind, source)
}

var decisions = map[string]struct{ status, action string }{
	"approve":         {StatusApproved, "approved"},
	"request_changes": {StatusNeedsChanges, "changes_requested"},
	"reject":          {StatusRejected, "rejected"},
}

func (s *Service) Decide(ctx context.Context, p auth.Principal, id int64, submissionNo int, decision, comment string) error {
	d, ok := decisions[decision]
	if !ok {
		return httpx.Invalid("decision", "must be approve, request_changes or reject")
	}
	comment, err := text("comment", comment, maxComment, true)
	if err != nil {
		return err
	}
	if comment == "" && d.status != StatusApproved {
		return httpx.Invalid("comment", "is required")
	}
	return s.repo.decide(ctx, p, id, submissionNo, d.status, d.action, comment)
}
