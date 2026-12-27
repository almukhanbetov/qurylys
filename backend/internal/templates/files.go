package templates

import (
	"bytes"
	"crypto/sha256"
	"embed"
	"encoding/hex"
	"encoding/json"
	"fmt"
	"io"
	"io/fs"
	"regexp"
	"slices"
	"strings"
	"unicode/utf8"

	"github.com/qurylys/qurylys/backend/internal/products"
)

//go:embed data/*.json data/bases/*.json
var embedded embed.FS

// Files are the templates built into the binaries.
func Files() fs.FS {
	sub, err := fs.Sub(embedded, "data")
	if err != nil {
		panic(err) // the directory is embedded at build time
	}
	return sub
}

const (
	dictionaryFile = "attributes.json"
	unitsFile      = "units.json"  // measure_units of migration 00026, the same rows
	mergesFile     = "merges.json" // old code → code of schema 2 (Catalog 2.0)
	basesDir       = "bases"       // base sets a template includes
	schema         = 2

	StatusDraft    = "draft"    // names and options wait for the customer
	StatusApproved = "approved" // may be loaded to production
)

var (
	attributeCode = regexp.MustCompile(`^[a-z][a-z0-9_]{1,59}$`)
	optionCode    = regexp.MustCompile(`^[a-z0-9][a-z0-9_]{0,59}$`)
	templateCode  = regexp.MustCompile(`^[a-z][a-z0-9-]{1,79}$`)
	unitCode      = regexp.MustCompile(`^[a-z][a-z0-9_]{0,19}$`) // measure_units_code_valid
	quantityCode  = regexp.MustCompile(`^[a-z][a-z_]{0,39}$`)
	filters       = []string{"none", "primary", "secondary"}
	// attribute_template_versions_packages and offers_pack_kind_valid (00024).
	packages = []string{"coil", "reel", "box", "balloon", "bucket", "canister", "pallet", "bag"}
)

type dictionary struct {
	Schema     int             `json:"schema"`
	Attributes []fileAttribute `json:"attributes"`
}

// fileAttribute is an attribute as written: the unit by its code.
type fileAttribute struct {
	Code   string `json:"code"`
	Type   string `json:"type"`
	NameKK string `json:"name_kk"`
	NameRU string `json:"name_ru"`
	Unit   string `json:"unit,omitempty"`
	Min    string `json:"min,omitempty"`
	Max    string `json:"max,omitempty"`
	// MaxLength limits a text value (1…200); none: 200.
	MaxLength int      `json:"max_length,omitempty"`
	Options   []Option `json:"options,omitempty"`
}

type unitsFileContent struct {
	Schema int    `json:"schema"`
	Units  []Unit `json:"units"`
}

type mergesFileContent struct {
	Schema  int    `json:"schema"`
	Note    string `json:"note"`
	Renamed []struct {
		From string `json:"from"`
		To   string `json:"to"`
	} `json:"renamed"`
}

// fileBase is a base set: fields that templates of the categories under
// Category include as a whole, changing only their flags and PDF wording.
type fileBase struct {
	Schema     int         `json:"schema"`
	Code       string      `json:"code"`
	Category   string      `json:"category"` // slug of a category above the templates
	NameKK     string      `json:"name_kk"`
	NameRU     string      `json:"name_ru"`
	Attributes []fileField `json:"attributes"`
}

// override is what an include may change in a field of the base set.
type override struct {
	Required   *bool     `json:"required,omitempty"`
	Filter     *string   `json:"filter,omitempty"`
	Searchable *bool     `json:"searchable,omitempty"`
	Variant    *bool     `json:"variant,omitempty"`
	Source     *string   `json:"source,omitempty"`
	SourceAlso *[]string `json:"source_also,omitempty"`
	Proposal   *string   `json:"proposal,omitempty"`
	Decision   *string   `json:"decision,omitempty"`
}

// fileEntry is a field of a template or the include of a base set.
type fileEntry struct {
	fileField
	Include  string              `json:"include,omitempty"`
	Override map[string]override `json:"override,omitempty"`
	Exclude  []string            `json:"exclude,omitempty"`
}

