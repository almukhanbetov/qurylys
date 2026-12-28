package router

// Catalog 2.0, stage 1 (migration 00026): units of measure, base values for
// filters, chosen options as rows, multi_enum and the length limit of text.

import (
	"context"
	"database/sql"
	"encoding/json"
	"errors"
	"fmt"
	"maps"
	"net/http/httptest"
	"slices"
	"strings"
	"testing"

	"github.com/jackc/pgx/v5/pgconn"
	"github.com/pressly/goose/v3"

	"github.com/qurylys/qurylys/backend/internal/auth"
	"github.com/qurylys/qurylys/backend/internal/templates"
	"github.com/qurylys/qurylys/backend/migrations"
)

// refuse runs one statement in a transaction that is rolled back and wants a
// check, foreign key or unique violation (SQLSTATE class 23).
func refuse(t *testing.T, why, query string, args ...any) {
	t.Helper()
	tx, err := testDB.Begin()
	must(err)
	defer func() { must(tx.Rollback()) }()
	_, err = tx.Exec(query, args...)
	var pg *pgconn.PgError
	if !errors.As(err, &pg) || pg.Code[:2] != "23" {
		t.Errorf("%s: want a violation, got %v", why, err)
	}
}

// v2Old covers the characteristics of cards as stored before 00026.
func v2Old() (s string) {
	must(testDB.QueryRow(`SELECT concat(
		(SELECT md5(string_agg(concat_ws('|', id, code, value_type, name_kk, name_ru, unit_kk, unit_ru, min_value, max_value, managed), ',' ORDER BY id)) FROM attributes),
		(SELECT md5(string_agg(concat_ws('|', id, attribute_id, code, name_kk, name_ru, position, is_active), ',' ORDER BY id)) FROM attribute_options),
		(SELECT md5(string_agg(concat_ws('|', product_id, attribute_id, value, value_number), ',' ORDER BY product_id, attribute_id)) FROM product_attribute_values))`).Scan(&s))
	return s
}

// v2Derived covers what 00026 derives from them.
func v2Derived() (s string) {
	must(testDB.QueryRow(`SELECT concat(
		(SELECT md5(string_agg(concat_ws('|', id, unit_code), ',' ORDER BY id)) FROM attributes),
		(SELECT md5(string_agg(concat_ws('|', product_id, attribute_id, value_base), ',' ORDER BY product_id, attribute_id)) FROM product_attribute_values),
		(SELECT md5(string_agg(concat_ws('|', product_id, attribute_id, option_id), ',' ORDER BY product_id, attribute_id, option_id)) FROM product_attribute_options))`).Scan(&s))
	return s
}

func TestCatalogV2Units(t *testing.T) {
	requireDB(t)
	var units, quantities, bases int
	must(testDB.QueryRow(`SELECT count(*), count(DISTINCT quantity), count(*) FILTER (WHERE is_base) FROM measure_units`).Scan(&units, &quantities, &bases))
	if units != 53 || quantities != 37 || bases != 37 {
		t.Fatalf("%d units, %d quantities, %d base units", units, quantities, bases)
	}
	// A second base unit of a quantity, a base unit with a factor, a zero factor.
	refuse(t, "second base", `INSERT INTO measure_units VALUES ('km', 'length', 'км', 'км', 1000, TRUE)`)
	refuse(t, "base factor", `INSERT INTO measure_units VALUES ('xx', 'xx_q', 'x', 'x', 2, TRUE)`)
	refuse(t, "zero factor", `INSERT INTO measure_units VALUES ('xx', 'length', 'x', 'x', 0, FALSE)`)
	refuse(t, "same symbol", `INSERT INTO measure_units VALUES ('mm_2', 'length', 'мм', 'мм', 0.001, FALSE)`)

	// units.json of the templates is the table of the migration, row for row.
	set, problems, err := templates.Parse(templates.Files())
	if err != nil || len(problems) > 0 {
		t.Fatal(err, problems)
	}
	rows, err := testDB.Query(`SELECT code, quantity, symbol_kk, symbol_ru, trim_scale(to_base)::text, is_base FROM measure_units ORDER BY code`)
	must(err)
	defer rows.Close()
	stored := map[string]templates.Unit{}
	for rows.Next() {
		var u templates.Unit
		must(rows.Scan(&u.Code, &u.Quantity, &u.SymbolKK, &u.SymbolRU, &u.ToBase, &u.Base))
		stored[u.Code] = u
	}
	must(rows.Err())
	if len(set.Units()) != len(stored) {
		t.Fatalf("units.json has %d units, measure_units %d", len(set.Units()), len(stored))
	}
	for _, u := range set.Units() {
		if stored[u.Code] != u {
			t.Errorf("unit %s: units.json %+v, measure_units %+v", u.Code, u, stored[u.Code])
		}
	}
}

