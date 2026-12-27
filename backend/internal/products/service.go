package products

import (
	"context"
	"errors"
	"math/big"
	"net/url"
	"slices"
	"strconv"
	"strings"
	"unicode/utf8"
)

// ValidationError is returned for bad client input; handlers map it to 400.
type ValidationError struct {
	Field   string
	Message string
}

func (e *ValidationError) Error() string { return e.Field + ": " + e.Message }

var (
	ErrCategoryNotFound = errors.New("category not found")
	ErrSupplierNotFound = errors.New("supplier not found")
)

type Service struct {
	repo *Repository
}

func NewService(repo *Repository) *Service { return &Service{repo: repo} }

// RawListParams are untrusted query-string values.
type RawListParams struct {
	Q        string
	Category string
	Brand    string
	Supplier string
	GTIN     string
	PriceMin string
	PriceMax string
	InStock  string
	Sort     string
	Page     string
	PageSize string
	// Query: the whole query string, for the characteristic filters (f., b., min., max., u.).
	Query url.Values
}

// ParseListParams validates and normalises catalogue query parameters.
func ParseListParams(raw RawListParams) (ListFilter, error) {
	f := ListFilter{Sort: SortNewest, Page: 1, PageSize: DefaultPageSize}

	q := strings.TrimSpace(raw.Q)
	if utf8.RuneCountInString(q) > MaxQueryLength {
		return f, &ValidationError{Field: "q", Message: "must be at most 100 characters"}
	}
	f.Terms = splitTerms(q)

	if s := strings.TrimSpace(raw.Category); s != "" {
		if !isSlug(s) {
			return f, &ValidationError{Field: "category", Message: "must be a category slug"}
		}
		f.CategorySlug = s
	}

	if s := strings.TrimSpace(raw.Brand); s != "" {
		n, err := strconv.ParseInt(s, 10, 64)
		if err != nil || n < 1 {
			return f, &ValidationError{Field: "brand", Message: "must be a brand id"}
		}
		f.BrandID = n
	}

	if s := strings.TrimSpace(raw.Supplier); s != "" {
		n, err := strconv.ParseInt(s, 10, 64)
		if err != nil || n < 1 {
			return f, &ValidationError{Field: "supplier", Message: "must be a supplier id"}
		}
		f.SupplierID = n
	}

	if s := strings.TrimSpace(raw.GTIN); s != "" {
		if f.GTIN = gtinTerm(s); f.GTIN == "" {
			return f, &ValidationError{Field: "gtin", Message: "must be 8, 12, 13 or 14 digits"}
		}
	}
	var err error
	if f.PriceMin, err = parsePrice("price_min", raw.PriceMin); err != nil {
		return f, err
	}
	if f.PriceMax, err = parsePrice("price_max", raw.PriceMax); err != nil {
		return f, err
	}
	if f.PriceMax > 0 && f.PriceMin > f.PriceMax {
		return f, &ValidationError{Field: "price_max", Message: "must not be below price_min"}
	}
	switch strings.TrimSpace(raw.InStock) {
	case "":
	case "true":
		f.InStock = true
	default:
		return f, &ValidationError{Field: "in_stock", Message: "must be true or absent"}
	}

	if f.Attrs, err = ParseAttrFilters(raw.Query); err != nil {
		return f, err
	}
	if len(f.Attrs) > 0 && f.CategorySlug == "" {
		return f, &ValidationError{Field: "filter", Message: "characteristic filters need a category"}
	}

	if s := strings.TrimSpace(raw.Sort); s != "" {
		if _, ok := sortClauses[Sort(s)]; !ok {
			return f, &ValidationError{Field: "sort", Message: "must be one of newest, price_asc, price_desc, offers"}
		}
		f.Sort = Sort(s)
	}

	if s := strings.TrimSpace(raw.Page); s != "" {
		n, err := strconv.Atoi(s)
		if err != nil || n < 1 || n > 10000 {
			return f, &ValidationError{Field: "page", Message: "must be an integer from 1 to 10000"}
		}
		f.Page = n
	}

	if s := strings.TrimSpace(raw.PageSize); s != "" {
		n, err := strconv.Atoi(s)
		if err != nil || n < 1 || n > MaxPageSize {
			return f, &ValidationError{Field: "page_size", Message: "must be an integer from 1 to 48"}
		}
		f.PageSize = n
	}

	return f, nil
}