type fileField struct {
	Attribute string `json:"attribute"`
	Usage
	Source     string   `json:"source"`                // the wording of the specification PDF
	SourceAlso []string `json:"source_also,omitempty"` // further PDF fields the attribute covers
	Proposal   string   `json:"proposal,omitempty"`    // what goes beyond the PDF, for the customer
	Decision   string   `json:"decision,omitempty"`    // what the customer has decided
}

type fileTemplate struct {
	Schema     int      `json:"schema"`
	Code       string   `json:"code"`
	PDFNo      int      `json:"pdf_no"`
	Status     string   `json:"status"`
	NameKK     string   `json:"name_kk"`
	NameRU     string   `json:"name_ru"`
	Categories []string `json:"categories"` // slugs of leaf categories
	Units      []string `json:"units"`
	Packages   []string `json:"packages,omitempty"`
	// GTINOptional: products of the category may have no GTIN (T1).
	GTINOptional bool        `json:"gtin_optional,omitempty"`
	Entries      []fileEntry `json:"attributes"`
	// Attributes are the entries with the base sets expanded: what the import writes.
	Attributes []fileField `json:"-"`
	Bases      []string    `json:"-"` // codes of the included base sets
	Omitted    []struct {
		Source string `json:"source"`
		Reason string `json:"reason"`
	} `json:"omitted,omitempty"` // PDF fields left out on purpose
	Questions []string `json:"questions,omitempty"`
}

// Set is the parsed content of the files.
type Set struct {
	SHA256     string
	attributes []Attribute
	templates  []fileTemplate
	units      []Unit
	bases      map[string]fileBase
	renamed    map[string]string
}

// Units are the units of the files, as measure_units holds them.
func (s *Set) Units() []Unit { return s.units }

// TemplateFile is a template of the files with its base sets expanded.
type TemplateFile = fileTemplate

// Templates and Attributes are the parsed files, for checks and reports.
func (s *Set) Templates() []TemplateFile { return s.templates }
func (s *Set) Attributes() []Attribute   { return s.attributes }

func (s *Set) attribute(code string) (Attribute, bool) {
	i := slices.IndexFunc(s.attributes, func(a Attribute) bool { return a.Code == code })
	if i < 0 {
		return Attribute{}, false
	}
	return s.attributes[i], true
}

func decode(b []byte, dst any) error {
	dec := json.NewDecoder(bytes.NewReader(b))
	dec.DisallowUnknownFields()
	if err := dec.Decode(dst); err != nil {
		return err
	}
	if dec.Decode(&struct{}{}) != io.EOF {
		return fmt.Errorf("data after the end of the JSON object")
	}
	return nil
}

// Parse reads the dictionary, the units, the base sets and every template and
// checks them without a database. Any problem makes the whole set unusable.
func Parse(fsys fs.FS) (*Set, []string, error) {
	names, err := fs.Glob(fsys, "*.json") // sorted
	if err != nil {
		return nil, nil, err
	}
	baseNames, err := fs.Glob(fsys, basesDir+"/*.json")
	if err != nil {
		return nil, nil, err
	}
	set, sum := &Set{bases: map[string]fileBase{}, renamed: map[string]string{}}, sha256.New()
	var problems []string
	bad := func(where, format string, args ...any) {
		problems = append(problems, where+": "+fmt.Sprintf(format, args...))
	}
	found := map[string]bool{}
	var raw []fileAttribute
	for _, name := range append(names, baseNames...) {
		b, err := fs.ReadFile(fsys, name)
		if err != nil {
			return nil, nil, err
		}
		fmt.Fprintf(sum, "%s %d\n", name, len(b))
		sum.Write(b)
		var version int
		switch name {
		case dictionaryFile:
			var d dictionary
			if err := decode(b, &d); err != nil {
				bad(name, "%v", err)
			}
			raw, version = d.Attributes, d.Schema
		case unitsFile:
			var u unitsFileContent
			if err := decode(b, &u); err != nil {
				bad(name, "%v", err)
			}
			set.units, version = u.Units, u.Schema
		case mergesFile:
			var m mergesFileContent
			if err := decode(b, &m); err != nil {
				bad(name, "%v", err)
			}
			for _, r := range m.Renamed {
				if set.renamed[r.From] != "" || r.From == r.To {
					bad(name, "%s is repeated or renamed to itself", r.From)
				}
				set.renamed[r.From] = r.To
			}
			version = m.Schema
		default:
			if strings.HasPrefix(name, basesDir+"/") {
				var base fileBase
				if err := decode(b, &base); err != nil {
					bad(name, "%v", err)
					continue
				}
				if _, twice := set.bases[base.Code]; twice {
					bad(name, "base set %s is repeated", base.Code)
				}
				set.bases[base.Code], version = base, base.Schema
				break
			}
			var t fileTemplate
			if err := decode(b, &t); err != nil {
				bad(name, "%v", err)
				continue
			}
			set.templates, version = append(set.templates, t), t.Schema
		}
		found[name] = true
		if version != schema {
			bad(name, "schema %d is not supported", version)
		}
	}
	for _, name := range []string{dictionaryFile, unitsFile, mergesFile} {
		if !found[name] {
			bad(name, "not found")
		}
	}
	set.SHA256 = hex.EncodeToString(sum.Sum(nil))
	set.checkUnits(bad)
	set.attributes = set.resolveUnits(raw, bad)
	set.checkDictionary(bad)
	set.checkBases(bad)
	set.expand(bad)
	set.checkTemplates(bad)
	set.checkMerges(bad)
	return set, problems, nil
}