// Saving a card writes the base values and a row per chosen option; while a
// list of several values exists, 00026 refuses to go down and changes nothing.
func TestCatalogV2CardValues(t *testing.T) {
	productForm(t)
	mod := withPermission(t, auth.PermCatalogModerate)
	ids := map[string]int64{}
	for _, slug := range []string{"drill-bits", "ceramic-tiles", "mounting-foams", "cables-wires"} {
		var created struct{ ID int64 }
		mod.do("POST", "/admin/products", formFields(slug), 201, "", &created)
		ids[slug] = created.ID
	}
	// A drill bit for concrete and metal, sent in another order.
	var options []string
	rows, err := testDB.Query(`SELECT o.code FROM attribute_options o JOIN attributes a ON a.id = o.attribute_id
		WHERE a.code = 'drill_purpose' AND a.value_type = 'multi_enum' ORDER BY o.position`)
	must(err)
	for rows.Next() {
		var c string
		must(rows.Scan(&c))
		options = append(options, c)
	}
	must(rows.Err())
	if len(options) < 2 {
		t.Fatalf("drill_purpose options: %v", options)
	}
	var multi struct{ ID int64 }
	mod.do("POST", "/admin/products", formFields("drill-bits", "characteristics", with(formProducts["drill-bits"].ok, "drill_purpose", options[1]+", "+options[0])), 201, "", &multi)
	var stored string
	must(testDB.QueryRow(`SELECT v.value FROM product_attribute_values v JOIN attributes a ON a.id = v.attribute_id
		WHERE v.product_id = $1 AND a.code = 'drill_purpose'`, multi.ID).Scan(&stored))
	if stored != options[0]+","+options[1] {
		t.Errorf("drill_purpose stored as %q", stored)
	}

	// Every attribute with a unit has its code.
	var unmapped int
	must(testDB.QueryRow(`SELECT count(*) FROM attributes WHERE unit_ru IS NOT NULL AND unit_code IS NULL`).Scan(&unmapped))
	if unmapped != 0 {
		t.Errorf("%d attributes without a unit code", unmapped)
	}
	base := func(product int64, code string) (v sql.NullString) {
		must(testDB.QueryRow(`SELECT v.value_base::text FROM product_attribute_values v JOIN attributes a ON a.id = v.attribute_id
			WHERE v.product_id = $1 AND a.code = $2`, product, code).Scan(&v))
		return
	}
	for _, c := range []struct {
		slug, code, want string
	}{
		{"drill-bits", "drill_diameter_mm", "0.010"}, // 10 mm
		{"ceramic-tiles", "length_mm", "0.600"},      // 600 mm
		{"mounting-foams", "volume_ml", "0.000750"},  // 750 ml in m³
		{"mounting-foams", "foam_yield_l", "0.065"},  // 65 l
	} {
		if got := base(ids[c.slug], c.code); got.String != c.want {
			t.Errorf("%s %s: value_base %q, want %s", c.slug, c.code, got.String, c.want)
		}
	}
	if got := base(ids["cables-wires"], "core_groups"); got.Valid {
		t.Errorf("groups have no base value: %q", got.String)
	}
	// One row per chosen option: one for enum, one per code for multi_enum.
	var rowsN, codes int
	all := []int64{ids["drill-bits"], ids["ceramic-tiles"], ids["mounting-foams"], ids["cables-wires"], multi.ID}
	must(testDB.QueryRow(`SELECT (SELECT count(*) FROM product_attribute_options WHERE product_id = ANY($1)),
		(SELECT COALESCE(sum(cardinality(string_to_array(v.value, ','))), 0) FROM product_attribute_values v JOIN attributes a ON a.id = v.attribute_id
			WHERE v.product_id = ANY($1) AND a.value_type IN ('enum', 'multi_enum'))`, all).Scan(&rowsN, &codes))
	if rowsN == 0 || rowsN != codes {
		t.Errorf("%d option rows for %d chosen options", rowsN, codes)
	}

	// Migrations above 00026 go down first (they hold nothing here), so that
	// the sums compare the same schema; later tests need them back.
	ctx := context.Background()
	goose.SetBaseFS(migrations.FS)
	must(goose.DownToContext(ctx, testDB, ".", 26))
	t.Cleanup(func() { must(goose.UpContext(ctx, testDB, ".")) })
	cards, old, derived := catalogSum(), v2Old(), v2Derived()
	if err := goose.DownToContext(ctx, testDB, ".", 25); err == nil || !strings.Contains(err.Error(), "00026 cannot be rolled back") {
		t.Fatalf("down with multi_enum: %v", err)
	}
	if v, err := goose.GetDBVersionContext(ctx, testDB); err != nil || v != 26 {
		t.Fatalf("version %d %v", v, err)
	}
	if catalogSum() != cards || v2Old() != old || v2Derived() != derived {
		t.Fatal("the refused rollback changed data")
	}
}

