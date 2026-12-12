package router

// Location of a company by КАТО: the lists of the form, the checks of the
// chosen codes, and companies and clients that know only a typed city.

import (
	"context"
	"fmt"
	"os"
	"testing"

	"github.com/qurylys/qurylys/backend/internal/references"
)

// testKATO loads the test classifier (codes 9…, no such region exists).
func testKATO(t *testing.T) {
	t.Helper()
	f, err := os.Open("../references/testdata/kato-test.csv")
	must(err)
	defer f.Close()
	rep, err := references.Load(context.Background(), testDB, references.KATO, f, references.Options{Apply: true, AllowTest: true})
	if err != nil || !rep.Applied {
		t.Fatalf("load: %v %+v", err, rep)
	}
	t.Cleanup(func() {
		_, _ = testDB.Exec(`UPDATE companies SET kato_code = NULL WHERE kato_code LIKE '9%'`)
		_, _ = testDB.Exec(`DELETE FROM kato_units WHERE code LIKE '9%'`)
	})
}

type unitDTO struct {
	Code           string
	NameRU         string  `json:"name_ru"`
	IsSettlement   bool    `json:"is_settlement"`
	HasSettlements bool    `json:"has_settlements"`
	WithinRU       *string `json:"within_ru"`
}

func units(t *testing.T, query string) map[string]unitDTO {
	t.Helper()
	var list []unitDTO
	get(t, "/api/v1/locations"+query, 200, &list)
	out := map[string]unitDTO{}
	for _, u := range list {
		out[u.Code] = u
	}
	return out
}

func loc(region, district, locality string) m {
	return m{"region": region, "district": district, "locality": locality}
}

func TestLocationLists(t *testing.T) {
	testKATO(t)
	top := units(t, "")
	if r, c := top["910000000"], top["920000000"]; r.IsSettlement || !c.IsSettlement || c.HasSettlements {
		t.Fatalf("top: %+v", top)
	}
	below := units(t, "?parent=910000000")
	if len(below) != 5 || !below["911000000"].HasSettlements || !below["913200000"].HasSettlements ||
		!below["914000000"].IsSettlement || below["915000000"].HasSettlements {
		t.Fatalf("districts: %+v", below)
	}
	// City districts belong to the city although КАТО skips a level there.
	if city := units(t, "?parent=920000000"); len(city) != 2 {
		t.Fatalf("city districts: %+v", city)
	}
	s := units(t, "?settlements=913200000")
	if len(s) != 3 || s["913230100"].WithinRU == nil || *s["913230100"].WithinRU != "ТЕСТ Один с.о." || s["913250000"].WithinRU != nil {
		t.Fatalf("settlements: %+v", s)
	}
	if g := units(t, "?settlements=911000000"); len(g) != 2 { // the city of the administration and its village
		t.Fatalf("city administration: %+v", g)
	}
	for _, q := range []string{"?parent=91", "?parent=abc", "?settlements=91000000x", "?parent=910000000&settlements=913200000"} {
		get(t, "/api/v1/locations"+q, 400, nil)
	}
}