func (s *Set) unit(code string) (Unit, bool) {
	i := slices.IndexFunc(s.units, func(u Unit) bool { return u.Code == code })
	if i < 0 {
		return Unit{}, false
	}
	return s.units[i], true
}

func (s *Set) checkUnits(bad report) {
	bases, symbols := map[string]string{}, map[string]bool{}
	for i, u := range s.units {
		w := "unit " + u.Code
		if !unitCode.MatchString(u.Code) || slices.ContainsFunc(s.units[:i], func(x Unit) bool { return x.Code == u.Code }) {
			bad(w, "the code must match %s and be unique", unitCode)
		}
		if !quantityCode.MatchString(u.Quantity) {
			bad(w, "the quantity must match %s", quantityCode)
		}
		if u.SymbolKK == "" || u.SymbolRU == "" || symbols[u.SymbolRU] {
			bad(w, "symbols are required, the Russian one is unique")
		}
		symbols[u.SymbolRU] = true
		v, ok := decimal(u.ToBase)
		if !ok || v == "0" || strings.HasPrefix(v, "-") {
			bad(w, "to_base must be a positive number")
		}
		if u.Base {
			if v != "1" || bases[u.Quantity] != "" {
				bad(w, "the base unit of %s has to_base 1 and is the only one", u.Quantity)
			}
			bases[u.Quantity] = u.Code
		}
	}
	for _, u := range s.units {
		if bases[u.Quantity] == "" {
			bad("unit "+u.Code, "quantity %s has no base unit", u.Quantity)
		}
	}
}

// resolveUnits gives every attribute the symbols of its unit.
func (s *Set) resolveUnits(raw []fileAttribute, bad report) []Attribute {
	out := make([]Attribute, 0, len(raw))
	for _, f := range raw {
		a := Attribute{Code: f.Code, Type: f.Type, NameKK: f.NameKK, NameRU: f.NameRU, Min: f.Min, Max: f.Max, Options: f.Options, UnitCode: f.Unit, MaxLength: f.MaxLength}
		if f.Unit != "" {
			if u, ok := s.unit(f.Unit); ok {
				a.UnitKK, a.UnitRU, a.Quantity = u.SymbolKK, u.SymbolRU, u.Quantity
			} else {
				bad("attribute "+f.Code, "unit %q is not in %s", f.Unit, unitsFile)
			}
		}
		out = append(out, a)
	}
	return out
}

// checkBases checks the base sets on their own; expand checks their use.
func (s *Set) checkBases(bad report) {
	for _, b := range s.bases {
		w := "base " + b.Code
		if !templateCode.MatchString(b.Code) || !templateCode.MatchString(b.Category) {
			bad(w, "the code and the category must match %s", templateCode)
		}
		checkNames(bad, w, b.NameKK, b.NameRU)
		if len(b.Attributes) == 0 {
			bad(w, "no attributes")
		}
	}
}

