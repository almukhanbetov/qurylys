package templates

import (
	"cmp"
	"io/fs"
	"reflect"
	"slices"
	"strings"
	"testing"
	"testing/fstest"
)

// The files built into the binaries are always valid.
func TestEmbeddedFiles(t *testing.T) {
	set, problems, err := Parse(Files())
	if err != nil || len(problems) > 0 {
		t.Fatalf("%v\n%s", err, strings.Join(problems, "\n"))
	}
	if len(set.templates) < 8 { // the pilot; more come from make templates-accept
		t.Fatalf("templates: %d", len(set.templates))
	}
}

const (
	dict = `{"schema":2,"attributes":[
		{"code":"kind","type":"enum","name_kk":"Түрі","name_ru":"Вид","options":[{"code":"a","name_kk":"А","name_ru":"А"},{"code":"b","name_kk":"Б","name_ru":"Б"}]},
		{"code":"uses","type":"multi_enum","name_kk":"Қолданылуы","name_ru":"Применение","options":[{"code":"x","name_kk":"Х","name_ru":"Х"},{"code":"y","name_kk":"У","name_ru":"У"}]},
		{"code":"size","type":"number","name_kk":"Өлшемі","name_ru":"Размер","unit":"mm","min":"0.50","max":"100"}]}`
	tmpl = `{"schema":2,"code":"one","pdf_no":1,"status":"draft","name_kk":"Бір","name_ru":"Один","categories":["one"],"units":["piece"],"attributes":[
		{"attribute":"kind","required":true,"filter":"primary","searchable":false,"variant":false,"source":"вид"},
		{"attribute":"uses","required":false,"filter":"primary","searchable":false,"variant":false,"source":"применение"},
		{"attribute":"size","required":true,"filter":"primary","searchable":false,"variant":true,"show_if":{"attribute":"kind","in":["a"]},"source":"размер"}]}`
	units = `{"schema":2,"units":[
		{"code":"mm","quantity":"length","symbol_kk":"мм","symbol_ru":"мм","to_base":"0.001"},
		{"code":"m","quantity":"length","symbol_kk":"м","symbol_ru":"м","to_base":"1","base":true}]}`
	merges = `{"schema":2,"note":"","renamed":[{"from":"razmer","to":"size"}]}`
)

func files(d string, templates ...string) fs.FS {
	return filesWith(d, units, merges, nil, templates...)
}

func filesWith(d, u, mg string, bases map[string]string, templates ...string) fs.FS {
	m := fstest.MapFS{dictionaryFile: {Data: []byte(d)}, unitsFile: {Data: []byte(u)}, mergesFile: {Data: []byte(mg)}}
	for name, b := range bases {
		m[basesDir+"/"+name+".json"] = &fstest.MapFile{Data: []byte(b)}
	}
	for i, t := range templates {
		m["t"+string(rune('0'+i))+".json"] = &fstest.MapFile{Data: []byte(t)}
	}
	return m
}

