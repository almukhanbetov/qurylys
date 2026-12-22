package details

import "testing"

func p(v int64) *int64 { return &v }

func TestClean(t *testing.T) {
	kz, bad := "KZ", "XX"
	d, err := Details{Manufacturer: "  АО  «Завод» ", MPN: " A-1 ", Country: &kz, NetWeightG: p(500), GrossWeightG: p(500)}.Clean()
	if err != nil || d.Manufacturer != "АО «Завод»" || d.MPN != "A-1" {
		t.Fatalf("%+v %v", d, err)
	}
	for _, d := range []Details{{Country: &bad}, {NetWeightG: p(0)}, {NetWeightG: p(2), GrossWeightG: p(1)}, {LengthMM: p(100_001)},
		{MPN: "a\x00b"}, {HeightMM: p(-1)}} {
		if _, err := d.Clean(); err == nil {
			t.Errorf("%+v accepted", d)
		}
	}
}

func TestChanges(t *testing.T) {
	kz, ru := "KZ", "RU"
	old, new := map[string]any{}, map[string]any{}
	if !Changes(Details{MPN: "1"}, Details{MPN: "1", Country: &kz, NetWeightG: p(5)}, old, new) || len(new) != 2 {
		t.Errorf("filling in: %v %v", old, new)
	}
	if Changes(Details{Country: &kz}, Details{Country: &ru}, map[string]any{}, map[string]any{}) {
		t.Error("a changed country counted as filled in")
	}
	if Changes(Details{NetWeightG: p(5)}, Details{}, map[string]any{}, map[string]any{}) {
		t.Error("a removed weight counted as filled in")
	}
}

func TestCountries(t *testing.T) {
	if len(countries) != 249 {
		t.Errorf("%d countries, want 249", len(countries))
	}
	for _, c := range countries {
		if len(c.Code) != 2 || c.NameKK == "" || c.NameRU == "" || c.NameRU == c.Code || c.NameKK == c.Code {
			t.Errorf("%+v", c)
		}
	}
}
