package templates

import (
	"context"
	"database/sql/driver"
	"encoding/json"
	"fmt"
	"net/http"
	"slices"
	"strings"
	"unicode/utf8"

	"github.com/qurylys/qurylys/backend/internal/database"
	"github.com/qurylys/qurylys/backend/internal/httpx"
)

var (
	errCategory     = httpx.Invalid("category", "unknown category")
	errNotLeaf      = httpx.NewError(http.StatusBadRequest, "category_not_leaf", "Choose a category without subcategories")
	errUnit         = httpx.NewError(http.StatusBadRequest, "unit_not_allowed", "The unit is not used in this category")
	errGTINRequired = httpx.NewError(http.StatusBadRequest, "gtin_required", "A product of this category needs a GTIN")
)

// Values are characteristics as they travel in the API and in a request:
// attribute code → text.
type Values map[string]string

func (v Values) Value() (driver.Value, error) {
	if v == nil {
		return "{}", nil
	}
	b, err := json.Marshal(map[string]string(v))
	return string(b), err
}

func (v *Values) Scan(src any) error {
	switch x := src.(type) {
	case []byte:
		return json.Unmarshal(x, (*map[string]string)(v))
	case string:
		return json.Unmarshal([]byte(x), (*map[string]string)(v))
	}
	return fmt.Errorf("characteristics: unexpected %T", src)
}

const maxValues = 100

// Trim drops empty values and refuses what no form can send. A draft may still
// be incomplete or wrong; CheckProduct decides on submission.
func (v Values) Trim() (Values, error) {
	if v == nil {
		return nil, nil
	}
	out := Values{}
	for code, s := range v {
		s = strings.TrimSpace(s)
		if len(v) > maxValues || !attributeCode.MatchString(code) || !utf8.ValidString(s) || utf8.RuneCountInString(s) > 500 || strings.Contains(s, "\x00") {
			return nil, httpx.Invalid("characteristics", "unknown code or a value that is too long")
		}
		if s != "" {
			out[code] = s
		}
	}
	return out, nil
}

// Product is a card or a request as the template sees it.
type Product struct {
	CategoryID int64
	Unit       string
	Values     Values
	NoGTIN     bool
}

// Checked is a product that fits its category. Version is nil when the
// category has no template yet: such a product has no characteristics.
type Checked struct {
	Version *int64
	Values  Values
	tmpl    *Template
}

// CheckProduct applies the published template of the category: a leaf category,
// one of its units, a GTIN unless the category allows none, and valid
// characteristics. The browser's checks are only a convenience.
func CheckProduct(ctx context.Context, q database.Querier, p Product) (*Checked, error) {
	c, err := forCategory(ctx, q, p.CategoryID)
	switch {
	case err != nil:
		return nil, err
	case !c.found:
		return nil, errCategory
	case !c.leaf:
		return nil, errNotLeaf
	case p.NoGTIN && (c.template == nil || !c.template.GTINOptional):
		return nil, errGTINRequired
	}
	t := Template{}
	out := &Checked{}
	if c.template != nil {
		t = *c.template
		if !slices.Contains(t.Units, p.Unit) {
			return nil, errUnit
		}
		out.Version, out.tmpl = &c.versionID, c.template
	}
	values, wrong := Check(t, p.Values)
	if len(wrong) > 0 {
		e := httpx.NewError(http.StatusBadRequest, "invalid_characteristics", "Some characteristics are missing or wrong")
		e.Fields = wrong
		return nil, e
	}
	out.Values = values
	return out, nil
}

// CheckUnit is for a card whose characteristics stay as they are.
func CheckUnit(ctx context.Context, q database.Querier, categoryID int64, unit string) error {
	c, err := forCategory(ctx, q, categoryID)
	if err == nil && c.template != nil && !slices.Contains(c.template.Units, unit) {
		return errUnit
	}
	return err
}

// AtVersion restores what a request was checked against when it was submitted.
func AtVersion(ctx context.Context, q database.Querier, version *int64, values Values) (*Checked, error) {
	c := &Checked{Version: version, Values: values}
	if version != nil {
		t, err := Load(ctx, q, *version)
		if err != nil {
			return nil, err
		}
		c.tmpl = &t
	}
	return c, nil
}

