package router

// Characteristics templates: import (dry run, apply, repeat, new version,
// interface edits kept), the immutability of published versions, and the
// template of a category over the API.

import (
	"context"
	"database/sql"
	"fmt"
	"io/fs"
	"reflect"
	"strings"
	"testing"
	"testing/fstest"

	"github.com/pressly/goose/v3"

	"github.com/qurylys/qurylys/backend/internal/templates"
	"github.com/qurylys/qurylys/backend/migrations"
)

// The slugs of the pilot categories, as on production.
var pilotSlugs = []string{"drill-bits", "screwdrivers", "mounting-foams", "construction-sand", "cement", "bricks", "ceramic-tiles", "cables-wires"}

// pilotCategories makes sure every pilot category exists; the demo seed has some.
func pilotCategories(t *testing.T) {
	t.Helper()
	requireDB(t)
	clear := func() {
		_, err := testDB.Exec(`
			ALTER TABLE attribute_template_versions DISABLE TRIGGER attribute_template_versions_guard;
			ALTER TABLE template_attributes DISABLE TRIGGER template_attributes_guard;
			DELETE FROM category_templates; DELETE FROM template_attributes; DELETE FROM attribute_template_versions;
			DELETE FROM attribute_templates; DELETE FROM attributes;
			DELETE FROM categories WHERE name_ru = 'ТЕСТ шаблоны';
			ALTER TABLE attribute_template_versions ENABLE TRIGGER attribute_template_versions_guard;
			ALTER TABLE template_attributes ENABLE TRIGGER template_attributes_guard;`)
		must(err)
	}
	clear()
	t.Cleanup(clear)
	for _, s := range pilotSlugs {
		_, err := testDB.Exec(`INSERT INTO categories (slug, name_kk, name_ru) VALUES ($1, 'ТЕСТ шаблоны', 'ТЕСТ шаблоны') ON CONFLICT (slug) DO NOTHING`, s)
		must(err)
	}
}

func importTemplates(t *testing.T, fsys fs.FS, opt templates.Options) *templates.Report {
	t.Helper()
	rep, err := templates.Import(context.Background(), testDB, fsys, opt)
	if err != nil {
		t.Fatalf("import: %v %+v", err, rep)
	}
	return rep
}

// edited copies the embedded files with one replacement.
func edited(t *testing.T, name, old, new string) fs.FS {
	t.Helper()
	out := fstest.MapFS{}
	names, _ := fs.Glob(templates.Files(), "*.json")
	for _, n := range names {
		b, err := fs.ReadFile(templates.Files(), n)
		must(err)
		if n == name {
			if strings.Count(string(b), old) == 0 {
				t.Fatalf("%s has no %q", name, old)
			}
			b = []byte(strings.Replace(string(b), old, new, 1))
		}
		out[n] = &fstest.MapFile{Data: b}
	}
	return out
}

func count(table string) (n int) {
	must(testDB.QueryRow(`SELECT count(*) FROM ` + table).Scan(&n))
	return n
}

func categoryID(slug string) (id int64) {
	must(testDB.QueryRow(`SELECT id FROM categories WHERE slug = $1`, slug).Scan(&id))
	return id
}

// catalogSum covers everything the import must not touch.
func catalogSum() (s string) {
	must(testDB.QueryRow(`SELECT concat(
		(SELECT md5(string_agg(p::text, ',' ORDER BY id)) FROM products p), (SELECT md5(string_agg(o::text, ',' ORDER BY id)) FROM offers o),
		(SELECT md5(string_agg(r::text, ',' ORDER BY id)) FROM catalog_requests r), (SELECT md5(string_agg(c::text, ',' ORDER BY id)) FROM categories c))`).Scan(&s))
	return s
}