// parsePrice reads an amount in tiyn; "" is no limit.
func parsePrice(field, raw string) (int64, error) {
	s := strings.TrimSpace(raw)
	if s == "" {
		return 0, nil
	}
	n, err := strconv.ParseInt(s, 10, 64)
	if err != nil || n < 1 {
		return 0, &ValidationError{Field: field, Message: "must be a positive amount in tiyn"}
	}
	return n, nil
}

// splitTerms splits the query by whitespace, drops duplicates and keeps at most
// MaxSearchTerms words.
func splitTerms(q string) []string {
	var terms []string
	seen := map[string]bool{}
	for _, w := range strings.Fields(q) {
		key := strings.ToLower(w)
		if seen[key] {
			continue
		}
		seen[key] = true
		terms = append(terms, w)
		if len(terms) == MaxSearchTerms {
			break
		}
	}
	return terms
}

func isSlug(s string) bool {
	if len(s) > 100 {
		return false
	}
	for i, r := range s {
		switch {
		case r >= 'a' && r <= 'z', r >= '0' && r <= '9':
		case r == '-' && i > 0 && i < len(s)-1:
		default:
			return false
		}
	}
	return true
}

func (s *Service) List(ctx context.Context, f ListFilter) (*Page, error) {
	if f.CategorySlug != "" {
		if err := s.category(ctx, &f); err != nil {
			return nil, err
		}
	}

	if f.SupplierID > 0 {
		ok, err := s.repo.SupplierPublic(ctx, f.SupplierID)
		if err != nil {
			return nil, err
		}
		if !ok {
			return nil, ErrSupplierNotFound
		}
	}
	if err := s.resolve(ctx, &f); err != nil {
		return nil, err
	}
	if err := s.terms(ctx, &f); err != nil {
		return nil, err
	}
	items, total, err := s.repo.List(ctx, f)
	if err != nil {
		return nil, err
	}
	return &Page{
		Items:      items,
		Page:       f.Page,
		PageSize:   f.PageSize,
		Total:      total,
		TotalPages: (total + f.PageSize - 1) / f.PageSize,
	}, nil
}

// resolve checks the characteristic filters against the active template of the
// category and fills in what the query needs.
func (s *Service) resolve(ctx context.Context, f *ListFilter) error {
	if len(f.Attrs) == 0 {
		return nil
	}
	fields, err := s.repo.FilterFields(ctx, f.CategorySlug)
	if err != nil {
		return err
	}
	by := map[string]*filterField{}
	for i := range fields {
		by[fields[i].Code] = &fields[i]
	}
	bad := func(msg string) error { return &ValidationError{Field: "filter", Message: msg} }
	for i := range f.Attrs {
		a := &f.Attrs[i]
		fd, ok := by[a.Code]
		if !ok {
			return bad(a.Code + " is not a filter of this category")
		}
		a.attrID, a.kind = fd.ID, filterKinds[fd.Type]
		numeric := a.Min != "" || a.Max != "" || a.Unit != ""
		switch {
		case a.kind == FacetOptions && len(a.Values) > 0 && a.Bool == "" && !numeric:
			for _, code := range a.Values {
				i := slices.IndexFunc(fd.Options, func(o facetOptionRow) bool { return o.Code == code })
				if i < 0 {
					return bad("f." + a.Code + ": unknown value " + code)
				}
				a.optionIDs = append(a.optionIDs, fd.Options[i].ID)
			}
		case a.kind == FacetValues && len(a.Values) > 0 && a.Bool == "" && !numeric:
		case a.kind == FacetBoolean && a.Bool != "" && len(a.Values) == 0 && !numeric:
		case a.kind == FacetNumber && numeric && a.Bool == "" && len(a.Values) == 0:
			if a.Min != "" && a.Max != "" && decimalLess(a.Max, a.Min) {
				return bad("max." + a.Code + " is below min." + a.Code)
			}
			a.factor = fd.ToBase
			if a.Unit != "" {
				if fd.Quantity == "" {
					return bad("u." + a.Code + ": the characteristic has no unit")
				}
				if a.factor, err = s.repo.UnitFactor(ctx, a.Unit, fd.Quantity); err != nil {
					return err
				}
				if a.factor == "" {
					return bad("u." + a.Code + ": not a unit of " + fd.Quantity)
				}
			}
		default:
			return bad(a.Code + ": this kind of filter does not fit the characteristic")
		}
	}
	return nil
}