func TestParseProblems(t *testing.T) {
	if _, problems, err := Parse(files(dict, tmpl)); err != nil || len(problems) > 0 {
		t.Fatalf("valid files: %v %v", err, problems)
	}
	for name, c := range map[string]struct{ in, old, new, want string }{
		"unknown key":           {"t", `"pdf_no"`, `"pdf_number"`, "unknown field"},
		"schema":                {"t", `{"schema":2`, `{"schema":1`, "schema 1"},
		"no Kazakh name":        {"d", `"name_kk":"Түрі"`, `"name_kk":""`, "name_kk is required"},
		"bad type":              {"d", `"type":"number"`, `"type":"float"`, "unknown type"},
		"list without options":  {"d", `"type":"number"`, `"type":"enum"`, "has options"},
		"limits":                {"d", `"max":"100"`, `"max":"0.1"`, "min is greater"},
		"repeated option":       {"d", `"code":"b"`, `"code":"a"`, "repeated"},
		"unit text of schema 1": {"d", `"unit":"mm"`, `"unit_kk":"мм","unit_ru":"мм"`, "unknown field"},
		"unknown unit":          {"d", `"unit":"mm"`, `"unit":"cm"`, `unit "cm" is not in units.json`},
		"unit of a list":        {"d", `"name_ru":"Вид",`, `"name_ru":"Вид","unit":"mm",`, "for numbers only"},
		"multi without options": {"d", `"type":"number"`, `"type":"multi_enum"`, "has options"},
		"multi as a condition":  {"t", `"show_if":{"attribute":"kind","in":["a"]}`, `"show_if":{"attribute":"uses","in":["x"]}`, "one value"},
		"unknown attribute":     {"t", `"attribute":"size"`, `"attribute":"weight"`, "not in attributes.json"},
		"repeated attribute":    {"t", `"attribute":"size"`, `"attribute":"kind"`, "repeated"},
		"unknown sale unit":     {"t", `["piece"]`, `["bucket"]`, `unit "bucket"`},
		"unknown filter":        {"t", `"filter":"primary"`, `"filter":"yes"`, "filter must be"},
		"condition option":      {"t", `"in":["a"]`, `"in":["a","c"]`, "show_if"},
		"condition order":       {"t", `"show_if":{"attribute":"kind"`, `"show_if":{"attribute":"size"`, "show_if"},
		"status":                {"t", `"draft"`, `"ready"`, "status must be"},
	} {
		d, tp := dict, tmpl
		if c.in == "d" {
			d = strings.Replace(d, c.old, c.new, 1)
		} else {
			tp = strings.Replace(tp, c.old, c.new, 1)
		}
		if d == dict && tp == tmpl {
			t.Fatalf("%s: nothing replaced", name)
		}
		_, problems, err := Parse(files(d, tp))
		if err != nil || !strings.Contains(strings.Join(problems, "\n"), c.want) {
			t.Errorf("%s: want %q, got %v %q", name, c.want, err, problems)
		}
	}
	// A list of several values cannot be a variant.
	multiVariant := strings.Replace(tmpl, `"variant":false,"source":"применение"`, `"variant":true,"source":"применение"`, 1)
	if _, problems, _ := Parse(files(dict, multiVariant)); !strings.Contains(strings.Join(problems, "\n"), "cannot be a variant") {
		t.Errorf("multi_enum variant: %q", problems)
	}
	// One category cannot have two templates.
	_, problems, _ := Parse(files(dict, tmpl, strings.Replace(tmpl, `"code":"one"`, `"code":"two"`, 1)))
	if !strings.Contains(strings.Join(problems, "\n"), "already has template one") {
		t.Errorf("shared category: %q", problems)
	}
}

func TestCheck(t *testing.T) {
	kind := Field{Attribute: Attribute{Code: "kind", Type: TypeEnum, Options: []Option{{Code: "a"}, {Code: "b"}}}, Usage: Usage{Required: true}}
	size := Field{Attribute: Attribute{Code: "size", Type: TypeNumber, Min: "0.5", Max: "100"},
		Usage: Usage{Required: true, ShowIf: &Condition{"kind", []string{"a"}}}}
	tp := Template{Attributes: []Field{kind, size,
		{Attribute: Attribute{Code: "count", Type: TypeInteger}},
		{Attribute: Attribute{Code: "flag", Type: TypeBoolean}},
		{Attribute: Attribute{Code: "note", Type: TypeText}}}}
	type vals = map[string]string
	for _, c := range []struct {
		in, clean vals
		errs      []FieldError
	}{
		{vals{"kind": "a", "size": " 012,500 ", "count": "3.0", "flag": "true", "note": " текст "},
			vals{"kind": "a", "size": "12.5", "count": "3", "flag": "true", "note": "текст"}, nil},
		{vals{"kind": "b", "size": "", "note": "  "}, vals{"kind": "b"}, nil}, // hidden: not required
		{vals{"kind": "b", "size": "5"}, vals{"kind": "b"}, []FieldError{{"size", ReasonNotApplicable}}},
		{vals{}, vals{}, []FieldError{{"kind", ReasonRequired}}},
		{vals{"kind": "a"}, vals{"kind": "a"}, []FieldError{{"size", ReasonRequired}}},
		{vals{"kind": "c"}, vals{}, []FieldError{{"kind", ReasonOption}}},
		{vals{"kind": "a", "size": "0.49"}, vals{"kind": "a"}, []FieldError{{"size", ReasonRange}}},
		{vals{"kind": "a", "size": "100.000001"}, vals{"kind": "a"}, []FieldError{{"size", ReasonRange}}},
		{vals{"kind": "a", "size": "1e3"}, vals{"kind": "a"}, []FieldError{{"size", ReasonNotNumber}}},
		{vals{"kind": "b", "count": "1.5", "flag": "да", "note": "а\nб", "zz": "1", "aa": "1"}, vals{"kind": "b"},
			[]FieldError{{"count", ReasonNotInteger}, {"flag", ReasonNotBoolean}, {"note", ReasonText}, {"aa", ReasonUnknown}, {"zz", ReasonUnknown}}},
	} {
		clean, errs := Check(tp, c.in)
		if !reflect.DeepEqual(clean, c.clean) || !reflect.DeepEqual(errs, c.errs) {
			t.Errorf("%v: got %v %v", c.in, clean, errs)
		}
	}
	for in, want := range map[string]string{"-0": "0", "-05.10": "-5.1", "0.0": "0", "000": "0"} {
		if got, ok := decimal(in); !ok || got != want {
			t.Errorf("decimal(%q) = %q", in, got)
		}
	}
}