func TestTemplateImport(t *testing.T) {
	pilotCategories(t)
	before := catalogSum()
	all := templates.Options{Apply: true, AllowDraft: true}

	// Dry run: the full report, nothing written.
	rep := importTemplates(t, templates.Files(), templates.Options{AllowDraft: true})
	if rep.Applied || len(rep.Added) == 0 || count("attributes")+count("attribute_templates") != 0 {
		t.Fatalf("dry run: %+v", rep)
	}
	// Drafts are not loaded without the flag.
	rep = importTemplates(t, templates.Files(), templates.Options{Apply: true})
	if len(rep.Skipped) != len(pilotSlugs) || count("attributes") != 0 {
		t.Fatalf("drafts: %+v", rep)
	}
	// Apply: the same report as the dry run.
	audits := count("audit_events")
	rep = importTemplates(t, templates.Files(), all)
	if !rep.Applied || count("category_templates") != len(pilotSlugs) || count("attribute_templates") != len(pilotSlugs) || count("audit_events") != audits+1 {
		t.Fatalf("apply: %+v", rep)
	}
	// Repeat: no change of any row and no journal entry.
	rep = importTemplates(t, templates.Files(), all)
	if len(rep.Added)+len(rep.Changed)+len(rep.Missing)+len(rep.Conflicts) != 0 || count("audit_events") != audits+1 {
		t.Fatalf("repeat: %+v", rep)
	}
	if catalogSum() != before {
		t.Fatal("cards, offers, requests or categories changed")
	}

	// A changed template is a new version; the old one stays readable as it was.
	var v1 int64
	must(testDB.QueryRow(`SELECT v.id FROM attribute_template_versions v JOIN attribute_templates t ON t.id = v.template_id WHERE t.code = 'cement'`).Scan(&v1))
	old, err := templates.Load(context.Background(), testDB, v1)
	must(err)
	values := map[string]string{"cement_type": "cem_i", "cement_strength": "m500", "bulk_supply_form": "bagged", "bag_weight_kg": "50"}
	if _, errs := templates.Check(old, values); len(errs) > 0 {
		t.Fatalf("values: %v", errs)
	}
	next := edited(t, "096-cement.json", `{"attribute": "additives", "required": false`, `{"attribute": "additives", "required": true`)
	rep = importTemplates(t, next, all)
	if len(rep.Changed) != 1 || !strings.Contains(rep.Changed[0], "cement: version 2") {
		t.Fatalf("new version: %+v", rep)
	}
	again, err := templates.Load(context.Background(), testDB, v1)
	must(err)
	if again.Version != 1 || !reflect.DeepEqual(again, old) {
		t.Fatalf("version 1 changed:\n%v\n%v", old, again)
	}
	if _, errs := templates.Check(again, values); len(errs) > 0 {
		t.Fatalf("an old card broke: %v", errs)
	}
	owner, _ := registered(t)
	var got templates.Template
	owner.do("GET", fmt.Sprintf("/categories/%d/template", categoryID("cement")), nil, 200, "", &got)
	if _, errs := templates.Check(got, values); got.Version != 2 || len(errs) != 1 || errs[0].Code != "additives" {
		t.Fatalf("active version: %d %v", got.Version, errs)
	}

	// A renamed attribute is updated in place; a new type is refused as a whole.
	rep = importTemplates(t, edited(t, "attributes.json", `"name_ru": "Крутящий момент"`, `"name_ru": "Крутящий момент (макс.)"`), templates.Options{AllowDraft: true})
	if !strings.Contains(strings.Join(rep.Changed, ","), "attribute torque_nm") {
		t.Fatalf("rename: %+v", rep)
	}
	rep, err = templates.Import(context.Background(), testDB, edited(t, "attributes.json", `"code": "torque_nm", "type": "number"`, `"code": "torque_nm", "type": "integer"`), all)
	if err == nil || len(rep.Problems) != 1 || rep.Applied {
		t.Fatalf("type change: %v %+v", err, rep)
	}

	// Edited in the interface: reported and kept, versions included.
	_, err = testDB.Exec(`UPDATE attributes SET name_ru = 'Правка', managed = 'manual' WHERE code = 'torque_nm'; UPDATE attribute_templates SET managed = 'manual' WHERE code = 'cement'`)
	must(err)
	versions := count("attribute_template_versions")
	rep = importTemplates(t, templates.Files(), all)
	var name string
	must(testDB.QueryRow(`SELECT name_ru FROM attributes WHERE code = 'torque_nm'`).Scan(&name))
	if strings.Join(rep.Conflicts, ",") != "attribute torque_nm,template cement" || name != "Правка" || count("attribute_template_versions") != versions {
		t.Fatalf("manual edits: %+v %s", rep, name)
	}
}