// Facets are the characteristic filters of a leaf category for the query; a
// category without a template has none.
func (s *Service) Facets(ctx context.Context, f ListFilter) (*Facets, error) {
	if err := s.category(ctx, &f); err != nil {
		return nil, err
	}
	if f.SupplierID > 0 {
		if ok, err := s.repo.SupplierPublic(ctx, f.SupplierID); err != nil {
			return nil, err
		} else if !ok {
			return nil, ErrSupplierNotFound
		}
	}
	if err := s.resolve(ctx, &f); err != nil {
		return nil, err
	}
	if err := s.terms(ctx, &f); err != nil {
		return nil, err
	}
	out := &Facets{Category: f.CategorySlug, Facets: []Facet{}}
	var err error
	if out.Total, err = s.repo.Count(ctx, f); err != nil {
		return nil, err
	}
	fields, err := s.repo.FilterFields(ctx, f.CategorySlug)
	if err != nil {
		return nil, err
	}
	// Disjunctive: the counts of a characteristic ignore its own filter. The
	// characteristics without a filter of their own share one filter and are
	// counted together; each filtered one is counted without its own filter.
	own := func(fd filterField) int {
		return slices.IndexFunc(f.Attrs, func(a AttrFilter) bool { return a.Code == fd.Code })
	}
	var plain []filterField
	for _, fd := range fields {
		if own(fd) < 0 {
			plain = append(plain, fd)
		}
	}
	counted, err := s.repo.Facets(ctx, f, plain)
	if err != nil {
		return nil, err
	}
	next := 0
	for _, fd := range fields {
		i := own(fd)
		if i < 0 {
			out.Facets = append(out.Facets, counted[next])
			next++
			continue
		}
		other := f
		other.Attrs = slices.Delete(slices.Clone(f.Attrs), i, i+1)
		one, err := s.repo.Facets(ctx, other, []filterField{fd})
		if err != nil {
			return nil, err
		}
		facet := one[0]
		facet.Selected = true
		for j := range facet.Options {
			facet.Options[j].Selected = slices.Contains(f.Attrs[i].Values, facet.Options[j].Code)
		}
		for j := range facet.Values {
			facet.Values[j].Selected = slices.Contains(f.Attrs[i].Values, facet.Values[j].Value)
		}
		out.Facets = append(out.Facets, facet)
	}
	return out, nil
}

// terms finds once per request the list values named like each search term
// (ListFilter.termOptions), instead of in every query of the request.
func (s *Service) terms(ctx context.Context, f *ListFilter) error {
	f.termOptions = make([][]int64, len(f.Terms))
	for i, t := range f.Terms {
		ids, err := s.repo.OptionIDs(ctx, t)
		if err != nil {
			return err
		}
		f.termOptions[i] = ids
	}
	return nil
}

// category resolves the category subtree once for the whole request
// (ListFilter.categoryIDs); ErrCategoryNotFound without an active category.
func (s *Service) category(ctx context.Context, f *ListFilter) error {
	ids, err := s.repo.CategoryIDs(ctx, f.CategorySlug)
	if err != nil {
		return err
	}
	if len(ids) == 0 {
		return ErrCategoryNotFound
	}
	f.categoryIDs = ids
	return nil
}

// decimalLess compares two decimals of filterDecimal exactly, without float.
func decimalLess(a, b string) bool {
	ra, _ := new(big.Rat).SetString(a)
	rb, _ := new(big.Rat).SetString(b)
	return ra.Cmp(rb) < 0
}

func (s *Service) Get(ctx context.Context, id int64) (*Detail, error) {
	return s.repo.Get(ctx, id)
}

// ParseID validates a positive integer path parameter.
func ParseID(raw string) (int64, error) {
	id, err := strconv.ParseInt(raw, 10, 64)
	if err != nil || id < 1 {
		return 0, &ValidationError{Field: "id", Message: "must be a positive integer"}
	}
	return id, nil
}