// perCard is the number of characteristics of every card.
func perCard() map[int64]int {
	out := map[int64]int{}
	rows, err := testDB.Query(`SELECT product_id, count(*) FROM product_attribute_values GROUP BY product_id`)
	must(err)
	defer rows.Close()
	for rows.Next() {
		var id int64
		var n int
		must(rows.Scan(&id, &n))
		out[id] = n
	}
	must(rows.Err())
	return out
}

// Down and up with cards of all pilot templates, their lists as before
// Catalog 2.0: no card loses a value, 00026 derives the same base values and
// option rows again.
func TestCatalogV2MigrationKeepsData(t *testing.T) {
	productFormSingleLists(t)
	var multi int
	must(testDB.QueryRow(`SELECT count(*) FROM attributes WHERE value_type = 'multi_enum'`).Scan(&multi))
	if multi != 0 {
		t.Fatalf("%d multi_enum attributes: the round trip needs none", multi)
	}
	mod := withPermission(t, auth.PermCatalogModerate)
	for _, slug := range pilotSlugs {
		mod.do("POST", "/admin/products", formFields(slug), 201, "", nil)
	}
	var options int
	must(testDB.QueryRow(`SELECT count(*) FROM product_attribute_options`).Scan(&options))
	if options == 0 {
		t.Fatal("no option rows to compare")
	}

	cards, old, derived, values := catalogSum(), v2Old(), v2Derived(), perCard()
	if len(values) < len(pilotSlugs) {
		t.Fatalf("%d cards with values", len(values))
	}
	ctx := context.Background()
	goose.SetBaseFS(migrations.FS)
	must(goose.DownToContext(ctx, testDB, ".", 25))
	var left sql.NullString
	must(testDB.QueryRow(`SELECT coalesce(to_regclass('measure_units')::text, to_regclass('product_attribute_options')::text)`).Scan(&left))
	if left.Valid {
		t.Errorf("%s left after down", left.String)
	}
	if v2Old() != old || !maps.Equal(perCard(), values) {
		t.Fatal("down changed the characteristics")
	}
	must(goose.UpContext(ctx, testDB, "."))
	if catalogSum() != cards {
		t.Fatal("cards, offers, requests or categories changed")
	}
	if !maps.Equal(perCard(), values) {
		t.Fatalf("values per card: %v, before %v", perCard(), values)
	}
	if v2Old() != old || v2Derived() != derived {
		t.Fatal("up: the values or what is derived from them differ")
	}
}

