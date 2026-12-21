package templates

import (
	"fmt"
	"math/big"
	"regexp"
	"slices"
	"strconv"
	"strings"
	"unicode/utf8"
)

const maxText = 200

// Reasons of a FieldError.
const (
	ReasonUnknown       = "unknown_attribute"
	ReasonRequired      = "required"
	ReasonNotApplicable = "not_applicable" // the condition of the field is not met
	ReasonNotNumber     = "not_a_number"
	ReasonNotInteger    = "not_an_integer"
	ReasonRange         = "out_of_range"
	ReasonNotBoolean    = "not_a_boolean"
	ReasonOption        = "unknown_option"
	ReasonText          = "invalid_text"
	ReasonGroups        = "invalid_groups"
)

type FieldError struct {
	Code   string `json:"code"`
	Reason string `json:"reason"`
}

// Check validates filled-in values (attribute code → value as text) against a
// template and returns them in canonical form: "12,50" becomes "12.5", empty
// values are dropped. Errors come in the order of the form, unknown codes last.
// The server always runs it; the template in the browser is only a hint.
func Check(t Template, values map[string]string) (map[string]string, []FieldError) {
	clean := map[string]string{}
	var errs []FieldError
	known := map[string]bool{}
	for _, f := range t.Attributes {
		known[f.Code] = true
		v := strings.TrimSpace(values[f.Code])
		// The controlling field always stands earlier in the template.
		visible := f.ShowIf == nil || slices.Contains(f.ShowIf.In, clean[f.ShowIf.Attribute])
		reason := ""
		switch {
		case v == "" && visible && f.Required:
			reason = ReasonRequired
		case v == "":
			continue
		case !visible:
			reason = ReasonNotApplicable
		default:
			v, reason = f.normalize(v)
		}
		if reason != "" {
			errs = append(errs, FieldError{f.Code, reason})
			continue
		}
		clean[f.Code] = v
	}
	var unknown []string
	for code := range values {
		if !known[code] {
			unknown = append(unknown, code)
		}
	}
	slices.Sort(unknown)
	for _, code := range unknown {
		errs = append(errs, FieldError{code, ReasonUnknown})
	}
	return clean, errs
}

func (a Attribute) normalize(v string) (value, reason string) {
	switch a.Type {
	case TypeInteger, TypeNumber:
		n, ok := decimal(v)
		if !ok {
			return "", ReasonNotNumber
		}
		if a.Type == TypeInteger && strings.Contains(n, ".") {
			return "", ReasonNotInteger
		}
		if a.Min != "" && less(n, a.Min) || a.Max != "" && less(a.Max, n) {
			return "", ReasonRange
		}
		return n, ""
	case TypeGroups:
		groups, ok := ParseGroups(v)
		if !ok {
			return "", ReasonGroups
		}
		for _, g := range groups {
			if a.Min != "" && less(g.Value, a.Min) || a.Max != "" && less(a.Max, g.Value) {
				return "", ReasonRange
			}
		}
		return FormatGroups(groups), ""
	case TypeBoolean:
		if v != "true" && v != "false" {
			return "", ReasonNotBoolean
		}
	case TypeEnum:
		if !slices.ContainsFunc(a.Options, func(o Option) bool { return o.Code == v }) {
			return "", ReasonOption
		}
	default:
		if !utf8.ValidString(v) || utf8.RuneCountInString(v) > maxText || strings.ContainsFunc(v, func(r rune) bool { return r < ' ' || r == 0x7f }) {
			return "", ReasonText
		}
	}
	return v, ""
}

var decimalRE = regexp.MustCompile(`^(-?)0*([0-9]{1,12})(?:[.,]([0-9]{1,6}))?$`)

// decimal gives the canonical text of a number: no floats on the way.
func decimal(s string) (string, bool) {
	m := decimalRE.FindStringSubmatch(s)
	if m == nil {
		return "", false
	}
	out := m[2]
	if f := strings.TrimRight(m[3], "0"); f != "" {
		out += "." + f
	}
	if out != "0" {
		out = m[1] + out
	}
	return out, true
}

// less compares canonical decimals.
func less(a, b string) bool {
	x, _ := new(big.Rat).SetString(a)
	y, _ := new(big.Rat).SetString(b)
	return x.Cmp(y) < 0
}

// Group is one part of a groups value: 3×25 is three cores of 25 mm².
type Group struct {
	Count int    `json:"count"`
	Value string `json:"value"`
}

const (
	maxGroups     = 10
	maxGroupCount = 10000
)

// People type the sign as ×, * or the letter x, Latin or Cyrillic.
var groupRE = regexp.MustCompile(`^([0-9]{1,5})\s*[×xXхХ*]\s*([0-9.,]+)$`)

// ParseGroups reads "3x25 + 1х16". The order is kept: the main cores come
// first. A repeated number is refused (3×25+1×25 is 4×25), so equal cables have
// equal values.
func ParseGroups(s string) ([]Group, bool) {
	var out []Group
	for _, part := range strings.Split(s, "+") {
		m := groupRE.FindStringSubmatch(strings.TrimSpace(part))
		if m == nil || len(out) == maxGroups {
			return nil, false
		}
		n, _ := strconv.Atoi(m[1])
		v, ok := decimal(m[2])
		if !ok || v == "0" || n < 1 || n > maxGroupCount ||
			slices.ContainsFunc(out, func(g Group) bool { return g.Value == v }) {
			return nil, false
		}
		out = append(out, Group{n, v})
	}
	return out, true
}

// FormatGroups is the canonical text: "3×25+1×16".
func FormatGroups(groups []Group) string {
	parts := make([]string, len(groups))
	for i, g := range groups {
		parts[i] = fmt.Sprintf("%d×%s", g.Count, g.Value)
	}
	return strings.Join(parts, "+")
}