func TestLocationChoice(t *testing.T) {
	testReferences(t)
	testKATO(t)
	owner, _ := registered(t)
	form := func(l m) m { return with2(businessForm(), "bin", nextBIN(), "city", "", "location", l) }
	// Companies are made without the registration fields, as the mobile app
	// does: the migration tests go down below 00016 and up again.
	plain := func(l m) m { return with2(company(), "is_supplier", false, "city", "", "location", l) }

	// Incompatible codes are refused before anything is created.
	for _, c := range []struct {
		l    m
		code string
	}{
		{loc("913200000", "", ""), "invalid_location_region"},                     // a district is not a region
		{loc("990000000", "", ""), "invalid_location_region"},                     // unknown
		{loc("910000000", "", ""), "invalid_location_district"},                   // the district is required
		{loc("910000000", "921110000", ""), "invalid_location_district"},          // a district of another region
		{loc("910000000", "913200000", ""), "invalid_location_locality"},          // the village is required
		{loc("910000000", "913200000", "913430100"), "invalid_location_locality"}, // a village of another district
		{loc("910000000", "913200000", "913230000"), "invalid_location_locality"}, // an okrug is not a village
		{loc("910000000", "914000000", "913230100"), "invalid_location_locality"}, // the district is a village itself
		{loc("920000000", "", "913230100"), "invalid_location_locality"},          // nothing below a city's district
		{loc("920000000", "913200000", ""), "invalid_location_district"},
	} {
		owner.do("POST", "/registration/check", form(c.l), 400, c.code, nil)
		owner.do("POST", "/companies", form(c.l), 400, c.code, nil)
		owner.do("POST", "/companies", plain(c.l), 400, c.code, nil)
	}
	// Once the classifier is loaded the registration chooses from it; a typed
	// city is enough only outside the registration form.
	owner.do("POST", "/registration/check", with2(businessForm(), "bin", nextBIN()), 400, "invalid_location_region", nil)
	owner.do("POST", "/companies", with2(businessForm(), "bin", nextBIN()), 400, "invalid_location_region", nil)

	for _, c := range []struct {
		l          m
		city, code string
		units      int
	}{
		{loc("910000000", "913200000", "913230200"), "ТЕСТ Два", "913230200", 3}, // region → district → village
		{loc("910000000", "913200000", "913250000"), "ТЕСТ Три", "913250000", 3}, // a village without an okrug
		{loc("910000000", "911000000", "911010000"), "ТЕСТ", "911010000", 3},     // the city of a city administration
		{loc("910000000", "914000000", ""), "ТЕСТ Шесть", "914000000", 2},
		{loc("910000000", "915000000", ""), "ТЕСТ Пустой район", "915000000", 2},
		{loc("920000000", "", ""), "ТЕСТ Сити", "920000000", 1}, // the city is chosen by the first field
		{loc("920000000", "921210000", ""), "ТЕСТ Сити", "921210000", 2},
	} {
		owner.do("POST", "/registration/check", form(c.l), 204, "", nil)
		var x struct{ ID int64 }
		owner.do("POST", "/companies", plain(c.l), 201, "", &x)
		var got struct {
			City          string
			Location      struct{ Region, District, Locality string }
			LocationUnits []unitDTO `json:"location_units"`
		}
		owner.do("GET", fmt.Sprintf("/companies/%d", x.ID), nil, 200, "", &got)
		var stored string
		must(testDB.QueryRow(`SELECT kato_code FROM companies WHERE id = $1`, x.ID).Scan(&stored))
		if got.City != c.city || stored != c.code || len(got.LocationUnits) != c.units || got.Location.Region != c.l["region"] ||
			got.Location.District != c.l["district"] || got.Location.Locality != c.l["locality"] {
			t.Fatalf("%v: %+v stored %s", c.l, got, stored)
		}
	}
}

// Clients that know only the city as text (the mobile app, the cabinet form)
// keep working; a typed city that differs from the classifier drops the code.
func TestLocationCompatibility(t *testing.T) {
	testReferences(t)
	testKATO(t)
	owner, _ := registered(t)
	id := owner.createCompany() // no location, no consents: as the mobile app
	path := fmt.Sprintf("/companies/%d", id)
	var got m
	owner.do("GET", path, nil, 200, "", &got)
	if got["city"] != "Алматы" || got["location"] != nil || len(got["location_units"].([]any)) != 0 {
		t.Fatalf("old company: %+v", got)
	}
	body := with2(company(), "bin", got["bin"], "location", loc("910000000", "913200000", "913230100"))
	owner.do("PUT", path, body, 204, "", nil)
	owner.do("GET", path, nil, 200, "", &got)
	if got["city"] != "ТЕСТ Один" || got["location"] == nil {
		t.Fatalf("located: %+v", got)
	}
	// The same city as text keeps the location; another city drops it.
	owner.do("PUT", path, with2(company(), "bin", got["bin"], "city", "ТЕСТ Один"), 204, "", nil)
	owner.do("GET", path, nil, 200, "", &got)
	if got["location"] == nil {
		t.Fatalf("kept: %+v", got)
	}
	owner.do("PUT", path, with2(company(), "bin", got["bin"], "city", "Қарағанды"), 204, "", nil)
	owner.do("GET", path, nil, 200, "", &got)
	if got["city"] != "Қарағанды" || got["location"] != nil {
		t.Fatalf("typed city: %+v", got)
	}
	// A wrong pair on update changes nothing.
	owner.do("PUT", path, with2(company(), "bin", got["bin"], "location", loc("910000000", "913400000", "913230100")), 400, "invalid_location_locality", nil)
}