func TestTemplateImportCategories(t *testing.T) {
	pilotCategories(t)
	all := templates.Options{Apply: true, AllowDraft: true}
	refused := func(fsys fs.FS, want string) {
		t.Helper()
		rep, err := templates.Import(context.Background(), testDB, fsys, all)
		if err == nil || !strings.Contains(strings.Join(rep.Problems, ","), want) || count("attributes") != 0 {
			t.Fatalf("want %q: %v %+v", want, err, rep)
		}
	}
	refused(edited(t, "191-cables-wires.json", `["cables-wires"]`, `["no-such-category"]`), "no-such-category does not exist")
	var child int64
	must(testDB.QueryRow(`INSERT INTO categories (slug, name_kk, name_ru, parent_id) VALUES ('templates-child', 'ТЕСТ шаблоны', 'ТЕСТ шаблоны', $1) RETURNING id`, categoryID("cables-wires")).Scan(&child))
	refused(templates.Files(), "cables-wires is inactive or has subcategories")
	_, err := testDB.Exec(`DELETE FROM categories WHERE id = $1`, child)
	must(err)

	importTemplates(t, templates.Files(), all)
	// A category linked to another template by hand is left alone.
	_, err = testDB.Exec(`UPDATE category_templates SET template_id = (SELECT id FROM attribute_templates WHERE code = 'cement') WHERE category_id = $1`, categoryID("bricks"))
	must(err)
	if rep := importTemplates(t, templates.Files(), all); len(rep.Conflicts) != 1 || !strings.Contains(rep.Conflicts[0], "bricks has template cement") {
		t.Fatalf("link: %+v", rep)
	}
}

func TestCategoryTemplateAPI(t *testing.T) {
	pilotCategories(t)
	importTemplates(t, templates.Files(), templates.Options{Apply: true, AllowDraft: true})
	path := func(id int64) string { return fmt.Sprintf("/categories/%d/template", id) }
	get(t, "/api/v1"+path(categoryID("cement")), 401, nil)
	user, _ := registered(t)
	for _, slug := range pilotSlugs {
		var got templates.Template
		user.do("GET", path(categoryID(slug)), nil, 200, "", &got)
		if got.Version != 1 || got.Code != slug || len(got.Units) == 0 || len(got.Attributes) == 0 {
			t.Errorf("%s: %+v", slug, got)
		}
	}
	var got *templates.Template
	user.do("GET", path(categoryID("screwdrivers")), nil, 200, "", &got)
	if v := got.Attributes[1]; v.Code != "battery_voltage_v" || v.UnitRU != "В" || v.ShowIf == nil || strings.Join(v.ShowIf.In, ",") != "battery" || len(got.Attributes[0].Options) != 2 {
		t.Errorf("fields: %+v", got.Attributes)
	}
	got = nil
	user.do("GET", path(categoryID("cables-wires")), nil, 200, "", &got)
	clean, errs := templates.Check(*got, map[string]string{"cable_mark": "ВВГнг(А)-LS", "cable_marking": "ВВГнг(А)-LS 3х25+1х16",
		"core_groups": "3х25 + 1х16", "conductor_material": "copper"})
	if len(errs) > 0 || clean["core_groups"] != "3×25+1×16" || clean["cable_marking"] != "ВВГнг(А)-LS 3х25+1х16" {
		t.Errorf("cable: %v %v", clean, errs)
	}
	// No template: null, the form works without characteristics.
	var plain int64
	must(testDB.QueryRow(`INSERT INTO categories (slug, name_kk, name_ru) VALUES ('templates-plain', 'ТЕСТ шаблоны', 'ТЕСТ шаблоны') RETURNING id`).Scan(&plain))
	got = nil
	user.do("GET", path(plain), nil, 200, "", &got)
	if got != nil {
		t.Errorf("no template: %+v", got)
	}
	user.do("GET", path(1<<40), nil, 404, "category_not_found", nil)
	user.do("GET", "/categories/x/template", nil, 400, "invalid_id", nil)
}