func TestCheckGroups(t *testing.T) {
	cores := Attribute{Code: "cores", Type: TypeGroups, Min: "0.5", Max: "1000"}
	for in, want := range map[string]string{
		"3×25+1×16": "3×25+1×16", "3x25 + 1х16": "3×25+1×16", "03*2,50": "3×2.5", "3Х25+1X16+1×10": "3×25+1×16+1×10", "1×16+3×25": "1×16+3×25",
	} {
		if got, reason := cores.normalize(in); got != want || reason != "" {
			t.Errorf("%q: %q %s", in, got, reason)
		}
	}
	for in, want := range map[string]string{
		"25": ReasonGroups, "3×": ReasonGroups, "3×25+": ReasonGroups, "0×25": ReasonGroups, "3×0": ReasonGroups, "3×-5": ReasonGroups, "1.5×25": ReasonGroups,
		"3×25+1×25,0": ReasonGroups, "4×2×0.75": ReasonGroups, "99999×1": ReasonGroups, "3×1.2.3": ReasonGroups, "3×25 1×16": ReasonGroups,
		strings.Repeat("1×1+", 11) + "1×2": ReasonGroups, "3×0.4": ReasonRange, "3×25+1×1000.1": ReasonRange,
	} {
		if got, reason := cores.normalize(in); got != "" || reason != want {
			t.Errorf("%q: %q %s, want %s", in, got, reason, want)
		}
	}
	groups, ok := ParseGroups("3x25+1x16")
	if !ok || !reflect.DeepEqual(groups, []Group{{3, "25"}, {1, "16"}}) {
		t.Errorf("groups: %v", groups)
	}
}

// A condition may name several values: density of every insulation type but one.
func TestCheckConditionList(t *testing.T) {
	tp := Template{Attributes: []Field{
		{Attribute: Attribute{Code: "kind", Type: TypeEnum, Options: []Option{{Code: "a"}, {Code: "b"}, {Code: "c"}}}},
		{Attribute: Attribute{Code: "size", Type: TypeNumber}, Usage: Usage{Required: true, ShowIf: &Condition{"kind", []string{"a", "b"}}}}}}
	for kind, want := range map[string]int{"a": 1, "b": 1, "c": 0, "": 0} {
		if _, errs := Check(tp, map[string]string{"kind": kind}); len(errs) != want {
			t.Errorf("%q: %v", kind, errs)
		}
	}
}

// Every template can be filled in: with each option of each list there is a
// product that passes, and without a required value it does not.
func TestEveryTemplate(t *testing.T) {
	set, _, err := Parse(Files())
	if err != nil {
		t.Fatal(err)
	}
	value := func(a Attribute) string {
		switch a.Type {
		case TypeEnum, TypeMultiEnum:
			return a.Options[0].Code
		case TypeBoolean:
			return "true"
		case TypeText:
			return "ТЕСТ"
		case TypeGroups:
			return "3×" + cmp.Or(a.Min, "1")
		}
		return cmp.Or(a.Min, a.Max, "1")
	}
	for _, ft := range set.templates {
		var tp Template
		for _, f := range ft.Attributes {
			a, _ := set.attribute(f.Attribute)
			tp.Attributes = append(tp.Attributes, Field{a, f.Usage})
		}
		fill := func(fixed, option string) map[string]string {
			v := map[string]string{}
			for _, f := range tp.Attributes {
				if f.ShowIf == nil || slices.Contains(f.ShowIf.In, v[f.ShowIf.Attribute]) {
					v[f.Code] = value(f.Attribute)
					if f.Code == fixed {
						v[f.Code] = option
					}
				}
			}
			return v
		}
		for _, f := range tp.Attributes {
			for _, o := range f.Options {
				if _, errs := Check(tp, fill(f.Code, o.Code)); len(errs) > 0 {
					t.Errorf("%s, %s=%s: %v", ft.Code, f.Code, o.Code, errs)
				}
			}
			v := fill("", "")
			if _, shown := v[f.Code]; !shown || !f.Required {
				continue
			}
			delete(v, f.Code)
			if _, errs := Check(tp, v); !slices.Contains(errs, FieldError{f.Code, ReasonRequired}) {
				t.Errorf("%s: %s can be left out", ft.Code, f.Code)
			}
		}
	}
}

