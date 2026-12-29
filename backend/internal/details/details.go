// Package details holds the product fields the PDF asks for besides the name
// and the characteristics: manufacturer, country of origin, manufacturer's
// article (MPN), model, weight and size of the package. Cards and suppliers' requests
// share them (migration 00025).
package details

import (
	_ "embed"
	"encoding/json"
	"net/http"
	"strings"
	"unicode"
	"unicode/utf8"

	"github.com/gin-gonic/gin"

	"github.com/qurylys/qurylys/backend/internal/httpx"
)

const (
	maxWeightG = 100_000_000 // 100 t
	maxSideMM  = 100_000     // 100 m
)

// Details: weights in whole grams, sides in whole millimetres; null is unknown.
type Details struct {
	Manufacturer string  `json:"manufacturer"`
	Country      *string `json:"country_code"`
	// MPN is the manufacturer's article; a seller's SKU belongs to the offer.
	MPN          string `json:"mpn"`
	NetWeightG   *int64 `json:"net_weight_g"`
	GrossWeightG *int64 `json:"gross_weight_g"`
	LengthMM     *int64 `json:"package_length_mm"`
	WidthMM      *int64 `json:"package_width_mm"`
	HeightMM     *int64 `json:"package_height_mm"`
	// Model is the manufacturer's model name (migration 00028), e.g. "GSB 13 RE".
	Model string `json:"model"`
	// modelSent: the request named the model. Clients released before 00028
	// send the details without it; their save must not clear it (KeepModel).
	modelSent bool
}

func (d *Details) UnmarshalJSON(b []byte) error {
	type plain Details
	var p plain
	if err := json.Unmarshal(b, &p); err != nil {
		return err
	}
	var keys map[string]json.RawMessage
	if err := json.Unmarshal(b, &keys); err != nil {
		return err
	}
	_, sent := keys["model"]
	*d = Details(p)
	d.modelSent = sent
	return nil
}

// KeepModel keeps the saved model when the client did not send one.
func (d *Details) KeepModel(saved Details) {
	if !d.modelSent {
		d.Model = saved.Model
	}
}

// Names are the columns of products and catalog_requests, in the order of Args and Dest.
const Names = `manufacturer, country_code, mpn, net_weight_g, gross_weight_g, package_length_mm, package_width_mm, package_height_mm, model`

// Columns lists the columns of a table alias; alias is a constant of the code.
func Columns(alias string) string {
	return alias + "." + strings.ReplaceAll(Names, ", ", ", "+alias+".")
}

func (d *Details) Dest() []any {
	return []any{&d.Manufacturer, &d.Country, &d.MPN, &d.NetWeightG, &d.GrossWeightG, &d.LengthMM, &d.WidthMM, &d.HeightMM, &d.Model}
}

func (d Details) Args() []any {
	return []any{d.Manufacturer, d.Country, d.MPN, d.NetWeightG, d.GrossWeightG, d.LengthMM, d.WidthMM, d.HeightMM, d.Model}
}

func line(field, raw string, max int) (string, error) {
	v := strings.Join(strings.Fields(raw), " ")
	if utf8.RuneCountInString(v) > max || strings.ContainsFunc(v, unicode.IsControl) {
		return "", httpx.Invalid(field, "invalid or too long")
	}
	return v, nil
}

// Clean checks and normalises what is filled in.
func (d Details) Clean() (Details, error) {
	var err error
	if d.Manufacturer, err = line("manufacturer", d.Manufacturer, 200); err != nil {
		return d, err
	}
	if d.MPN, err = line("mpn", d.MPN, 64); err != nil {
		return d, err
	}
	if d.Model, err = line("model", d.Model, 100); err != nil {
		return d, err
	}
	if d.Country != nil && *d.Country == "" {
		d.Country = nil
	}
	if d.Country != nil {
		if _, ok := byCode[*d.Country]; !ok {
			return d, httpx.Invalid("country_code", "unknown country")
		}
	}
	for _, x := range []struct {
		field string
		v     *int64
		max   int64
	}{
		{"net_weight_g", d.NetWeightG, maxWeightG}, {"gross_weight_g", d.GrossWeightG, maxWeightG},
		{"package_length_mm", d.LengthMM, maxSideMM}, {"package_width_mm", d.WidthMM, maxSideMM}, {"package_height_mm", d.HeightMM, maxSideMM},
	} {
		if x.v != nil && (*x.v < 1 || *x.v > x.max) {
			return d, httpx.Invalid(x.field, "must be positive and reasonable")
		}
	}
	if d.NetWeightG != nil && d.GrossWeightG != nil && *d.GrossWeightG < *d.NetWeightG {
		return d, httpx.Invalid("gross_weight_g", "cannot be less than the net weight")
	}
	return d, nil
}

func (d Details) values() []any {
	n := func(v *int64) any {
		if v == nil {
			return nil
		}
		return *v
	}
	var country any
	if d.Country != nil {
		country = *d.Country
	}
	s := func(v string) any {
		if v == "" {
			return nil
		}
		return v
	}
	return []any{s(d.Manufacturer), country, s(d.MPN), n(d.NetWeightG), n(d.GrossWeightG), n(d.LengthMM), n(d.WidthMM), n(d.HeightMM), s(d.Model)}
}

// Changes adds the changed fields to old and new. onlyFilled: nothing that was
// filled in has changed — all that a card with supplier offers allows (N3).
func Changes(before, after Details, old, new map[string]any) (onlyFilled bool) {
	onlyFilled = true
	a, b := before.values(), after.values()
	for i, name := range strings.Split(Names, ", ") {
		if a[i] != b[i] {
			old[name], new[name] = a[i], b[i]
			onlyFilled = onlyFilled && a[i] == nil
		}
	}
	return onlyFilled
}

// Country is an ISO 3166-1 entry.
type Country struct {
	Code   string `json:"code"`
	NameKK string `json:"name_kk"`
	NameRU string `json:"name_ru"`
}

//go:embed countries.json
var countriesJSON []byte

var (
	countries []Country
	byCode    = map[string]Country{}
)

func init() {
	if err := json.Unmarshal(countriesJSON, &countries); err != nil {
		panic("details: countries.json: " + err.Error())
	}
	for _, c := range countries {
		byCode[c.Code] = c
	}
}

// Lookup returns the country of a card, nil when it is not filled in.
func Lookup(code *string) *Country {
	if code == nil {
		return nil
	}
	if c, ok := byCode[*code]; ok {
		return &c
	}
	return nil
}

// Register serves the list of countries for the forms.
func Register(rg *gin.RouterGroup) {
	rg.GET("/countries", func(c *gin.Context) {
		c.Header("Cache-Control", "public, max-age=3600")
		c.JSON(http.StatusOK, gin.H{"data": countries})
	})
}

// Countries is the list of the forms (ISO 3166-1), for other packages.
func Countries() []Country { return countries }
