package brands

import (
	"context"
	"fmt"
	"strings"
	"time"
	"unicode"
	"unicode/utf8"

	"github.com/qurylys/qurylys/backend/internal/auth"
	"github.com/qurylys/qurylys/backend/internal/httpx"
	"github.com/qurylys/qurylys/backend/internal/ratelimit"
)

type Service struct {
	repo  *Repository
	limit *ratelimit.Limiter
}

func NewService(repo *Repository, limit *ratelimit.Limiter) *Service {
	return &Service{repo: repo, limit: limit}
}

// Normalize trims and collapses spaces; the database stores names in this form.
func Normalize(raw string) string { return strings.Join(strings.Fields(raw), " ") }

func name(raw string) (string, error) {
	v := Normalize(raw)
	if v == "" || utf8.RuneCountInString(v) > 100 || strings.ContainsFunc(v, unicode.IsControl) {
		return "", httpx.Invalid("brand_name", "is required, up to 100 characters")
	}
	return v, nil
}

func (s *Service) hit(ctx context.Context, p auth.Principal) error {
	return s.limit.Hit(ctx, ratelimit.Rule{Key: fmt.Sprintf("brands:write:%d", p.UserID), Max: 600, Window: time.Hour})
}

func (s *Service) Create(ctx context.Context, p auth.Principal, raw string, d Details) (int64, error) {
	n, err := name(raw)
	if err != nil {
		return 0, err
	}
	if d, err = details(d, n); err != nil {
		return 0, err
	}
	if err := s.hit(ctx, p); err != nil {
		return 0, err
	}
	return s.repo.create(ctx, p, n, d)
}

// Update is the edit dialog. Fields left nil keep their value, so an older
// client that sends only {version, name} renames without touching the rest.
type Update struct {
	Name         *string
	CategorySet  bool // category_id was sent (null clears it)
	CategoryID   *int64
	Country      *string
	Distributor  *string
	Aliases      *[]string
	Certificates *[]string
	Published    *bool
}

// Update changes the sent fields and returns the version after the change;
// an edit that changes nothing keeps the version.
func (s *Service) Update(ctx context.Context, p auth.Principal, id int64, version int, u Update) (int, error) {
	if u.Name != nil {
		n, err := name(*u.Name)
		if err != nil {
			return 0, err
		}
		u.Name = &n
	}
	if err := s.hit(ctx, p); err != nil {
		return 0, err
	}
	return s.repo.update(ctx, p, id, version, u)
}

func (s *Service) UploadLogo(ctx context.Context, p auth.Principal, id int64, version int, data []byte) (int, error) {
	ct, err := detectLogo(data)
	if err != nil {
		return 0, err
	}
	if err := s.hit(ctx, p); err != nil {
		return 0, err
	}
	return s.repo.setLogo(ctx, p, id, version, ct, data)
}

func (s *Service) DeleteLogo(ctx context.Context, p auth.Principal, id int64, version int) (int, error) {
	if err := s.hit(ctx, p); err != nil {
		return 0, err
	}
	return s.repo.setLogo(ctx, p, id, version, "", nil)
}

// text normalises a single-line field: spaces collapsed, no control characters.
func text(field, raw string, maxLen int) (string, error) {
	v := Normalize(raw)
	if utf8.RuneCountInString(v) > maxLen || strings.ContainsFunc(v, unicode.IsControl) || !utf8.ValidString(v) {
		return "", httpx.Invalid(field, fmt.Sprintf("up to %d characters, one line", maxLen))
	}
	return v, nil
}

// list normalises aliases or certificates: empty items dropped, duplicates
// (ignoring case) and items equal to skip removed, order kept.
func list(field string, raw []string, skip string) ([]string, error) {
	out := []string{}
	seen := map[string]bool{strings.ToLower(skip): skip != ""}
	for _, r := range raw {
		v, err := text(field, r, 100)
		if err != nil {
			return nil, err
		}
		k := strings.ToLower(v)
		if v == "" || seen[k] {
			continue
		}
		seen[k] = true
		out = append(out, v)
	}
	if len(out) > 30 {
		return nil, httpx.Invalid(field, "up to 30 items")
	}
	return out, nil
}

// details validates the fields of a new brand.
func details(d Details, brandName string) (Details, error) {
	var err error
	if d.Country, err = text("country", d.Country, 100); err != nil {
		return d, err
	}
	if d.Distributor, err = text("official_distributor", d.Distributor, 200); err != nil {
		return d, err
	}
	if d.Aliases, err = list("aliases", d.Aliases, brandName); err != nil {
		return d, err
	}
	if d.Certificates, err = list("certificates", d.Certificates, ""); err != nil {
		return d, err
	}
	if d.CategoryID != nil && *d.CategoryID < 1 {
		return d, httpx.Invalid("category_id", "unknown category")
	}
	return d, nil
}

func (s *Service) Delete(ctx context.Context, p auth.Principal, id int64, version int) error {
	if err := s.hit(ctx, p); err != nil {
		return err
	}
	return s.repo.remove(ctx, p, id, version)
}

// Link takes the brand text exactly as stored on the cards.
func (s *Service) Link(ctx context.Context, p auth.Principal, id int64, text string) (int64, error) {
	if text == "" || utf8.RuneCountInString(text) > 200 || !utf8.ValidString(text) {
		return 0, httpx.Invalid("text", "is required")
	}
	if err := s.hit(ctx, p); err != nil {
		return 0, err
	}
	return s.repo.link(ctx, p, id, text)
}