// One plausible product per pilot template passes, and each listed slip is caught.
func TestPilotTemplates(t *testing.T) {
	set, _, err := Parse(Files())
	if err != nil {
		t.Fatal(err)
	}
	type vals = map[string]string
	products := map[string]struct {
		ok   vals
		bad  vals // changes to ok; "" removes a value
		errs []FieldError
	}{
		"drill-bits": {vals{"drill_supply_form": "single", "drill_purpose": "concrete", "drill_diameter_mm": "10", "working_length_mm": "100", "shank_type": "sds_plus"},
			vals{"drill_supply_form": "set", "set_pieces": "1"}, []FieldError{{"drill_diameter_mm", ReasonNotApplicable}, {"working_length_mm", ReasonNotApplicable}, {"set_pieces", ReasonRange}}},
		"screwdrivers": {vals{"power_source": "battery", "battery_voltage_v": "18", "torque_nm": "60", "chuck_type": "keyless", "battery_capacity_ah": "2,0"},
			vals{"power_source": "mains"}, []FieldError{{"battery_voltage_v", ReasonNotApplicable}, {"power_w", ReasonRequired}, {"battery_capacity_ah", ReasonNotApplicable}}},
		"mounting-foams": {vals{"foam_type": "professional", "volume_ml": "750", "foam_yield_l": "65", "season": "winter", "application_temp_min_c": "-10"},
			vals{"volume_ml": "0", "season": ""}, []FieldError{{"volume_ml", ReasonRange}, {"season", ReasonRequired}}},
		"construction-sand": {vals{"sand_type": "river", "grain_size_basis": "fraction", "fraction_min_mm": "0", "fraction_max_mm": "5", "sand_purpose": "concrete"},
			vals{"fraction_max_mm": "", "fineness_modulus": "2.2"}, []FieldError{{"fraction_max_mm", ReasonRequired}, {"fineness_modulus", ReasonNotApplicable}}},
		"cement": {vals{"cement_type": "cem_i", "cement_strength": "m500", "bulk_supply_form": "bagged", "bag_weight_kg": "50"},
			vals{"bag_weight_kg": ""}, []FieldError{{"bag_weight_kg", ReasonRequired}}},
		"bricks": {vals{"brick_material": "ceramic", "brick_purpose": "facing", "length_mm": "250", "width_mm": "120", "height_mm": "65", "strength_passport": "М150"},
			vals{"height_mm": "", "void_percent": "101"}, []FieldError{{"height_mm", ReasonRequired}, {"void_percent", ReasonRange}}},
		"ceramic-tiles": {vals{"tile_type": "porcelain", "length_mm": "600", "width_mm": "600", "thickness_mm": "9", "tile_purpose": "floor", "rectified": "true"},
			vals{"rectified": "да"}, []FieldError{{"rectified", ReasonNotBoolean}}},
		"cables-wires": {vals{"cable_mark": "ВВГнг(А)-LS", "cable_marking": "ВВГнг(А)-LS 3×25+1×16", "core_groups": "3x25+1x16", "conductor_material": "copper"},
			vals{"cable_marking": "", "core_groups": "25"}, []FieldError{{"cable_marking", ReasonRequired}, {"core_groups", ReasonGroups}}},
	}
	seen := 0
	for _, ft := range set.templates {
		p, ok := products[ft.Code]
		if !ok {
			continue // TestEveryTemplate
		}
		seen++
		var tp Template
		for _, f := range ft.Attributes {
			a, _ := set.attribute(f.Attribute)
			tp.Attributes = append(tp.Attributes, Field{a, f.Usage})
		}
		if _, errs := Check(tp, p.ok); len(errs) > 0 {
			t.Errorf("%s: %v", ft.Code, errs)
		}
		for k, v := range p.bad {
			p.ok[k] = v
		}
		if _, errs := Check(tp, p.ok); !reflect.DeepEqual(errs, p.errs) {
			t.Errorf("%s: got %v, want %v", ft.Code, errs, p.errs)
		}
	}
	if seen != len(products) {
		t.Errorf("%d of %d pilot templates found", seen, len(products))
	}
	// Cement in bulk has no bag.
	i := slices.IndexFunc(set.templates, func(x fileTemplate) bool { return x.Code == "cement" })
	var cement Template
	for _, f := range set.templates[i].Attributes {
		a, _ := set.attribute(f.Attribute)
		cement.Attributes = append(cement.Attributes, Field{a, f.Usage})
	}
	if _, errs := Check(cement, vals{"cement_type": "cem_i", "cement_strength": "m500", "bulk_supply_form": "loose"}); len(errs) > 0 {
		t.Errorf("bulk cement: %v", errs)
	}
}