func TestTemplateVersionsImmutable(t *testing.T) {
	pilotCategories(t)
	importTemplates(t, templates.Files(), templates.Options{Apply: true, AllowDraft: true})
	for _, q := range []string{
		`UPDATE attribute_template_versions SET units = ARRAY['kg']`,
		`UPDATE attribute_template_versions SET status = 'draft', published_at = NULL`,
		`DELETE FROM attribute_template_versions`,
		`UPDATE template_attributes SET required = NOT required`,
		`DELETE FROM template_attributes`,
		`UPDATE attributes SET value_type = 'text' WHERE code = 'cement_type'`,
		`UPDATE attributes SET code = 'renamed' WHERE code = 'cement_type'`,
		`DELETE FROM attributes WHERE code = 'cement_type'`,
		`DELETE FROM attribute_options WHERE code = 'cem_i'`,
		`UPDATE attribute_options SET code = 'cem_x' WHERE code = 'cem_i'`,
		`INSERT INTO attribute_options (attribute_id, code, name_kk, name_ru, position) SELECT id, 'x', 'x', 'x', 1 FROM attributes WHERE code = 'bag_weight_kg'`,
		`INSERT INTO attribute_template_versions (template_id, version, units) SELECT id, 9, ARRAY['bucket'] FROM attribute_templates WHERE code = 'cement'`,
	} {
		if _, err := testDB.Exec(q); err == nil {
			t.Errorf("allowed: %s", q)
		}
	}
	// A draft is free to edit and to drop; it is published only with attributes.
	tx, err := testDB.Begin()
	must(err)
	defer func() { _ = tx.Rollback() }()
	var draft int64
	must(tx.QueryRow(`INSERT INTO attribute_template_versions (template_id, version, units) SELECT id, 2, ARRAY['bag'] FROM attribute_templates WHERE code = 'cement' RETURNING id`).Scan(&draft))
	run := func(q string) error {
		_, err := tx.Exec(`SAVEPOINT s`)
		must(err)
		if _, err = tx.Exec(q, draft); err != nil {
			_, back := tx.Exec(`ROLLBACK TO s`)
			must(back)
		}
		return err
	}
	publish := `UPDATE attribute_template_versions SET status = 'active', published_at = now() WHERE id = $1`
	if run(publish) == nil {
		t.Error("an empty draft was published")
	}
	must(run(`INSERT INTO template_attributes (version_id, attribute_id, position, required) SELECT $1, id, 1, TRUE FROM attributes WHERE code = 'cement_type'`))
	conditional := `INSERT INTO template_attributes (version_id, attribute_id, position, required, show_if_attribute_id, show_if_options)
		SELECT $1, a.id, 2, TRUE, s.id, %s FROM attributes a, attributes s WHERE a.code = 'bag_weight_kg' AND s.code = 'cement_type'`
	if run(fmt.Sprintf(conditional, `ARRAY['cem_i', 'nope']`)) == nil || run(fmt.Sprintf(conditional, `ARRAY[]::text[]`)) == nil {
		t.Error("a condition with an unknown option or without options")
	}
	must(run(fmt.Sprintf(conditional, `ARRAY['cem_i', 'cem_ii']`)))
	must(run(`UPDATE template_attributes SET required = FALSE WHERE version_id = $1`))
	if run(publish) == nil {
		t.Error("two active versions")
	}
	must(run(`DELETE FROM attribute_template_versions WHERE id = $1`))
	// An option can be hidden from new cards.
	if _, err := tx.Exec(`UPDATE attribute_options SET is_active = FALSE WHERE code = 'cem_v'`); err != nil {
		t.Error(err)
	}
}

// 00023 down and up on a database with cards, offers and requests: nothing else changes.
func TestTemplateMigrationKeepsData(t *testing.T) {
	pilotCategories(t)
	// Without the unit "set": 00024 refuses to go down while a template uses it.
	importTemplates(t, edited(t, "001-drill-bits.json", `["piece", "set"]`, `["piece"]`), templates.Options{Apply: true, AllowDraft: true})
	before := catalogSum()
	ctx := context.Background()
	goose.SetBaseFS(migrations.FS)
	must(goose.DownToContext(ctx, testDB, ".", 22))
	var left sql.NullString
	must(testDB.QueryRow(`SELECT to_regclass('attributes')::text`).Scan(&left))
	if left.Valid {
		t.Error("tables left after down")
	}
	must(goose.UpContext(ctx, testDB, "."))
	if catalogSum() != before {
		t.Fatal("data changed")
	}
}