// A database holding the templates as before Catalog 2.0 (a list that is now
// multi_enum stored as enum): the import of the new files changes nothing and
// says why. A different meaning needs a new code, never a silent change of a
// published version (docs/decisions/catalog-templates.md).
func TestCatalogV2ImportOverOldLists(t *testing.T) {
	productFormSingleLists(t)
	mod := withPermission(t, auth.PermCatalogModerate)
	mod.do("POST", "/admin/products", formFields("drill-bits"), 201, "", nil)
	versions, cards, values := count("attribute_template_versions"), catalogSum(), v2Old()
	rep, err := templates.Import(context.Background(), testDB, pilotFiles(), templates.Options{Apply: true, AllowDraft: true})
	if err == nil || !strings.Contains(strings.Join(rep.Problems, "\n"), "attribute drill_purpose: the type, unit or length limit differs") {
		t.Fatalf("import over old lists: %v %+v", err, rep.Problems)
	}
	if count("attribute_template_versions") != versions || catalogSum() != cards || v2Old() != values {
		t.Fatal("the refused import changed data")
	}
}

// What the database itself refuses; the server checks the same before.
func TestCatalogV2Constraints(t *testing.T) {
	productForm(t)
	var multi, single, text int64
	must(testDB.QueryRow(`INSERT INTO attributes (code, name_kk, name_ru, value_type) VALUES ('t2_purpose', 'Мақсаты', 'Назначение', 'multi_enum') RETURNING id`).Scan(&multi))
	must(testDB.QueryRow(`INSERT INTO attributes (code, name_kk, name_ru, value_type) VALUES ('t2_kind', 'Түрі', 'Вид', 'enum') RETURNING id`).Scan(&single))
	must(testDB.QueryRow(`INSERT INTO attributes (code, name_kk, name_ru, value_type, max_length) VALUES ('t2_mark', 'Таңба', 'Маркировка', 'text', 80) RETURNING id`).Scan(&text))
	var opt, other int64
	must(testDB.QueryRow(`INSERT INTO attribute_options (attribute_id, code, name_kk, name_ru, position) VALUES ($1, 'concrete', 'бетон', 'бетон', 1) RETURNING id`, multi).Scan(&opt))
	must(testDB.QueryRow(`INSERT INTO attribute_options (attribute_id, code, name_kk, name_ru, position) VALUES ($1, 'a', 'а', 'а', 1) RETURNING id`, single).Scan(&other))
	t.Cleanup(func() {
		_, err := testDB.Exec(`DELETE FROM attributes WHERE code LIKE 't2\_%'`)
		must(err)
	})

	refuse(t, "options of text", `INSERT INTO attribute_options (attribute_id, code, name_kk, name_ru, position) VALUES ($1, 'x', 'x', 'x', 1)`, text)
	refuse(t, "length of a number", `INSERT INTO attributes (code, name_kk, name_ru, value_type, max_length) VALUES ('t2_n', 'С', 'Ч', 'number', 10)`)
	refuse(t, "length over 200", `UPDATE attributes SET max_length = 201 WHERE id = $1`, text)
	refuse(t, "unit of text", `UPDATE attributes SET unit_code = 'mm' WHERE id = $1`, text)
	refuse(t, "unit without its text", `INSERT INTO attributes (code, name_kk, name_ru, value_type, unit_code) VALUES ('t2_n', 'С', 'Ч', 'number', 'mm')`)
	refuse(t, "unknown unit", `INSERT INTO attributes (code, name_kk, name_ru, value_type, unit_kk, unit_ru, unit_code) VALUES ('t2_n', 'С', 'Ч', 'number', 'x', 'x', 'parsec')`)

	// A draft template with the list as a condition.
	var tmpl, version int64
	must(testDB.QueryRow(`INSERT INTO attribute_templates (code, name_kk, name_ru) VALUES ('t2-template', 'Т', 'Т') RETURNING id`).Scan(&tmpl))
	must(testDB.QueryRow(`INSERT INTO attribute_template_versions (template_id, version, units) VALUES ($1, 1, '{piece}') RETURNING id`, tmpl).Scan(&version))
	t.Cleanup(func() {
		for _, q := range []string{`DELETE FROM template_attributes WHERE version_id = $1`, `DELETE FROM attribute_template_versions WHERE id = $1`} {
			_, err := testDB.Exec(q, version)
			must(err)
		}
		_, err := testDB.Exec(`DELETE FROM attribute_templates WHERE id = $1`, tmpl)
		must(err)
	})
	_, err := testDB.Exec(`INSERT INTO template_attributes (version_id, attribute_id, position, required) VALUES ($1, $2, 1, TRUE), ($1, $3, 2, TRUE)`, version, single, multi)
	must(err)
	refuse(t, "multi_enum variant", `UPDATE template_attributes SET variant = TRUE WHERE version_id = $1 AND attribute_id = $2`, version, multi)
	refuse(t, "multi_enum condition", `INSERT INTO template_attributes (version_id, attribute_id, position, required, show_if_attribute_id, show_if_options)
		VALUES ($1, $2, 3, FALSE, $3, '{concrete}')`, version, text, multi)
	_, err = testDB.Exec(`INSERT INTO template_attributes (version_id, attribute_id, position, required, show_if_attribute_id, show_if_options)
		VALUES ($1, $2, 3, FALSE, $3, '{a}')`, version, text, single)
	must(err)
	refuse(t, "condition becomes multi_enum", `UPDATE attributes SET value_type = 'multi_enum' WHERE id = $1`, single)

	// Values: an option of another attribute, a base value without a number.
	var product int64
	must(testDB.QueryRow(`INSERT INTO products (category_id, slug, name_kk, name_ru, unit) VALUES ($1, 't2-card', 'Т', 'Т', 'piece') RETURNING id`, categoryID("drill-bits")).Scan(&product))
	t.Cleanup(func() {
		_, err := testDB.Exec(`DELETE FROM products WHERE id = $1`, product)
		must(err)
	})
	_, err = testDB.Exec(`INSERT INTO product_attribute_values (product_id, attribute_id, value) VALUES ($1, $2, 'concrete')`, product, multi)
	must(err)
	_, err = testDB.Exec(`INSERT INTO product_attribute_options VALUES ($1, $2, $3)`, product, multi, opt)
	must(err)
	refuse(t, "option of another attribute", `INSERT INTO product_attribute_options VALUES ($1, $2, $3)`, product, multi, other)
	refuse(t, "option without a value", `INSERT INTO product_attribute_options VALUES ($1, $2, $3)`, product, single, other)
	refuse(t, "base without a number", `UPDATE product_attribute_values SET value_base = 1 WHERE product_id = $1`, product)
	refuse(t, "used option deleted", `DELETE FROM attribute_options WHERE id = $1`, opt)

	// Down refuses while a multi_enum attribute exists.
	ctx := context.Background()
	goose.SetBaseFS(migrations.FS)
	err = goose.DownToContext(ctx, testDB, ".", 25)
	// Migrations above 00026 went down before it refused; later tests need them.
	must(goose.UpContext(ctx, testDB, "."))
	if err == nil {
		t.Fatal("down with a multi_enum attribute")
	}
}

