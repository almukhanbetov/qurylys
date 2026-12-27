package products

import (
	"maps"
	"net/url"
	"regexp"
	"slices"
	"strings"
)

// Filters by the characteristics of the category template (Catalog 2.0,
// docs/catalog.md). The syntax is the one of KASPIGOODS:
//
//	f.<code>=a,b      any of the options (enum, multi_enum) or of the values (groups)
//	b.<code>=true     yes/no
//	min.<code>=10     numbers, in the unit of the characteristic or in u.<code>
//	max.<code>=14
//	u.<code>=m        a unit of the same quantity (measure_units)
//
// Only characteristics with filter ≠ none in the active version of the
// category's template; values of one characteristic are joined by OR, different
// characteristics by AND. Every value goes to SQL as a $n parameter.

const (
	MaxAttrFilters  = 20
	MaxFilterValues = 50
)

// filterKinds is how a characteristic type is filtered: the types with
// templates.Kind.Filter (TestCatalogV2FilterKinds compares; products cannot
// import templates, which imports products.Units).
var filterKinds = map[string]string{
	"enum":       FacetOptions,
	"multi_enum": FacetOptions,
	"groups":     FacetValues,
	"boolean":    FacetBoolean,
	"integer":    FacetNumber,
	"number":     FacetNumber,
}

// FilterKinds are the filterable types, sorted, for the test above.
func FilterKinds() []string {
	out := make([]string, 0, len(filterKinds))
	for t := range filterKinds {
		out = append(out, t)
	}
	slices.Sort(out)
	return out
}

const (
	FacetOptions = "options" // check boxes with counts
	FacetValues  = "values"  // the values met, e.g. cable cores 3×2.5
	FacetBoolean = "boolean"
	FacetNumber  = "number" // from – to
)

var (
	filterCode    = regexp.MustCompile(`^[a-z][a-z0-9_]{1,59}$`)
	filterDecimal = regexp.MustCompile(`^-?\d{1,12}(?:[.,]\d{1,6})?$`)
)

// AttrFilter is a filter on one characteristic.
type AttrFilter struct {
	Code   string
	Values []string // f.: option codes or groups values
	Bool   string   // b.: "true", "false" or ""
	Min    string   // min.: a decimal with a dot, "" = no limit
	Max    string
	Unit   string // u.: unit code, "" = the unit of the characteristic

	// Set by resolve from the template of the category.
	attrID    int64
	kind      string
	optionIDs []int64
	factor    string // to_base of the unit the limits are given in; "" = compare value_number
}

// ParseAttrFilters reads f., b., min., max. and u. parameters. Only the form
// is checked here; whether the characteristic is a filter of the category is
// checked by Service.resolve.
func ParseAttrFilters(v url.Values) ([]AttrFilter, error) {
	by := map[string]*AttrFilter{}
	get := func(code string) (*AttrFilter, error) {
		if !filterCode.MatchString(code) {
			return nil, &ValidationError{Field: "filter", Message: "unknown characteristic " + code}
		}
		if f, ok := by[code]; ok {
			return f, nil
		}
		if len(by) == MaxAttrFilters {
			return nil, &ValidationError{Field: "filter", Message: "too many characteristics"}
		}
		by[code] = &AttrFilter{Code: code}
		return by[code], nil
	}
	keys := make([]string, 0, len(v))
	for k := range v {
		keys = append(keys, k)
	}
	slices.Sort(keys)
	for _, k := range keys {
		prefix, code, ok := strings.Cut(k, ".")
		if !ok {
			continue
		}
		val := strings.TrimSpace(v.Get(k))
		switch prefix {
		case "f":
			var values []string
			for _, raw := range v[k] {
				for _, s := range strings.Split(raw, ",") {
					if s = strings.TrimSpace(s); s != "" && !slices.Contains(values, s) {
						values = append(values, s)
					}
				}
			}
			if len(values) == 0 {
				continue
			}
			if len(values) > MaxFilterValues {
				return nil, &ValidationError{Field: "filter", Message: k + ": too many values"}
			}
			f, err := get(code)
			if err != nil {
				return nil, err
			}
			f.Values = values
		case "b":
			if val == "" {
				continue
			}
			if val != "true" && val != "false" {
				return nil, &ValidationError{Field: "filter", Message: k + " must be true or false"}
			}
			f, err := get(code)
			if err != nil {
				return nil, err
			}
			f.Bool = val
		case "min", "max":
			if val == "" {
				continue
			}
			if !filterDecimal.MatchString(val) {
				return nil, &ValidationError{Field: "filter", Message: k + " must be a number"}
			}
			f, err := get(code)
			if err != nil {
				return nil, err
			}
			if prefix == "min" {
				f.Min = strings.ReplaceAll(val, ",", ".")
			} else {
				f.Max = strings.ReplaceAll(val, ",", ".")
			}
		case "u":
			if val == "" {
				continue
			}
			f, err := get(code)
			if err != nil {
				return nil, err
			}
			f.Unit = val
		}
	}
	if len(by) == 0 {
		return nil, nil
	}
	out := make([]AttrFilter, 0, len(by))
	for _, k := range slices.Sorted(maps.Keys(by)) {
		f := by[k]
		if f.Unit != "" && f.Min == "" && f.Max == "" {
			return nil, &ValidationError{Field: "filter", Message: "u." + k + " needs min." + k + " or max." + k}
		}
		out = append(out, *f)
	}
	return out, nil
}

