// Package locations is the КАТО classifier of administrative-territorial
// units (table kato_units, migration 00017) and the choice of a company's
// location: region or city of republican significance → district or city →
// settlement (docs/registration/locations.md).
package locations

import (
	"regexp"
	"strings"

	"github.com/qurylys/qurylys/backend/internal/httpx"
)

// Unit is an entry of the classifier as the form lists it.
type Unit struct {
	Code   string `json:"code"`
	NameKK string `json:"name_kk"`
	NameRU string `json:"name_ru"`
	// IsSettlement: a city or village itself, nothing to choose below it.
	IsSettlement bool `json:"is_settlement"`
	// HasSettlements: a settlement must be chosen below this unit.
	HasSettlements bool `json:"has_settlements"`
	// Within, for a settlement: the rural okrug or city administration it
	// belongs to, so that equal village names can be told apart.
	WithinKK *string `json:"within_kk,omitempty"`
	WithinRU *string `json:"within_ru,omitempty"`
}

// Choice is what the form sends: codes from the top down. District is
// optional for a city of republican significance; Locality is required
// exactly when the district has settlements below it.
type Choice struct {
	Region   string `json:"region"`
	District string `json:"district"`
	Locality string `json:"locality"`
}

// Resolved is a checked choice.
type Resolved struct {
	Choice
	// Code is stored with the company: the most specific unit chosen.
	Code string
	// City is the name of the city or settlement, kept in companies.city
	// for clients and pages that show the city as text.
	City string
}

// Path is a stored location read back: the chosen codes and their names.
type Path struct {
	Choice
	Units []Unit `json:"units"`
}

var (
	errRegion   = httpx.Invalid("location_region", "choose a region or a city of republican significance")
	errDistrict = httpx.Invalid("location_district", "the district does not belong to the region")
	errLocality = httpx.Invalid("location_locality", "the settlement does not belong to the district")
)

// Level of a КАТО code: its last non-zero segment of AB CD EF HIJ.
func Level(code string) int {
	switch {
	case code[6:] != "000":
		return 4
	case code[4:6] != "00":
		return 3
	case code[2:4] != "00":
		return 2
	}
	return 1
}

// Ancestors are the codes that may stand above a unit, nearest first. КАТО
// skips levels in places (a city district of Almaty is 751110000 under
// 750000000), so the parent is the nearest one that exists.
func Ancestors(code string) []string {
	var out []string
	l := Level(code)
	if l >= 4 {
		out = append(out, code[:6]+"000")
	}
	if l >= 3 {
		out = append(out, code[:4]+"00000")
	}
	if l >= 2 {
		out = append(out, code[:2]+"0000000")
	}
	return out
}

var (
	// Administrative units by the abbreviation КАТО writes: regions, districts,
	// city administrations (Қ.Ә./Г.А.), rural and settlement okrugs (а.о., а.ә.,
	// к.ә. / с.о., с.а., п.а., р.а.).
	adminKK = regexp.MustCompile(`(облысы|ауданы|Қ\.Ә\.?|қ\.ә\.?|а\.\s?о\.?|а\.ә\.?|к\.ә\.?|Г\.А\.?)$`)
	// Case matters: «с.О.Тайманова» is a village, «с.о.Тайтобе» an okrug.
	adminRU = regexp.MustCompile(`(^[Рр]айон|район$|область|^(с|п|г|р)\.[оа]\.|(с|п|г|р)\.[оа]\.?$|[гГ]\.[аА]\.?$)`)
	// City of republican significance at the top level: «Алматы қ.».
	cityKK = regexp.MustCompile(` қ\.$`)
	// Type of a settlement written before its name in Russian: «г.Семей», «с.Карааул».
	placePrefix = regexp.MustCompile(`^(г|с|п|ст|рзд|кр|пгт|а)\.\s*`)
)

// IsSettlement tells a city or village from an administrative unit.
// Checked on КАТО of 17.11.2026: no settlement has units below it.
func IsSettlement(code, nameKK, nameRU string) bool {
	kk, ru := strings.TrimSpace(nameKK), strings.TrimSpace(nameRU)
	if Level(code) == 1 {
		return cityKK.MatchString(kk)
	}
	return !adminKK.MatchString(kk) && !adminRU.MatchString(ru)
}

// PlaceName is the Russian name without the settlement type: «г.Алматы» → «Алматы».
func PlaceName(nameRU string) string {
	return strings.TrimSpace(placePrefix.ReplaceAllString(strings.TrimSpace(nameRU), ""))
}