// Show: the text people read, in both languages and in the order of the template.
func TestShow(t *testing.T) {
	tp := Template{Attributes: []Field{
		{Attribute: Attribute{Code: "kind", Type: TypeEnum, NameKK: "Түрі", NameRU: "Вид", Options: []Option{{Code: "a", NameKK: "бір", NameRU: "один"}}}},
		{Attribute: Attribute{Code: "size", Type: TypeNumber, NameKK: "Салмағы", NameRU: "Масса", UnitKK: "т", UnitRU: "тонн"}},
		{Attribute: Attribute{Code: "flag", Type: TypeBoolean, NameKK: "Бар", NameRU: "Есть"}},
		{Attribute: Attribute{Code: "none", Type: TypeText}},
	}}
	got := Show(tp, Values{"flag": "false", "size": "2.5", "kind": "a"})
	want := []Shown{{"kind", "Түрі", "Вид", "один", "бір", "один"}, {"size", "Салмағы", "Масса", "2,5 тонн", "2,5 т", "2,5 тонн"},
		{"flag", "Бар", "Есть", "нет", "жоқ", "нет"}}
	if !reflect.DeepEqual(got, want) {
		t.Errorf("%+v", got)
	}
}

func TestValuesTrim(t *testing.T) {
	got, err := Values{"a_b": "  x ", "empty": " "}.Trim()
	if err != nil || !reflect.DeepEqual(got, Values{"a_b": "x"}) {
		t.Errorf("%v %v", got, err)
	}
	for _, bad := range []Values{{"Bad Code": "x"}, {"ok": strings.Repeat("я", 501)}, {"ok": "a\x00b"}} {
		if _, err := bad.Trim(); err == nil {
			t.Errorf("accepted: %v", bad)
		}
	}
	if v, err := Values(nil).Trim(); v != nil || err != nil {
		t.Error("absent values must stay absent")
	}
}

func TestParseUnitsAndMerges(t *testing.T) {
	set, problems, err := Parse(files(dict, tmpl))
	if err != nil || len(problems) > 0 {
		t.Fatal(err, problems)
	}
	if a, _ := set.attribute("size"); a.UnitCode != "mm" || a.UnitKK != "мм" || a.UnitRU != "мм" {
		t.Fatalf("unit of size: %+v", a)
	}
	for name, c := range map[string]struct{ u, mg, want string }{
		"two base units":    {strings.Replace(units, `"to_base":"0.001"`, `"to_base":"1","base":true`, 1), merges, "the only one"},
		"base unit not 1":   {strings.Replace(units, `"to_base":"1","base":true`, `"to_base":"2","base":true`, 1), merges, "to_base 1"},
		"no base unit":      {strings.Replace(units, `,"base":true`, ``, 1), merges, "has no base unit"},
		"zero factor":       {strings.Replace(units, `"0.001"`, `"0"`, 1), merges, "positive"},
		"repeated symbol":   {strings.Replace(units, `"symbol_ru":"м"`, `"symbol_ru":"мм"`, 1), merges, "unique"},
		"merged code stays": {units, strings.Replace(merges, `"razmer"`, `"kind"`, 1), "still in attributes.json"},
		"merged into none":  {units, strings.Replace(merges, `"to":"size"`, `"to":"weight"`, 1), "not in attributes.json"},
	} {
		_, problems, err := Parse(filesWith(dict, c.u, c.mg, nil, tmpl))
		if err != nil || !strings.Contains(strings.Join(problems, "\n"), c.want) {
			t.Errorf("%s: want %q, got %v %q", name, c.want, err, problems)
		}
	}
}