// filterField is a filterable characteristic of the active template version.
type filterField struct {
	ID       int64
	Code     string
	Type     string
	Level    string // primary | secondary
	NameKK   string
	NameRU   string
	UnitCode string
	UnitKK   string
	UnitRU   string
	Quantity string
	ToBase   string // to_base of the unit of the characteristic, "" without a unit
	Options  []facetOptionRow
}

type facetOptionRow struct {
	ID     int64
	Code   string
	NameKK string
	NameRU string
	Active bool
}

// attrCondition is the SQL condition of a resolved filter on card p.
func attrCondition(f AttrFilter, b *queryBuilder) string {
	value := func(cond string) string {
		return "EXISTS (SELECT 1 FROM product_attribute_values v WHERE v.product_id = p.id AND v.attribute_id = " +
			b.arg(f.attrID) + " AND " + cond + ")"
	}
	switch f.kind {
	case FacetOptions:
		return "EXISTS (SELECT 1 FROM product_attribute_options po WHERE po.product_id = p.id AND po.attribute_id = " +
			b.arg(f.attrID) + " AND po.option_id = ANY (" + b.arg(f.optionIDs) + "::bigint[]))"
	case FacetValues:
		return value("v.value = ANY (" + b.arg(f.Values) + "::text[])")
	case FacetBoolean:
		return value("v.value = " + b.arg(f.Bool))
	default: // FacetNumber
		col, limit := "v.value_number", func(x string) string { return b.arg(x) + "::numeric" }
		if f.factor != "" {
			// value_base is in the base unit; the limits are multiplied exactly (NUMERIC).
			col = "v.value_base"
			limit = func(x string) string { return "(" + b.arg(x) + "::numeric * " + b.arg(f.factor) + "::numeric)" }
		}
		var conds []string
		if f.Min != "" {
			conds = append(conds, col+" >= "+limit(f.Min))
		}
		if f.Max != "" {
			conds = append(conds, col+" <= "+limit(f.Max))
		}
		return value(strings.Join(conds, " AND "))
	}
}

// FacetOption is a value of a list with the number of cards that have it.
type FacetOption struct {
	Code     string `json:"code"`
	NameKK   string `json:"name_kk"`
	NameRU   string `json:"name_ru"`
	Count    int    `json:"count"`
	Selected bool   `json:"selected"`
}

// FacetValue is a value of a groups characteristic met among the cards.
type FacetValue struct {
	Value    string `json:"value"`
	Count    int    `json:"count"`
	Selected bool   `json:"selected"`
}

// Facet is the filter of one characteristic. Counts are disjunctive: those of a
// characteristic ignore its own filter and keep all the others, so choosing a
// second value never shows zero for the first (KASPIGOODS).
type Facet struct {
	Code     string        `json:"code"`
	NameKK   string        `json:"name_kk"`
	NameRU   string        `json:"name_ru"`
	Type     string        `json:"type"`
	Kind     string        `json:"kind"`   // options | values | boolean | number
	Level    string        `json:"filter"` // primary | secondary
	UnitCode string        `json:"unit_code,omitempty"`
	UnitKK   string        `json:"unit_kk,omitempty"`
	UnitRU   string        `json:"unit_ru,omitempty"`
	Quantity string        `json:"quantity,omitempty"`
	Options  []FacetOption `json:"options,omitempty"`
	Values   []FacetValue  `json:"values,omitempty"`
	True     *int          `json:"true_count,omitempty"`
	False    *int          `json:"false_count,omitempty"`
	// Min and Max: the smallest and the largest value, in the unit of the
	// characteristic, exact decimal text; null when no card has a value.
	Min *string `json:"min,omitempty"`
	Max *string `json:"max,omitempty"`
	// Count: cards with a value of the characteristic (its own filter ignored).
	Count    int  `json:"count"`
	Selected bool `json:"selected"`
}

// Facets are the characteristic filters of a category for the current query.
type Facets struct {
	Category string `json:"category"`
	// Total: cards matching the whole query, the same as GET /products.
	Total  int     `json:"total"`
	Facets []Facet `json:"facets"`
}
