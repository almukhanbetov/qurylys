package router

// Catalog 2.0, stage 7: catalogue filters by the characteristics of the
// category template, facets with counts and search by searchable values.

import (
	"net/url"
	"slices"
	"testing"

	"github.com/qurylys/qurylys/backend/internal/auth"
	"github.com/qurylys/qurylys/backend/internal/products"
	"github.com/qurylys/qurylys/backend/internal/templates"
)

func TestCatalogV2FilterKinds(t *testing.T) {
	if got, want := products.FilterKinds(), templates.FilterTypes(); !slices.Equal(got, want) {
		t.Errorf("products.FilterKinds %v, templates filter types %v", got, want)
	}
}

type facetDTO struct {
	Code    string
	Kind    string
	Filter  string
	Options []struct {
		Code     string
		Count    int
		Selected bool
	}
	Min, Max *string
	Count    int
	Selected bool
}

func TestCatalogV2Filters(t *testing.T) {
	productForm(t)
	mod := withPermission(t, auth.PermCatalogModerate)
	guest := newClient(t)
	card := func(values m) int64 {
		var c struct{ ID int64 }
		mod.do("POST", "/admin/products", formFields("drill-bits", "characteristics", values), 201, "", &c)
		return c.ID
	}
	base := formProducts["drill-bits"].ok
	a := card(base) // concrete, 10 mm, SDS-plus
	b := card(with(base, "drill_purpose", "metal,concrete", "drill_diameter_mm", "6", "shank_type", "hex", "drill_material", "carbide"))
	c := card(with(base, "drill_purpose", "wood", "drill_diameter_mm", "14", "shank_type", "cylindrical", "drill_coating", "black_oxide"))
	var tile struct{ ID int64 }
	mod.do("POST", "/admin/products", formFields("ceramic-tiles"), 201, "", &tile)
	mine := []int64{a, b, c, tile.ID}

	found := func(query string) []int64 {
		t.Helper()
		var page struct{ Items []struct{ ID int64 } }
		guest.do("GET", "/products?page_size=48&"+query, nil, 200, "", &page)
		out := []int64{}
		for _, it := range page.Items {
			if slices.Contains(mine, it.ID) {
				out = append(out, it.ID)
			}
		}
		slices.Sort(out)
		return out
	}
	for _, tc := range []struct {
		query string
		want  []int64
	}{
		{"category=drill-bits", []int64{a, b, c}},
		{"category=drill-bits&f.drill_purpose=metal", []int64{b}},
		{"category=drill-bits&f.drill_purpose=metal,wood", []int64{b, c}},                       // OR inside one characteristic
		{"category=drill-bits&f.drill_purpose=concrete&f.shank_type=hex", []int64{b}},           // AND between characteristics
		{"category=drill-bits&f.drill_purpose=concrete&f.drill_purpose=wood", []int64{a, b, c}}, // repeated key
		{"category=drill-bits&min.drill_diameter_mm=8", []int64{a, c}},
		{"category=drill-bits&max.drill_diameter_mm=8", []int64{b}},
		{"category=drill-bits&min.drill_diameter_mm=8&max.drill_diameter_mm=12", []int64{a}},
		{"category=drill-bits&min.drill_diameter_mm=10,0&max.drill_diameter_mm=10", []int64{a}},
		{"category=drill-bits&min.drill_diameter_mm=0.8&max.drill_diameter_mm=1.2&u.drill_diameter_mm=cm", []int64{a}}, // another unit of length
		{"category=drill-bits&min.drill_diameter_mm=0.008&u.drill_diameter_mm=m", []int64{a, c}},
		{"category=drill-bits&f.drill_material=carbide", []int64{b}}, // secondary filters work too
		{"category=drill-bits&f.drill_purpose=", []int64{a, b, c}},   // an empty value is no filter
	} {
		if got := found(tc.query); !slices.Equal(got, tc.want) {
			t.Errorf("%s: %v, want %v", tc.query, got, tc.want)
		}
	}

	// Refused: nothing is guessed, every refusal is invalid_filter.
	for _, q := range []string{
		"f.drill_purpose=metal", // no category
		"category=drill-bits&f.made_up=1",
		"category=drill-bits&f.Drill=1",
		"category=drill-bits&f.drill_purpose=stone",
		"category=drill-bits&f.tile_type=porcelain", // a filter of another category
		"category=drill-bits&b.drill_purpose=true",
		"category=drill-bits&f.drill_diameter_mm=10",
		"category=drill-bits&min.drill_purpose=1",
		"category=drill-bits&min.drill_diameter_mm=x",
		"category=drill-bits&min.drill_diameter_mm=1e3",
		"category=drill-bits&min.drill_diameter_mm=12&max.drill_diameter_mm=8",
		"category=drill-bits&min.drill_diameter_mm=1&u.drill_diameter_mm=kg",
		"category=drill-bits&u.drill_diameter_mm=cm",
		"category=drill-bits&min.drill_diameter_mm=1&u.drill_diameter_mm=парсек",
	} {
		guest.do("GET", "/products?"+q, nil, 400, "invalid_filter", nil)
	}

	facets := func(query string) (total int, by map[string]facetDTO, order []string) {
		t.Helper()
		var out struct {
			Category string
			Total    int
			Facets   []facetDTO
		}
		guest.do("GET", "/categories/drill-bits/facets?"+query, nil, 200, "", &out)
		by = map[string]facetDTO{}
		for _, f := range out.Facets {
			by[f.Code] = f
			order = append(order, f.Code)
		}
		return out.Total, by, order
	}
	count := func(f facetDTO, code string) (int, bool) {
		for _, o := range f.Options {
			if o.Code == code {
				return o.Count, o.Selected
			}
		}
		return -1, false
	}
	total, by, order := facets("")
	want := []string{"drill_supply_form", "drill_purpose", "drill_diameter_mm", "working_length_mm", "shank_type",
		"total_length_mm", "drill_material", "drill_coating", "set_pieces"} // filter ≠ none, in the order of the template
	if !slices.Equal(order, want) || total < 3 {
		t.Fatalf("facets %v, total %d", order, total)
	}
	if f := by["drill_purpose"]; f.Kind != "options" || f.Filter != "primary" || f.Count != 3 {
		t.Errorf("drill_purpose: %+v", f)
	}
	for code, n := range map[string]int{"concrete": 2, "metal": 1, "wood": 1} {
		if got, _ := count(by["drill_purpose"], code); got != n {
			t.Errorf("drill_purpose %s: %d, want %d", code, got, n)
		}
	}
	if f := by["drill_diameter_mm"]; f.Kind != "number" || f.Min == nil || *f.Min != "6" || *f.Max != "14" || f.Count != 3 {
		t.Errorf("drill_diameter_mm: %+v", f)
	}
	if f := by["drill_material"]; f.Filter != "secondary" {
		t.Errorf("drill_material: %+v", f)
	}

	// Disjunctive: the own counts stay, the others follow the filter.
	total, by, _ = facets("f.drill_purpose=metal")
	if total != 1 || !by["drill_purpose"].Selected {
		t.Errorf("metal: total %d, %+v", total, by["drill_purpose"])
	}
	if n, sel := count(by["drill_purpose"], "concrete"); n != 2 {
		t.Errorf("concrete with the metal filter: %d %v", n, sel)
	}
	if _, sel := count(by["drill_purpose"], "metal"); !sel {
		t.Error("metal is not selected")
	}
	if n, _ := count(by["shank_type"], "hex"); n != 1 {
		t.Errorf("hex: %d", n)
	}
	if n, _ := count(by["shank_type"], "sds_plus"); n != 0 {
		t.Errorf("sds_plus with metal: %d", n)
	}
	guest.do("GET", "/categories/drill-bits/facets?f.drill_purpose=stone", nil, 400, "invalid_filter", nil)
	guest.do("GET", "/categories/no-such-category/facets", nil, 404, "category_not_found", nil)
	_, err := testDB.Exec(`INSERT INTO categories (slug, name_kk, name_ru) VALUES ('test-no-template', 'ТЕСТ шаблоны', 'ТЕСТ шаблоны')`)
	must(err)
	var none struct{ Facets []facetDTO }
	guest.do("GET", "/categories/test-no-template/facets", nil, 200, "", &none)
	if none.Facets == nil || len(none.Facets) != 0 {
		t.Errorf("a category without a template: %+v", none)
	}

	// Search by a searchable characteristic: the name of a chosen value, in both languages.
	var kk, ru string
	must(testDB.QueryRow(`SELECT o.name_kk, o.name_ru FROM attribute_options o JOIN attributes a ON a.id = o.attribute_id
		WHERE a.code = 'drill_material' AND o.code = 'carbide'`).Scan(&kk, &ru))
	for _, q := range []string{ru, kk} {
		if got := found("q=" + url.QueryEscape(q)); !slices.Equal(got, []int64{b}) {
			t.Errorf("search %q: %v", q, got)
		}
	}
	// drill_coating is not searchable: its value finds nothing.
	var coating string
	must(testDB.QueryRow(`SELECT o.name_ru FROM attribute_options o JOIN attributes a ON a.id = o.attribute_id
		WHERE a.code = 'drill_coating' AND o.code = 'black_oxide'`).Scan(&coating))
	if got := found("q=" + url.QueryEscape(coating)); slices.Contains(got, c) {
		t.Errorf("search by a value that is not searchable: %v", got)
	}

	// Only public cards count: a hidden card leaves the result and the counts.
	_, err = testDB.Exec(`UPDATE products SET is_active = FALSE WHERE id = $1`, b)
	must(err)
	if got := found("category=drill-bits&f.drill_purpose=metal"); len(got) != 0 {
		t.Errorf("hidden card found: %v", got)
	}
	_, by, _ = facets("")
	if n, _ := count(by["drill_purpose"], "metal"); n != 0 {
		t.Errorf("hidden card counted: %d", n)
	}
}