func TestParseBases(t *testing.T) {
	base := `{"schema":2,"code":"sizes","category":"all","name_kk":"Өлшемдер","name_ru":"Размеры","attributes":[
		{"attribute":"kind","required":true,"filter":"secondary","searchable":false,"variant":false,"source":"вид"},
		{"attribute":"uses","required":false,"filter":"primary","searchable":false,"variant":false,"source":"применение"}]}`
	include := strings.Replace(tmpl, `{"attribute":"kind","required":true,"filter":"primary","searchable":false,"variant":false,"source":"вид"},
		{"attribute":"uses","required":false,"filter":"primary","searchable":false,"variant":false,"source":"применение"},`,
		`{"include":"sizes","override":{"kind":{"filter":"primary"}}},`, 1)
	if include == tmpl {
		t.Fatal("nothing replaced")
	}
	plain, _, _ := Parse(files(dict, tmpl))
	set, problems, err := Parse(filesWith(dict, units, merges, map[string]string{"sizes": base}, include))
	if err != nil || len(problems) > 0 {
		t.Fatal(err, problems)
	}
	// The expanded template is the plain one, field by field.
	if !reflect.DeepEqual(set.templates[0].Attributes, plain.templates[0].Attributes) || !slices.Equal(set.templates[0].Bases, []string{"sizes"}) {
		t.Fatalf("expanded:\n%+v\nwant\n%+v", set.templates[0].Attributes, plain.templates[0].Attributes)
	}
	for name, c := range map[string]struct{ base, tmpl, want string }{
		"unknown set":         {base, strings.Replace(include, `"include":"sizes"`, `"include":"dims"`, 1), "names a base set"},
		"include and field":   {base, strings.Replace(include, `"include":"sizes",`, `"include":"sizes","required":true,`, 1), "nothing else"},
		"override elsewhere":  {base, strings.Replace(include, `"override":{"kind"`, `"override":{"size"`, 1), "not a field of the set"},
		"exclude elsewhere":   {base, strings.Replace(include, `"override":{"kind":{"filter":"primary"}}`, `"exclude":["size"]`, 1), "not a field of the set"},
		"field twice":         {strings.Replace(base, `"source":"применение"}]}`, `"source":"применение"},{"attribute":"size","required":true,"filter":"primary","searchable":false,"variant":true,"source":"размер"}]}`, 1), include, "repeated"},
		"override of a field": {base, strings.Replace(tmpl, `"source":"вид"}`, `"source":"вид","override":{"kind":{}}}`, 1), "belong to an include"},
		"unused set":          {base, tmpl, "no template includes it"},
	} {
		_, problems, err := Parse(filesWith(dict, units, merges, map[string]string{"sizes": c.base}, c.tmpl))
		if err != nil || !strings.Contains(strings.Join(problems, "\n"), c.want) {
			t.Errorf("%s: want %q, got %v %q", name, c.want, err, problems)
		}
	}
	// An excluded field is not in the expanded template.
	ex := strings.Replace(include, `"override":{"kind":{"filter":"primary"}}`, `"exclude":["uses"],"override":{"kind":{"filter":"primary"}}`, 1)
	set, problems, _ = Parse(filesWith(dict, units, merges, map[string]string{"sizes": base}, ex))
	// The dictionary entry it leaves unused is reported as any unused attribute.
	if !slices.Equal(problems, []string{"attribute uses: no template uses it"}) || len(set.templates[0].Attributes) != 2 || set.templates[0].Attributes[1].Attribute != "size" {
		t.Fatalf("exclude: %v %+v", problems, set.templates[0].Attributes)
	}
}