// expand unrolls the includes of every template. The result does not depend on
// the order of files: a base set is looked up by its code.
func (s *Set) expand(bad report) {
	used := map[string]bool{}
	for i := range s.templates {
		t := &s.templates[i]
		t.Attributes, t.Bases = nil, nil
		for _, e := range t.Entries {
			if e.Include == "" {
				if e.Override != nil || e.Exclude != nil {
					bad("template "+t.Code, "override and exclude belong to an include")
				}
				t.Attributes = append(t.Attributes, e.fileField)
				continue
			}
			w := "template " + t.Code + ", include " + e.Include
			b, ok := s.bases[e.Include]
			if !ok || e.fileField.Attribute != "" || e.fileField.Source != "" || e.fileField.ShowIf != nil || e.fileField.Usage != (Usage{}) ||
				e.fileField.SourceAlso != nil || e.fileField.Proposal+e.fileField.Decision != "" {
				bad(w, "an include names a base set of %s/ and nothing else of a field", basesDir)
				continue
			}
			if slices.Contains(t.Bases, b.Code) {
				bad(w, "repeated")
			}
			t.Bases, used[b.Code] = append(t.Bases, b.Code), true
			in := func(code string) bool {
				return slices.ContainsFunc(b.Attributes, func(f fileField) bool { return f.Attribute == code })
			}
			for code := range e.Override {
				if !in(code) || slices.Contains(e.Exclude, code) {
					bad(w, "override of %s: not a field of the set, or excluded", code)
				}
			}
			for _, code := range e.Exclude {
				if !in(code) {
					bad(w, "exclude of %s: not a field of the set", code)
				}
			}
			for _, f := range b.Attributes {
				if slices.Contains(e.Exclude, f.Attribute) {
					continue
				}
				if o, ok := e.Override[f.Attribute]; ok {
					f = o.apply(f)
				}
				t.Attributes = append(t.Attributes, f)
			}
		}
	}
	for code := range s.bases {
		if !used[code] {
			bad("base "+code, "no template includes it")
		}
	}
}

func (o override) apply(f fileField) fileField {
	set := func(dst *bool, v *bool) {
		if v != nil {
			*dst = *v
		}
	}
	set(&f.Required, o.Required)
	set(&f.Searchable, o.Searchable)
	set(&f.Variant, o.Variant)
	for _, p := range []struct{ dst, v *string }{{&f.Filter, o.Filter}, {&f.Source, o.Source}, {&f.Proposal, o.Proposal}, {&f.Decision, o.Decision}} {
		if p.v != nil {
			*p.dst = *p.v
		}
	}
	if o.SourceAlso != nil {
		f.SourceAlso = *o.SourceAlso
	}
	return f
}

// checkMerges: a merged code is gone from the files, its new code is there.
func (s *Set) checkMerges(bad report) {
	for from, to := range s.renamed {
		if _, ok := s.attribute(from); ok {
			bad(mergesFile, "%s is merged into %s but still in %s", from, to, dictionaryFile)
		}
		if _, ok := s.attribute(to); !ok {
			bad(mergesFile, "%s is merged into %s, which is not in %s", from, to, dictionaryFile)
		}
		if s.renamed[to] != "" {
			bad(mergesFile, "%s is renamed again", to)
		}
	}
}

type report func(where, format string, args ...any)

func checkNames(bad report, where, kk, ru string) {
	for i, s := range []string{kk, ru} {
		lang := []string{"name_kk", "name_ru"}[i]
		if s == "" || s != strings.TrimSpace(s) || utf8.RuneCountInString(s) > 120 {
			bad(where, "%s is required, up to 120 characters, without outer spaces", lang)
		}
	}
}