// The types of the registry are exactly those of attributes_type_valid.
func TestCatalogV2TypesMatchDatabase(t *testing.T) {
	requireDB(t)
	var def string
	must(testDB.QueryRow(`SELECT pg_get_constraintdef(oid) FROM pg_constraint WHERE conname = 'attributes_type_valid'`).Scan(&def))
	var stored []string
	for _, part := range strings.Split(def, "'")[1:] {
		if strings.HasPrefix(part, "::") || strings.HasPrefix(part, ",") || strings.HasPrefix(part, ")") || part == "" {
			continue
		}
		stored = append(stored, part)
	}
	slices.Sort(stored)
	if !slices.Equal(stored, templates.Types()) {
		t.Fatalf("attributes_type_valid %v, templates.Types %v", stored, templates.Types())
	}
	refuse(t, "unknown type", `INSERT INTO attributes (code, name_kk, name_ru, value_type) VALUES ('t4_x', 'Х', 'Х', 'float')`)
}

type templateField struct {
	Code      string
	Type      string
	UnitKK    string `json:"unit_kk"`
	UnitRU    string `json:"unit_ru"`
	UnitCode  string `json:"unit_code"`
	Quantity  string
	MaxLength int `json:"max_length"`
	Options   []templates.Option
	Required  bool
	Filter    string
	Variant   bool
}

