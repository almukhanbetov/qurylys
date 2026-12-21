// Package templates holds the characteristics templates of leaf categories
// (docs/decisions/catalog-templates.md): the shared dictionary of attributes,
// versioned templates, the check of filled-in values and the import of the
// approved files in data/.
//
// A published version never changes (triggers of migration 00023): an edit is a
// new version, so cards and requests filled in against an old one stay valid.
package templates

// Attribute types.
const (
	TypeText    = "text"
	TypeInteger = "integer"
	TypeNumber  = "number"
	TypeBoolean = "boolean"
	TypeEnum    = "enum"
	TypeGroups  = "groups" // repeated "count × number": cable cores 3×25+1×16
)

type Option struct {
	Code   string `json:"code"`
	NameKK string `json:"name_kk"`
	NameRU string `json:"name_ru"`
}

// Attribute is an entry of the shared dictionary. Min and Max are decimal
// strings, like every quantity in the API.
type Attribute struct {
	Code    string   `json:"code"`
	Type    string   `json:"type"`
	NameKK  string   `json:"name_kk"`
	NameRU  string   `json:"name_ru"`
	UnitKK  string   `json:"unit_kk,omitempty"`
	UnitRU  string   `json:"unit_ru,omitempty"`
	Min     string   `json:"min,omitempty"`
	Max     string   `json:"max,omitempty"`
	Options []Option `json:"options,omitempty"`
}

// Condition shows a field only when a list field of the same template has one
// of the given values. There are no other conditions and no expressions.
type Condition struct {
	Attribute string   `json:"attribute"`
	In        []string `json:"in"`
}

// Usage is how a template uses an attribute.
type Usage struct {
	Required   bool       `json:"required"`
	Filter     string     `json:"filter"` // none, primary, secondary
	Searchable bool       `json:"searchable"`
	Variant    bool       `json:"variant"`
	ShowIf     *Condition `json:"show_if,omitempty"`
}

type Field struct {
	Attribute
	Usage
}

// Template is one version of a template, ready for the form.
type Template struct {
	Code    string   `json:"code"`
	Version int      `json:"version"`
	NameKK  string   `json:"name_kk"`
	NameRU  string   `json:"name_ru"`
	Units   []string `json:"units"`
	// Packages are the kinds of packs an offer may name; the unit stays the base unit.
	Packages []string `json:"packages"`
	// GTINOptional: a product may have no GTIN, with a reason and a moderator's check (T1).
	GTINOptional bool    `json:"gtin_optional"`
	Attributes   []Field `json:"attributes"`
}
