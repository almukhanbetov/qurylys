package templates

import (
	"slices"
	"strings"
	"unicode/utf8"
)

// Kind is what a type of attribute allows (Catalog 2.0, README section 10). A
// new type is one entry here, one value in the CHECK attributes_type_valid and
// a widget in the clients; storage stays the canonical text in value plus the
// derived columns.
type Kind struct {
	// Normalize gives the canonical text of a value or the reason it is refused.
	Normalize func(a Attribute, v string) (value, reason string)
	Unit      bool // a unit and limits are allowed
	Number    bool // the value is one number: value_number and value_base are written
	Options   bool // has options; the chosen ones are rows of product_attribute_options
	Filter    bool // may be a filter of the catalogue
	Variant   bool // may tell variants of a product apart: one value per product
	Condition bool // may control show_if of another field: one value per product
	// Feature is what a mobile app must announce in FeaturesHeader to be given a
	// template with this type; empty: every version of the app knows it.
	Feature string
}

// FeaturesHeader lists what the mobile app can fill in, comma-separated.
const FeaturesHeader = "X-Qurylys-Features"

var kinds = map[string]Kind{
	TypeText:      {Normalize: text, Variant: true}, // never a filter: free text
	TypeInteger:   {Normalize: number, Unit: true, Number: true, Filter: true, Variant: true},
	TypeNumber:    {Normalize: number, Unit: true, Number: true, Filter: true, Variant: true},
	TypeGroups:    {Normalize: groups, Unit: true, Filter: true, Variant: true},
	TypeBoolean:   {Normalize: boolean, Filter: true, Variant: true},
	TypeEnum:      {Normalize: option, Options: true, Filter: true, Variant: true, Condition: true},
	TypeMultiEnum: {Normalize: options, Options: true, Filter: true, Feature: "multi_enum"},
}

// Types are the attribute types, sorted; attributes_type_valid has the same.
func Types() []string {
	out := make([]string, 0, len(kinds))
	for t := range kinds {
		out = append(out, t)
	}
	slices.Sort(out)
	return out
}

// FilterTypes are the types that can be a catalogue filter (products.FilterKinds has the same).
func FilterTypes() []string { return typesWhere(func(k Kind) bool { return k.Filter }) }

// typesWhere are the types with a property, for queries ($n arrays, never text).
func typesWhere(f func(Kind) bool) []string {
	var out []string
	for _, t := range Types() {
		if f(kinds[t]) {
			out = append(out, t)
		}
	}
	return out
}

// TextLimit is the most characters of a text value.
func (a Attribute) TextLimit() int {
	if a.MaxLength > 0 {
		return a.MaxLength
	}
	return maxText
}

func text(a Attribute, v string) (string, string) {
	if !utf8.ValidString(v) || utf8.RuneCountInString(v) > a.TextLimit() || strings.ContainsFunc(v, func(r rune) bool { return r < ' ' || r == 0x7f }) {
		return "", ReasonText
	}
	return v, ""
}

func number(a Attribute, v string) (string, string) {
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
}

func groups(a Attribute, v string) (string, string) {
	gs, ok := ParseGroups(v)
	if !ok {
		return "", ReasonGroups
	}
	for _, g := range gs {
		if a.Min != "" && less(g.Value, a.Min) || a.Max != "" && less(a.Max, g.Value) {
			return "", ReasonRange
		}
	}
	return FormatGroups(gs), ""
}

func boolean(_ Attribute, v string) (string, string) {
	if v != "true" && v != "false" {
		return "", ReasonNotBoolean
	}
	return v, ""
}

func option(a Attribute, v string) (string, string) {
	if !slices.ContainsFunc(a.Options, func(o Option) bool { return o.Code == v }) {
		return "", ReasonOption
	}
	return v, ""
}

// options gives the canonical value of a list of several values: known option
// codes, each once, in the order of the options ("b, a,a" → "a,b"). An empty
// part is refused as an unknown option: the clients know that reason.
func options(a Attribute, v string) (string, string) {
	chosen := map[string]bool{}
	for _, code := range strings.Split(v, ",") {
		if _, reason := option(a, strings.TrimSpace(code)); reason != "" {
			return "", reason
		}
		chosen[strings.TrimSpace(code)] = true
	}
	var out []string
	for _, o := range a.Options {
		if chosen[o.Code] {
			out = append(out, o.Code)
		}
	}
	return strings.Join(out, ","), ""
}

// Missing names the first feature a client lacks for the template, "" when it
// can fill it in. Only the mobile app is asked: the web pages come with the API.
func (t *Template) Missing(userAgent, features string) string {
	if t == nil || !strings.HasPrefix(userAgent, "QURYLYS-Mobile/") {
		return ""
	}
	has := map[string]bool{}
	for _, f := range strings.Split(features, ",") {
		has[strings.TrimSpace(f)] = true
	}
	for _, f := range t.Attributes {
		if need := kinds[f.Type].Feature; need != "" && !has[need] {
			return need
		}
	}
	return ""
}