func TestCheckMultiEnum(t *testing.T) {
	a := Attribute{Code: "uses", Type: TypeMultiEnum, Options: []Option{{Code: "x"}, {Code: "y"}, {Code: "z"}}}
	tp := Template{Attributes: []Field{{a, Usage{Required: true, Filter: "primary"}}}}
	for in, want := range map[string]string{"x": "x", "z, x": "x,z", "y,y,x": "x,y", " z ": "z"} {
		if clean, errs := Check(tp, map[string]string{"uses": in}); len(errs) > 0 || clean["uses"] != want {
			t.Errorf("%q: %v %v", in, clean, errs)
		}
	}
	for _, in := range []string{"w", "x,", "x,,y", ",", "x;y", "X"} {
		if _, errs := Check(tp, map[string]string{"uses": in}); !slices.Equal(errs, []FieldError{{"uses", ReasonOption}}) {
			t.Errorf("%q: %v", in, errs)
		}
	}
	if _, errs := Check(tp, map[string]string{}); !slices.Equal(errs, []FieldError{{"uses", ReasonRequired}}) {
		t.Errorf("required: %v", errs)
	}
	a.Options = []Option{{Code: "x", NameKK: "Х", NameRU: "Икс"}, {Code: "y", NameKK: "У", NameRU: "Игрек"}}
	shown := Show(Template{Attributes: []Field{{a, Usage{}}}}, Values{"uses": "x,y"})
	if len(shown) != 1 || shown[0].ValueRU != "Икс, Игрек" || shown[0].ValueKK != "Х, У" {
		t.Errorf("show: %+v", shown)
	}
}

func TestKinds(t *testing.T) {
	if !slices.Equal(Types(), []string{"boolean", "enum", "groups", "integer", "multi_enum", "number", "text"}) {
		t.Fatalf("types: %v", Types())
	}
	for _, tp := range Types() {
		if kinds[tp].Normalize == nil {
			t.Errorf("%s: no Normalize", tp)
		}
	}
	// Only a list of one value controls a condition; text is never a filter.
	if !kinds[TypeEnum].Condition || kinds[TypeMultiEnum].Condition || kinds[TypeMultiEnum].Variant || kinds[TypeText].Filter {
		t.Error("kinds")
	}
	if got := typesWhere(func(k Kind) bool { return k.Number }); !slices.Equal(got, []string{"integer", "number"}) {
		t.Errorf("one number: %v", got)
	}
	if got := typesWhere(func(k Kind) bool { return k.Options }); !slices.Equal(got, []string{"enum", "multi_enum"}) {
		t.Errorf("options: %v", got)
	}
}

func TestMaxLength(t *testing.T) {
	a := Attribute{Code: "mark", Type: TypeText, MaxLength: 5}
	tp := Template{Attributes: []Field{{a, Usage{Filter: "none"}}}}
	if _, errs := Check(tp, map[string]string{"mark": "АБВГД"}); len(errs) > 0 {
		t.Errorf("5 characters: %v", errs)
	}
	if _, errs := Check(tp, map[string]string{"mark": "АБВГДЕ"}); !slices.Equal(errs, []FieldError{{"mark", ReasonText}}) {
		t.Errorf("6 characters: %v", errs)
	}
	text := dict
	for name, c := range map[string]struct{ old, new string }{
		"on a number": {`"unit":"mm"`, `"unit":"mm","max_length":10`},
		"too long":    {`"type":"number","name_kk":"Өлшемі","name_ru":"Размер","unit":"mm","min":"0.50","max":"100"`, `"type":"text","name_kk":"Өлшемі","name_ru":"Размер","max_length":201`},
	} {
		_, problems, _ := Parse(files(strings.Replace(text, c.old, c.new, 1), tmpl))
		if !strings.Contains(strings.Join(problems, "\n"), "max_length is for text only") {
			t.Errorf("%s: %q", name, problems)
		}
	}
}

func TestMissingFeature(t *testing.T) {
	tp := &Template{Attributes: []Field{{Attribute{Code: "uses", Type: TypeMultiEnum}, Usage{}}}}
	for _, c := range []struct{ agent, features, want string }{
		{"QURYLYS-Mobile/1.0", "", "multi_enum"},
		{"QURYLYS-Mobile/1.0", "groups", "multi_enum"},
		{"QURYLYS-Mobile/2.0", "groups, multi_enum", ""},
		{"Mozilla/5.0", "", ""},
	} {
		if got := tp.Missing(c.agent, c.features); got != c.want {
			t.Errorf("%q %q: %q", c.agent, c.features, got)
		}
	}
	var none *Template
	if none.Missing("QURYLYS-Mobile/1.0", "") != "" {
		t.Error("no template")
	}
}
