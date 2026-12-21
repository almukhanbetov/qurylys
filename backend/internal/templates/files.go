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

//go:embed data/*.json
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
	schema         = 1

	StatusDraft    = "draft"    // names and options wait for the customer
	StatusApproved = "approved" // may be loaded to production
)

var (
	attributeCode = regexp.MustCompile(`^[a-z][a-z0-9_]{1,59}$`)
	optionCode    = regexp.MustCompile(`^[a-z0-9][a-z0-9_]{0,59}$`)
	templateCode  = regexp.MustCompile(`^[a-z][a-z0-9-]{1,79}$`)
	filters       = []string{"none", "primary", "secondary"}
	// attribute_template_versions_packages and offers_pack_kind_valid (00024).
	packages = []string{"coil", "reel", "box", "balloon", "bucket", "canister", "pallet", "bag"}
)

type dictionary struct {
	Schema     int         `json:"schema"`
	Attributes []Attribute `json:"attributes"`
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
	Attributes   []fileField `json:"attributes"`
	Omitted      []struct {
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
}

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

// Parse reads the dictionary and every template and checks them without a
// database. Any problem makes the whole set unusable.
func Parse(fsys fs.FS) (*Set, []string, error) {
	names, err := fs.Glob(fsys, "*.json") // sorted
	if err != nil {
		return nil, nil, err
	}
	set, sum := &Set{}, sha256.New()
	var problems []string
	bad := func(where, format string, args ...any) {
		problems = append(problems, where+": "+fmt.Sprintf(format, args...))
	}
	found := false
	for _, name := range names {
		b, err := fs.ReadFile(fsys, name)
		if err != nil {
			return nil, nil, err
		}
		fmt.Fprintf(sum, "%s %d\n", name, len(b))
		sum.Write(b)
		if name == dictionaryFile {
			found = true
			var d dictionary
			if err := decode(b, &d); err != nil {
				bad(name, "%v", err)
			} else if d.Schema != schema {
				bad(name, "schema %d is not supported", d.Schema)
			}
			set.attributes = d.Attributes
			continue
		}
		var t fileTemplate
		if err := decode(b, &t); err != nil {
			bad(name, "%v", err)
			continue
		}
		if t.Schema != schema {
			bad(name, "schema %d is not supported", t.Schema)
		}
		set.templates = append(set.templates, t)
	}
	if !found {
		bad(dictionaryFile, "not found")
	}
	set.SHA256 = hex.EncodeToString(sum.Sum(nil))
	set.checkDictionary(bad)
	set.checkTemplates(bad)
	return set, problems, nil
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
		numeric := a.Type == TypeInteger || a.Type == TypeNumber || a.Type == TypeGroups
		if !numeric && a.Type != TypeText && a.Type != TypeBoolean && a.Type != TypeEnum {
			bad(w, "unknown type %q", a.Type)
		}
		if (a.UnitKK == "") != (a.UnitRU == "") || !numeric && a.UnitRU+a.Min+a.Max != "" {
			bad(w, "a unit needs both languages; units and limits are for numbers only")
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
		if (a.Type == TypeEnum) != (len(a.Options) > 0) {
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
			if a.Type == TypeText && f.Filter != "none" {
				bad(fw, "free text cannot be a filter")
			}
			if f.Source == "" {
				bad(fw, "source is required")
			}
			if c := f.ShowIf; c != nil {
				by, ok := earlier[c.Attribute]
				if !ok || by.Type != TypeEnum || len(c.In) == 0 {
					bad(fw, "show_if must name an earlier list attribute of the template and its options")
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
