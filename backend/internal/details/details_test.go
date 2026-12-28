package details

import (
	"encoding/json"
	"strings"
	"testing"
)

func p(v int64) *int64 { return &v }

func TestClean(t *testing.T) {
	kz, bad := "KZ", "XX"
	d, err := Details{Manufacturer: "  АО  «Завод» ", MPN: " A-1 ", Country: &kz, NetWeightG: p(500), GrossWeightG: p(500), Model: " ПК  300 "}.Clean()
	if err != nil || d.Manufacturer != "АО «Завод»" || d.MPN != "A-1" || d.Model != "ПК 300" {
		t.Fatalf("%+v %v", d, err)
	}
	for _, d := range []Details{{Country: &bad}, {NetWeightG: p(0)}, {NetWeightG: p(2), GrossWeightG: p(1)}, {LengthMM: p(100_001)},
		{MPN: "a\x00b"}, {HeightMM: p(-1)}, {Model: strings.Repeat("М", 101)}, {Model: "a\x07b"}} {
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
	if Changes(Details{Model: "A"}, Details{Model: "B"}, map[string]any{}, map[string]any{}) {
		t.Error("a changed model counted as filled in")
	}
	if !Changes(Details{}, Details{Model: "B"}, old, new) || new["model"] != "B" {
		t.Errorf("filling in the model: %v", new)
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

// A client released before the model existed does not clear it.
func TestKeepModel(t *testing.T) {
	saved := Details{Model: "ПК 300"}
	for body, want := range map[string]string{`{"mpn": "A"}`: "ПК 300", `{"model": ""}`: "", `{"model": "Б"}`: "Б"} {
		var d Details
		if err := json.Unmarshal([]byte(body), &d); err != nil {
			t.Fatal(err)
		}
		d, _ = d.Clean()
		d.KeepModel(saved)
		if d.Model != want {
			t.Errorf("%s: %q, want %q", body, d.Model, want)
		}
	}
}