// The template answer keeps every old field and adds unit_code, quantity,
// max_length and the type multi_enum; an old app is told to update instead of
// being given a field it would show wrong.
func TestCatalogV2TemplateAPI(t *testing.T) {
	pilotCategories(t)
	importTemplates(t, edited(t, "attributes.json", `"code": "strength_passport", "type": "text"`, `"code": "strength_passport", "type": "text", "max_length": 4`),
		templates.Options{Apply: true, AllowDraft: true})
	keepCatalog(t)
	mod := withPermission(t, auth.PermCatalogModerate)
	get := func(slug, agent, features string) (*httptest.ResponseRecorder, []map[string]any, []templateField) {
		r := mod.request("GET", fmt.Sprintf("/categories/%d/template", categoryID(slug)), nil)
		if agent != "" {
			r.Header.Set("User-Agent", agent)
		}
		if features != "" {
			r.Header.Set(templates.FeaturesHeader, features)
		}
		w := mod.send(r)
		var raw struct {
			Data struct{ Attributes []map[string]any }
		}
		var typed struct {
			Data struct{ Attributes []templateField }
		}
		_ = json.Unmarshal(w.Body.Bytes(), &raw)
		_ = json.Unmarshal(w.Body.Bytes(), &typed)
		return w, raw.Data.Attributes, typed.Data.Attributes
	}

	w, raw, fields := get("drill-bits", "", "")
	if w.Code != 200 || len(fields) == 0 {
		t.Fatalf("template: %d %s", w.Code, w.Body.String())
	}
	old := []string{"code", "type", "name_kk", "name_ru", "required", "filter", "searchable", "variant"}
	byCode := map[string]templateField{}
	for i, f := range fields {
		byCode[f.Code] = f
		for _, k := range old {
			if _, ok := raw[i][k]; !ok {
				t.Errorf("%s: no %s in the answer", f.Code, k)
			}
		}
	}
	if f := byCode["drill_purpose"]; f.Type != templates.TypeMultiEnum || len(f.Options) == 0 {
		t.Errorf("drill_purpose: %+v", f)
	}
	if f := byCode["drill_diameter_mm"]; f.UnitCode != "mm" || f.Quantity != "length" || f.UnitRU != "мм" || f.UnitKK != "мм" {
		t.Errorf("drill_diameter_mm: %+v", f)
	}
	_, _, bricks := get("bricks", "", "")
	for _, f := range bricks {
		if f.Code == "strength_passport" && f.MaxLength != 4 {
			t.Errorf("strength_passport: max_length %d", f.MaxLength)
		}
	}
	var stored int
	must(testDB.QueryRow(`SELECT max_length FROM attributes WHERE code = 'strength_passport'`).Scan(&stored))
	if stored != 4 {
		t.Errorf("stored max_length %d", stored)
	}
	// The limit holds on the server.
	p := formProducts["bricks"]
	if got := mod.refused("POST", "/admin/products", formFields("bricks", "characteristics", with(p.ok, "strength_passport", "М1500"))); got["strength_passport"] != templates.ReasonText {
		t.Errorf("max_length: %v", got)
	}
	mod.do("POST", "/admin/products", formFields("bricks"), 201, "", nil)

	// The mobile app: without the feature, a template with multi_enum is refused.
	var env struct{ Error struct{ Code string } }
	for _, c := range []struct {
		slug, agent, features string
		status                int
	}{
		{"drill-bits", "QURYLYS-Mobile/1.0", "", 409},
		{"drill-bits", "QURYLYS-Mobile/1.0", "groups", 409},
		{"drill-bits", "QURYLYS-Mobile/1.1", "groups, multi_enum", 200},
		{"cement", "QURYLYS-Mobile/1.0", "", 200}, // no list of several values
		{"drill-bits", "Mozilla/5.0", "", 200},    // the web pages come with the API
	} {
		w, _, _ := get(c.slug, c.agent, c.features)
		env.Error.Code = ""
		_ = json.Unmarshal(w.Body.Bytes(), &env)
		if w.Code != c.status || (c.status == 409) != (env.Error.Code == "client_update_required") {
			t.Errorf("%s %q %q: %d %s", c.slug, c.agent, c.features, w.Code, w.Body.String())
		}
	}
}
