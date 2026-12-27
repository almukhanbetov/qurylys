package router

// The catalogue filters of every template (make templates-functional, Catalog
// 2.0 README section 9.10): a step of TestEveryTemplateFlow on the card that
// holds every field of its template.

import (
	"fmt"
	"math/big"
	"net/url"
	"slices"
	"strings"
	"sync"
	"testing"

	"github.com/qurylys/qurylys/backend/internal/products"
	"github.com/qurylys/qurylys/backend/internal/templates"
)

var (
	unitsOnce sync.Once
	unitsAll  []templates.Unit
)

// quantityUnits are the units of the file units.json.
func quantityUnits(t *testing.T) []templates.Unit {
	unitsOnce.Do(func() {
		set, problems, err := templates.Parse(templates.Files())
		if err != nil || len(problems) > 0 {
			t.Fatalf("templates: %v %v", err, problems)
		}
		unitsAll = set.Units()
	})
	return unitsAll
}

func rat(s string) *big.Rat {
	r, ok := new(big.Rat).SetString(s)
	if !ok {
		panic("not a decimal: " + s)
	}
	return r
}

// bound is x with at most 6 decimals (the form of min./max.), rounded down or up.
func bound(x *big.Rat, up bool) string {
	scale := big.NewInt(1_000_000)
	n := new(big.Int).Mul(x.Num(), scale)
	q, m := new(big.Int).DivMod(n, x.Denom(), new(big.Int))
	if up && m.Sign() != 0 {
		q.Add(q, big.NewInt(1))
	}
	return new(big.Rat).SetFrac(q, scale).FloatString(6)
}

func filterCard(t *testing.T, f templateFile, tp templates.Template, id int64, values map[string]string, bad func(string, ...any), check func()) {
	t.Helper()
	slug := f.Categories[0]
	query := func(params url.Values) (bool, int) {
		t.Helper()
		params.Set("category", slug)
		params.Set("page_size", fmt.Sprint(products.MaxPageSize))
		var page products.Page
		get(t, "/api/v1/products?"+params.Encode(), 200, &page)
		var fs products.Facets
		params.Del("category")
		params.Del("page_size")
		get(t, "/api/v1/categories/"+slug+"/facets?"+params.Encode(), 200, &fs)
		if fs.Total != page.Total {
			bad("фильтр %v: фасеты %d карточек, список %d", params, fs.Total, page.Total)
		}
		return slices.ContainsFunc(page.Items, func(it products.ListItem) bool { return it.ID == id }), page.Total
	}
	var all products.Facets
	get(t, "/api/v1/categories/"+slug+"/facets", 200, &all)
	facets := map[string]products.Facet{}
	for _, fc := range all.Facets {
		facets[fc.Code] = fc
	}
	for _, a := range tp.Attributes {
		v := values[a.Code]
		if a.Filter == "none" {
			if _, ok := facets[a.Code]; ok {
				bad("%s: не фильтр, но есть в фасетах", a.Code)
			}
			continue
		}
		fc, ok := facets[a.Code]
		check()
		if !ok {
			bad("%s: фильтра нет в фасетах", a.Code)
			continue
		}
		if fc.Level != a.Filter || fc.Type != a.Type {
			bad("%s: фасет %s/%s, в шаблоне %s/%s", a.Code, fc.Type, fc.Level, a.Type, a.Filter)
		}
		if v == "" {
			continue
		}
		// in: the card is found; out: a value it does not have leaves it out.
		var in, out []url.Values
		counted := false
		switch a.Type {
		case templates.TypeEnum, templates.TypeMultiEnum:
			chosen := strings.Split(v, ",")
			in = append(in, url.Values{"f." + a.Code: {chosen[0]}})
			for _, o := range a.Options {
				if !slices.Contains(chosen, o.Code) {
					out = append(out, url.Values{"f." + a.Code: {o.Code}})
					break
				}
			}
			for _, o := range fc.Options {
				counted = counted || o.Code == chosen[0] && o.Count > 0
			}
		case templates.TypeBoolean:
			in = append(in, url.Values{"b." + a.Code: {v}})
			out = append(out, url.Values{"b." + a.Code: {map[string]string{"true": "false", "false": "true"}[v]}})
			counted = fc.True != nil && fc.False != nil && *map[string]*int{"true": fc.True, "false": fc.False}[v] > 0
		case templates.TypeGroups:
			in = append(in, url.Values{"f." + a.Code: {v}})
			for _, x := range fc.Values {
				counted = counted || x.Value == v && x.Count > 0
			}
		case templates.TypeNumber, templates.TypeInteger:
			x := rat(v)
			in = append(in, url.Values{"min." + a.Code: {v}, "max." + a.Code: {v}})
			above := new(big.Rat).Add(new(big.Rat).Abs(x), big.NewRat(1, 1))
			out = append(out, url.Values{"min." + a.Code: {bound(above, true)}})
			counted = fc.Min != nil && fc.Max != nil && rat(*fc.Min).Cmp(x) <= 0 && rat(*fc.Max).Cmp(x) >= 0
			// The same value in every other unit of the quantity.
			var own *templates.Unit
			for _, u := range quantityUnits(t) {
				if u.Code == a.UnitCode {
					own = &u
				}
			}
			for _, u := range quantityUnits(t) {
				if own == nil || u.Quantity != own.Quantity || u.Code == own.Code {
					continue
				}
				y := new(big.Rat).Quo(new(big.Rat).Mul(x, rat(own.ToBase)), rat(u.ToBase))
				lo, hi := bound(y, false), bound(y, true)
				if len(strings.Split(hi, ".")[0]) > 12 {
					continue // beyond the form of a filter value
				}
				in = append(in, url.Values{"min." + a.Code: {lo}, "max." + a.Code: {hi}, "u." + a.Code: {u.Code}})
			}
		default:
			bad("%s: тип %s не умеет фильтр", a.Code, a.Type)
			continue
		}
		if !counted {
			bad("%s: фасеты не считают значение карточки %q", a.Code, v)
		}
		for _, p := range in {
			check()
			if found, _ := query(p); !found {
				bad("%s: фильтр %v не нашёл карточку со значением %q", a.Code, p, v)
			}
		}
		for _, p := range out {
			check()
			if found, _ := query(p); found {
				bad("%s: фильтр %v нашёл карточку со значением %q", a.Code, p, v)
			}
		}
	}
}