func (s *Set) checkDictionary(bad report) {
	seen := map[string]bool{}
	for i := range s.attributes {
		a := &s.attributes[i]
		w := "attribute " + a.Code
		if !attributeCode.MatchString(a.Code) {
			bad(w, "the code must match %s", attributeCode)
		}
		if seen[a.Code] {
			bad(w, "repeated")
		}
		seen[a.Code] = true
		checkNames(bad, w, a.NameKK, a.NameRU)
		k, known := kinds[a.Type]
		if !known {
			bad(w, "unknown type %q", a.Type)
		}
		if !k.Unit && a.UnitCode+a.Min+a.Max != "" {
			bad(w, "units and limits are for numbers only")
		}
		if a.MaxLength != 0 && (a.Type != TypeText || a.MaxLength < 1 || a.MaxLength > maxText) {
			bad(w, "max_length is for text only, 1…%d", maxText)
		}
		ok := true
		for _, limit := range []*string{&a.Min, &a.Max} {
			if *limit == "" {
				continue
			}
			v, valid := decimal(*limit)
			if !valid {
				bad(w, "limit %q is not a number", *limit)
				ok = false
				continue
			}
			*limit = v
		}
		if ok && a.Min != "" && a.Max != "" && less(a.Max, a.Min) {
			bad(w, "min is greater than max")
		}
		if k.Options != (len(a.Options) > 0) {
			bad(w, "a list, and only a list, has options")
		}
		codes, labels := map[string]bool{}, map[string]bool{}
		for _, o := range a.Options {
			if !optionCode.MatchString(o.Code) {
				bad(w, "option %q: the code must match %s", o.Code, optionCode)
			}
			checkNames(bad, w+", option "+o.Code, o.NameKK, o.NameRU)
			if codes[o.Code] || labels["kk"+o.NameKK] || labels["ru"+o.NameRU] {
				bad(w, "option %q: the code or a name is repeated", o.Code)
			}
			codes[o.Code], labels["kk"+o.NameKK], labels["ru"+o.NameRU] = true, true, true
		}
	}
}

func (s *Set) checkTemplates(bad report) {
	codes, categories, used := map[string]bool{}, map[string]string{}, map[string]bool{}
	for _, t := range s.templates {
		w := "template " + t.Code
		if !templateCode.MatchString(t.Code) {
			bad(w, "the code must match %s", templateCode)
		}
		if codes[t.Code] {
			bad(w, "repeated")
		}
		codes[t.Code] = true
		checkNames(bad, w, t.NameKK, t.NameRU)
		if t.Status != StatusDraft && t.Status != StatusApproved {
			bad(w, "status must be draft or approved")
		}
		if len(t.Categories) == 0 {
			bad(w, "no categories")
		}
		for _, slug := range t.Categories {
			if other := categories[slug]; other != "" {
				bad(w, "category %s already has template %s", slug, other)
			}
			categories[slug] = t.Code
		}
		if len(t.Units) == 0 {
			bad(w, "no units")
		}
		for i, u := range t.Units {
			if !slices.Contains(products.Units, u) || slices.Contains(t.Units[:i], u) {
				bad(w, "unit %q is unknown or repeated", u)
			}
		}
		for i, p := range t.Packages {
			if !slices.Contains(packages, p) || slices.Contains(t.Packages[:i], p) {
				bad(w, "package %q is unknown or repeated", p)
			}
		}
		if len(t.Attributes) == 0 {
			bad(w, "no attributes")
		}
		earlier := map[string]Attribute{}
		for _, f := range t.Attributes {
			fw := w + ", attribute " + f.Attribute
			a, ok := s.attribute(f.Attribute)
			if !ok {
				bad(fw, "not in %s", dictionaryFile)
			}
			if _, twice := earlier[f.Attribute]; twice {
				bad(fw, "repeated")
			}
			if !slices.Contains(filters, f.Filter) {
				bad(fw, "filter must be none, primary or secondary")
			}
			if !kinds[a.Type].Filter && f.Filter != "none" {
				bad(fw, "%s cannot be a filter", a.Type)
			}
			if !kinds[a.Type].Variant && f.Variant {
				bad(fw, "%s cannot be a variant: a product has one value of a variant", a.Type)
			}
			if f.Source == "" {
				bad(fw, "source is required")
			}
			if c := f.ShowIf; c != nil {
				by, ok := earlier[c.Attribute]
				if !ok || !kinds[by.Type].Condition || len(c.In) == 0 {
					bad(fw, "show_if must name an earlier list attribute (one value) of the template and its options")
				}
				for i, v := range c.In {
					if !slices.ContainsFunc(by.Options, func(o Option) bool { return o.Code == v }) || slices.Contains(c.In[:i], v) {
						bad(fw, "show_if: option %q is unknown or repeated", v)
					}
				}
			}
			earlier[f.Attribute], used[f.Attribute] = a, true
		}
	}
	for _, a := range s.attributes {
		if !used[a.Code] {
			bad("attribute "+a.Code, "no template uses it")
		}
	}
}

// BaseCategory is the category slug of a base set: templates that include the
// set belong to categories under it.
func (s *Set) BaseCategory(code string) string { return s.bases[code].Category }