// Save writes the characteristics of a card together with the text shown to people.
func (c *Checked) Save(ctx context.Context, q database.Querier, productID int64) error {
	shown := []Shown{}
	if c.tmpl != nil {
		shown = Show(*c.tmpl, c.Values)
	}
	text, err := json.Marshal(shown)
	if err != nil {
		return err
	}
	if _, err := q.ExecContext(ctx, `UPDATE products SET attributes = $2::jsonb, template_version_id = $3 WHERE id = $1`, productID, string(text), c.Version); err != nil {
		return fmt.Errorf("card characteristics: %w", err)
	}
	if _, err := q.ExecContext(ctx, `DELETE FROM product_attribute_values WHERE product_id = $1`, productID); err != nil {
		return err
	}
	// value_base: the number in the base unit of its quantity, for filters across units.
	if _, err := q.ExecContext(ctx, `
		INSERT INTO product_attribute_values (product_id, attribute_id, value, value_number, value_base)
		SELECT $1, a.id, v.value, n.number, n.number * u.to_base
		FROM jsonb_each_text($2::jsonb) AS v(code, value) JOIN attributes a ON a.code = v.code
		LEFT JOIN measure_units u ON u.code = a.unit_code
		CROSS JOIN LATERAL (SELECT CASE WHEN a.value_type = ANY ($3) THEN v.value::numeric END) AS n(number)`,
		productID, c.Values, typesWhere(func(k Kind) bool { return k.Number })); err != nil {
		return fmt.Errorf("card characteristics: %w", err)
	}
	// The chosen options as rows; a list value is option codes joined by commas
	// (one code for enum), and codes have no commas.
	if _, err := q.ExecContext(ctx, `
		INSERT INTO product_attribute_options (product_id, attribute_id, option_id)
		SELECT $1, a.id, o.id
		FROM jsonb_each_text($2::jsonb) AS v(code, value)
		JOIN attributes a ON a.code = v.code AND a.value_type = ANY ($3)
		CROSS JOIN LATERAL unnest(string_to_array(v.value, ',')) AS c(code)
		JOIN attribute_options o ON o.attribute_id = a.id AND o.code = c.code`,
		productID, c.Values, typesWhere(func(k Kind) bool { return k.Options })); err != nil {
		return fmt.Errorf("card options: %w", err)
	}
	return nil
}

// ProductValues reads the characteristics of a card.
func ProductValues(ctx context.Context, q database.Querier, productID int64) (Values, error) {
	v := Values{}
	err := q.QueryRowContext(ctx, `
		SELECT COALESCE(jsonb_object_agg(a.code, v.value), '{}') FROM product_attribute_values v
		JOIN attributes a ON a.id = v.attribute_id WHERE v.product_id = $1`, productID).Scan(&v)
	return v, err
}

// Shown is a characteristic as people read it; the shape of products.attributes.
type Shown struct {
	Key     string `json:"key"`
	NameKK  string `json:"name_kk"`
	NameRU  string `json:"name_ru"`
	Value   string `json:"value"` // for clients that know one text only
	ValueKK string `json:"value_kk"`
	ValueRU string `json:"value_ru"`
}

// Show lists the filled-in characteristics in the order of the template.
// Values of a draft that do not fit are shown as typed.
func Show(t Template, values Values) []Shown {
	out := []Shown{}
	for _, f := range t.Attributes {
		v, ok := values[f.Code]
		if !ok || v == "" {
			continue
		}
		kk, ru := v, v
		switch f.Type {
		case TypeInteger, TypeNumber, TypeGroups:
			v = strings.ReplaceAll(v, ".", ",")
			kk, ru = strings.TrimSpace(v+" "+f.UnitKK), strings.TrimSpace(v+" "+f.UnitRU)
		case TypeBoolean:
			if v == "true" {
				kk, ru = "иә", "да"
			} else {
				kk, ru = "жоқ", "нет"
			}
		case TypeEnum:
			for _, o := range f.Options {
				if o.Code == v {
					kk, ru = o.NameKK, o.NameRU
				}
			}
		case TypeMultiEnum:
			var names [2][]string
			for _, o := range f.Options {
				if slices.Contains(strings.Split(v, ","), o.Code) {
					names[0], names[1] = append(names[0], o.NameKK), append(names[1], o.NameRU)
				}
			}
			if len(names[0]) > 0 { // a draft may hold what no longer fits: shown as typed
				kk, ru = strings.Join(names[0], ", "), strings.Join(names[1], ", ")
			}
		}
		out = append(out, Shown{f.Code, f.NameKK, f.NameRU, ru, kk, ru})
	}
	return out
}

// Describe shows the characteristics of a request: by the version it was
// submitted with, a draft by the current template of its category.
func Describe(ctx context.Context, q database.Querier, version, categoryID *int64, values Values) ([]Shown, error) {
	if len(values) == 0 {
		return []Shown{}, nil
	}
	if version != nil {
		t, err := Load(ctx, q, *version)
		return Show(t, values), err
	}
	if categoryID == nil {
		return []Shown{}, nil
	}
	c, err := forCategory(ctx, q, *categoryID)
	if err != nil || c.template == nil {
		return []Shown{}, err
	}
	return Show(*c.template, values), nil
}
