package router

// Stage 2 of the catalogue: cards and requests filled in by the template of
// their category, units, products without a GTIN (T1), kinds of packs (T13).

import (
	"context"
	"encoding/json"
	"fmt"
	"reflect"
	"strings"
	"testing"

	"github.com/pressly/goose/v3"

	"github.com/qurylys/qurylys/backend/internal/auth"
	"github.com/qurylys/qurylys/backend/internal/templates"
	"github.com/qurylys/qurylys/backend/migrations"
)

type formProduct struct {
	unit string
	ok   m      // valid characteristics
	edit m      // what an edit changes; "" removes
	drop string // a required characteristic
}

// One product per pilot category; invented values, no real goods.
var formProducts = map[string]formProduct{
	"drill-bits":        {"piece", m{"drill_supply_form": "single", "drill_purpose": "concrete", "drill_diameter_mm": "10", "working_length_mm": "100", "shank_type": "sds_plus"}, m{"total_length_mm": "160", "drill_material": "carbide"}, "drill_diameter_mm"},
	"screwdrivers":      {"piece", m{"power_source": "battery", "battery_voltage_v": "18", "torque_nm": "60", "chuck_type": "keyless"}, m{"battery_capacity_ah": "2.5"}, "battery_voltage_v"},
	"mounting-foams":    {"piece", m{"foam_type": "professional", "volume_ml": "750", "foam_yield_l": "65", "season": "winter"}, m{"application_temp_min_c": "-10", "volume_ml": "850"}, "season"},
	"construction-sand": {"m3", m{"sand_type": "river", "grain_size_basis": "fraction", "fraction_min_mm": "0", "fraction_max_mm": "5", "sand_purpose": "concrete"}, m{"moisture_percent": "4"}, "fraction_max_mm"},
	"cement":            {"bag", m{"cement_type": "cem_i", "cement_strength": "m500", "bulk_supply_form": "bagged", "bag_weight_kg": "50"}, m{"bag_weight_kg": "25"}, "bag_weight_kg"},
	"bricks":            {"piece", m{"brick_material": "ceramic", "brick_purpose": "facing", "length_mm": "250", "width_mm": "120", "height_mm": "65", "strength_passport": "М150"}, m{"pieces_per_pallet": "480"}, "height_mm"},
	"ceramic-tiles":     {"m2", m{"tile_type": "porcelain", "length_mm": "600", "width_mm": "600", "thickness_mm": "9", "tile_purpose": "floor"}, m{"rectified": "true"}, "thickness_mm"},
	"cables-wires":      {"m", m{"cable_mark": "ВВГнг(А)-LS", "cable_marking": "ВВГнг(А)-LS 3×25+1×16", "core_groups": "3x25+1x16", "conductor_material": "copper"}, m{"coil_length_m": "100"}, "core_groups"},
}

// productForm loads the pilot templates and removes everything the test creates.
func productForm(t *testing.T) {
	t.Helper()
	pilotCategories(t)
	importTemplates(t, pilotFiles(), templates.Options{Apply: true, AllowDraft: true})
	keepCatalog(t)
}

// productFormSingleLists is productForm with the lists as before Catalog 2.0
// (singleLists), for tests that roll back below 00026.
func productFormSingleLists(t *testing.T) {
	t.Helper()
	pilotCategories(t)
	importTemplates(t, singleLists(pilotFiles()), templates.Options{Apply: true, AllowDraft: true})
	keepCatalog(t)
}

// keepCatalog removes the cards, offers and requests a test makes.
func keepCatalog(t *testing.T) {
	t.Helper()
	var products, requests int64
	must(testDB.QueryRow(`SELECT (SELECT COALESCE(max(id), 0) FROM products), (SELECT COALESCE(max(id), 0) FROM catalog_requests)`).Scan(&products, &requests))
	t.Cleanup(func() { // before the cleanup of pilotCategories
		for _, q := range []string{
			`DELETE FROM offers WHERE product_id > $1`,
			`DELETE FROM catalog_requests WHERE id > $2`,
			`DELETE FROM products WHERE id > $1`,
		} {
			arg := products
			if strings.Contains(q, "$2") {
				q, arg = strings.Replace(q, "$2", "$1", 1), requests
			}
			_, err := testDB.Exec(q, arg)
			must(err)
		}
		// Other tests go down below 00011, whose check does not know the new action.
		_, err := testDB.Exec(`
			ALTER TABLE catalog_events DISABLE TRIGGER catalog_events_append_only;
			DELETE FROM catalog_events WHERE action = 'no_gtin_confirmed';
			ALTER TABLE catalog_events ENABLE TRIGGER catalog_events_append_only;`)
		must(err)
	})
}

type formCard struct {
	cardDTO
	Characteristics map[string]string
	NoGTINReason    *string `json:"no_gtin_reason"`
	Attributes      []templates.Shown
}

func (c *client) formCard(id int64) (v formCard) {
	c.t.Helper()
	c.do("GET", fmt.Sprintf("/admin/products/%d", id), nil, 200, "", &v)
	return
}

// refused returns the characteristics a 400 answer names.
func (c *client) refused(method, path string, body any) (out map[string]string) {
	c.t.Helper()
	w := c.send(c.request(method, path, body))
	var env struct {
		Error struct {
			Code   string
			Fields []templates.FieldError
		}
	}
	must(json.Unmarshal(w.Body.Bytes(), &env))
	if w.Code != 400 || env.Error.Code != "invalid_characteristics" {
		c.t.Fatalf("%s %s: %d %s", method, path, w.Code, w.Body.String())
	}
	out = map[string]string{}
	for _, f := range env.Error.Fields {
		out[f.Code] = f.Reason
	}
	return out
}

func formFields(slug string, kv ...any) m {
	p := formProducts[slug]
	return with(m{"category_id": categoryID(slug), "name_kk": "Тест тауар", "name_ru": "Тестовый товар", "description_kk": "Сипаттама", "description_ru": "Описание", "image_ids": anyPhoto,
		"brand_id": nil, "unit": p.unit, "characteristics": p.ok,
		"gtin": m{"gtin": newGTIN(), "source_kind": "packaging", "source": "ТЕСТ"}}, kv...)
}

func TestCardForm(t *testing.T) {
	productForm(t)
	before := catalogSum()
	mod := withPermission(t, auth.PermCatalogModerate)
	for slug, p := range formProducts {
		t.Run(slug, func(t *testing.T) {
			mod.t = t
			// Refused: a missing required value, a foreign one, a unit of another category.
			if got := mod.refused("POST", "/admin/products", formFields(slug, "characteristics", with2(p.ok, p.drop, nil))); got[p.drop] != templates.ReasonRequired {
				t.Errorf("required: %v", got)
			}
			if got := mod.refused("POST", "/admin/products", formFields(slug, "characteristics", with(p.ok, "made_up", "x"))); got["made_up"] == "" {
				t.Errorf("unknown: %v", got)
			}
			mod.do("POST", "/admin/products", formFields(slug, "unit", "litre"), 400, "unit_not_allowed", nil)

			var created struct{ ID int64 }
			mod.do("POST", "/admin/products", formFields(slug), 201, "", &created)
			c := mod.formCard(created.ID)
			if len(c.Characteristics) != len(p.ok) || len(c.Attributes) != len(p.ok) || c.Unit != p.unit || c.NeedsReview {
				t.Fatalf("created: %+v", c)
			}
			// Edit, save, open again.
			want := map[string]string{}
			for k, v := range c.Characteristics {
				want[k] = v
			}
			for k, v := range p.edit {
				want[k] = v.(string)
			}
			url := fmt.Sprintf("/admin/products/%d", created.ID)
			mod.do("PUT", url, cardEdit(c.cardDTO, "уточнение", "name_kk", "Тест тауар", "characteristics", want), 204, "", nil)
			c = mod.formCard(created.ID)
			if !reflect.DeepEqual(c.Characteristics, want) {
				t.Fatalf("edited: %v, want %v", c.Characteristics, want)
			}
			// A client that does not know characteristics keeps them.
			mod.do("PUT", url, cardEdit(c.cardDTO, "описание", "name_kk", "Тест тауар", "description_ru", "Описание"), 204, "", nil)
			if again := mod.formCard(created.ID); !reflect.DeepEqual(again.Characteristics, want) {
				t.Fatalf("lost: %v", again.Characteristics)
			}
			// The public page shows the text in both languages.
			var pub struct{ Attributes []templates.Shown }
			get(t, fmt.Sprintf("/api/v1/products/%d", created.ID), 200, &pub)
			if len(pub.Attributes) != len(want) || pub.Attributes[0].ValueKK == "" || pub.Attributes[0].Value == "" {
				t.Errorf("public: %+v", pub)
			}
		})
	}
	mod.t = t
	// Numbers are stored for filters, groups in their canonical form.
	var volume float64
	must(testDB.QueryRow(`SELECT v.value_number FROM product_attribute_values v JOIN attributes a ON a.id = v.attribute_id WHERE a.code = 'volume_ml'`).Scan(&volume))
	var cores string
	must(testDB.QueryRow(`SELECT v.value FROM product_attribute_values v JOIN attributes a ON a.id = v.attribute_id WHERE a.code = 'core_groups'`).Scan(&cores))
	if volume != 850 || cores != "3×25+1×16" {
		t.Errorf("stored: %v %q", volume, cores)
	}
	// Existing cards did not change.
	_, err := testDB.Exec(`DELETE FROM products WHERE name_ru = 'Тестовый товар' AND template_version_id IS NOT NULL`)
	must(err)
	if catalogSum() != before {
		t.Error("existing data changed")
	}
}

func TestCardFormCategoryChange(t *testing.T) {
	productForm(t)
	hideRealCards(t)
	mod := withPermission(t, auth.PermCatalogModerate)
	var created struct{ ID int64 }
	mod.do("POST", "/admin/products", formFields("bricks"), 201, "", &created)
	url := fmt.Sprintf("/admin/products/%d", created.ID)
	c := mod.formCard(created.ID)
	move := func(slug string, kv ...any) m {
		return cardEdit(c.cardDTO, "не та категория", append([]any{"category_id", categoryID(slug)}, kv...)...)
	}
	// The values of the old category do not fit the new one.
	if got := mod.refused("PUT", url, move("mounting-foams")); got["brick_material"] == "" || got["volume_ml"] != templates.ReasonRequired {
		t.Errorf("old values: %v", got)
	}
	mod.do("PUT", url, move("cables-wires", "characteristics", formProducts["cables-wires"].ok), 400, "unit_not_allowed", nil)
	mod.do("PUT", url, move("mounting-foams", "characteristics", formProducts["mounting-foams"].ok), 204, "", nil)
	c = mod.formCard(created.ID)
	if c.Characteristics["volume_ml"] != "750" || c.Characteristics["brick_material"] != "" {
		t.Fatalf("moved: %+v", c)
	}
	// A category with subcategories holds no products.
	var parent int64
	must(testDB.QueryRow(`SELECT min(parent_id) FROM categories`).Scan(&parent))
	mod.do("PUT", url, cardEdit(c.cardDTO, "раздел", "category_id", parent), 400, "category_not_leaf", nil)
	mod.do("POST", "/admin/products", formFields("bricks", "category_id", parent), 400, "category_not_leaf", nil)

	// With an offer: missing values may be added, filled-in ones are locked (N3).
	owner, company := verifiedSupplier(t)
	owner.newOffer(company, created.ID, foam("A-1"))
	c = mod.formCard(created.ID)
	vals := m{}
	for k, v := range c.Characteristics {
		vals[k] = v
	}
	mod.do("PUT", url, cardEdit(c.cardDTO, "дополнение", "name_kk", "Тест тауар", "characteristics", with(vals, "volume_ml", "500")), 409, "card_locked", nil)
	mod.do("PUT", url, cardEdit(c.cardDTO, "дополнение", "name_kk", "Тест тауар", "characteristics", with(vals, "curing_time_h", "24")), 204, "", nil)
	if c = mod.formCard(created.ID); c.Characteristics["curing_time_h"] != "24" || c.Characteristics["volume_ml"] != "750" {
		t.Fatalf("filled in: %+v", c)
	}

	// An old card without characteristics stays editable without filling them in.
	var old int64
	must(testDB.QueryRow(`INSERT INTO products (category_id, slug, name_kk, name_ru, unit) VALUES ($1, 't-old-form', 'Ескі', 'Старая', 'litre') RETURNING id`, categoryID("cement")).Scan(&old))
	o := mod.formCard(old)
	mod.do("PUT", fmt.Sprintf("/admin/products/%d", old), cardEdit(o.cardDTO, "описание", "name_kk", "Ескі", "description_ru", "Текст", "characteristics", m{}), 204, "", nil)
	o = mod.formCard(old)
	mod.do("PUT", fmt.Sprintf("/admin/products/%d", old), cardEdit(o.cardDTO, "единица", "name_kk", "Ескі", "unit", "m"), 400, "unit_not_allowed", nil)
}

func TestProductWithoutGTIN(t *testing.T) {
	productForm(t)
	hideRealCards(t)
	mod := withPermission(t, auth.PermCatalogModerate)
	const reason = "Песок отгружают навалом, упаковки и штрихкода нет"
	mod.do("POST", "/admin/products", formFields("cement", "gtin", nil, "no_gtin_reason", reason), 400, "gtin_required", nil)
	mod.do("POST", "/admin/products", formFields("construction-sand", "gtin", nil), 400, "invalid_gtin", nil)
	mod.do("POST", "/admin/products", formFields("construction-sand", "no_gtin_reason", reason), 400, "invalid_no_gtin_reason", nil)
	var created struct{ ID int64 }
	mod.do("POST", "/admin/products", formFields("construction-sand", "gtin", nil, "no_gtin_reason", reason), 201, "", &created)
	c := mod.formCard(created.ID)
	if c.GTIN != nil || c.NoGTINReason == nil || *c.NoGTINReason != reason || c.NeedsReview {
		t.Fatalf("card: %+v", c)
	}
	// It cannot move to a category that needs a GTIN; a GTIN found later replaces the reason.
	mod.do("PUT", fmt.Sprintf("/admin/products/%d", created.ID), cardEdit(c.cardDTO, "категория", "category_id", categoryID("cement"), "unit", "bag",
		"characteristics", formProducts["cement"].ok), 400, "gtin_required", nil)
	mod.do("POST", fmt.Sprintf("/admin/products/%d/gtin", created.ID), m{"version": c.Version, "gtin": newGTIN(), "source_kind": "packaging", "source": "ТЕСТ", "reason": "появился"}, 204, "", nil)
	if c = mod.formCard(created.ID); c.GTIN == nil || c.NoGTINReason != nil {
		t.Fatalf("gtin: %+v", c)
	}

	// A supplier's request: reason, moderator's check, card, public offer.
	owner, company := verifiedSupplier(t)
	f := with2(cardFields(t), "category_id", categoryID("construction-sand"), "unit", "m3", "characteristics", formProducts["construction-sand"].ok,
		"gtin", nil, "gtin_source_kind", nil, "gtin_source", nil, "no_gtin_reason", reason)
	// «GTIN нет» is kept only by its reason (the site and the app ask for it
	// already in a draft, frontend lib/gtin.ts): a draft with neither a GTIN nor a
	// reason is saved but not sent; a saved reason comes back to the form.
	draft := with2(f, "no_gtin_reason", nil)
	id := owner.newRequest(company, draft)
	url := fmt.Sprintf("%s/%d", cr(company), id)
	var saved struct {
		GTIN         *string `json:"gtin"`
		NoGTINReason string  `json:"no_gtin_reason"`
	}
	owner.do("GET", url, nil, 200, "", &saved)
	if saved.GTIN != nil || saved.NoGTINReason != "" {
		t.Fatalf("draft: %+v", saved)
	}
	owner.do("POST", url+"/submit", nil, 400, "invalid_gtin", nil)
	owner.do("PUT", url, f, 204, "", nil)
	owner.do("GET", url, nil, 200, "", &saved)
	if saved.GTIN != nil || saved.NoGTINReason != reason {
		t.Fatalf("saved with the reason: %+v", saved)
	}
	owner.do("PUT", url, draft, 204, "", nil) // an older client sends neither: the reason stays
	owner.do("GET", url, nil, 200, "", &saved)
	if saved.NoGTINReason != reason {
		t.Fatalf("kept: %+v", saved)
	}
	owner.do("POST", url+"/submit", nil, 204, "", nil)
	mod.moderate(id, 1, "approve", "", 409, "gtin_unconfirmed")
	mod.confirm(id, 1, 400, "invalid_gtin")
	mod.do("POST", mod.noGTIN(id), m{"submission_no": 2}, 409, "catalog_request_conflict", nil)
	mod.do("POST", mod.noGTIN(id), m{"submission_no": 1}, 204, "", nil)
	mod.moderate(id, 1, "approve", "", 204, "")
	var r struct {
		reqDTO
		NoGTINConfirmed bool `json:"no_gtin_confirmed"`
		Attributes      []templates.Shown
	}
	owner.do("GET", fmt.Sprintf("%s/%d", cr(company), id), nil, 200, "", &r)
	if r.ProductID == nil || !r.NoGTINConfirmed || len(r.Attributes) != 5 {
		t.Fatalf("request: %+v", r)
	}
	c = mod.formCard(*r.ProductID)
	if c.NoGTINReason == nil || c.Characteristics["fraction_max_mm"] != "5" || c.NeedsReview {
		t.Fatalf("approved: %+v", c)
	}
	offer := owner.newOffer(company, *r.ProductID, m{"seller_sku": "S-1", "vat_status": "with_vat", "pack_size": "", "stock_quantity": "100", "city": "Алматы",
		"retail": lvl(500000, "piece", "1", "1"), "wholesale": nil, "large_wholesale": nil})
	owner.act(company, offer, "publish", owner.offer(company, offer).Version, 204, "")
	var n int
	must(testDB.QueryRow(`SELECT count(*) FROM public_offers WHERE id = $1`, offer).Scan(&n))
	if n != 1 {
		t.Error("the offer is not public")
	}
}

func (c *client) noGTIN(id int64) string { return mod(id) + "/no-gtin" }

func TestRequestForm(t *testing.T) {
	productFormSingleLists(t) // 00026 may go down below
	hideRealCards(t)
	mod := newModerator(t)
	owner, company := verifiedSupplier(t)
	p := formProducts["cement"]
	// A draft may be incomplete or wrong; the submission may not.
	f := with(cardFields(t), "category_id", categoryID("cement"), "unit", "bag", "characteristics", with2(p.ok, "bag_weight_kg", nil))
	id := owner.newRequest(company, f)
	url := fmt.Sprintf("%s/%d", cr(company), id)
	if got := owner.refused("POST", url+"/submit", nil); got["bag_weight_kg"] != templates.ReasonRequired {
		t.Fatalf("submit: %v", got)
	}
	// An older client saves the draft without characteristics: they stay.
	owner.do("PUT", url, with2(f, "characteristics", nil), 204, "", nil)
	owner.do("PUT", url, with(f, "characteristics", with(p.ok, "bag_weight_kg", "50,0"), "unit", "litre"), 204, "", nil)
	owner.do("POST", url+"/submit", nil, 400, "unit_not_allowed", nil)
	owner.do("PUT", url, with(f, "characteristics", with(p.ok, "bag_weight_kg", "50,0")), 204, "", nil)
	owner.do("POST", url+"/submit", nil, 204, "", nil)

	// A newer template does not send a submitted request back.
	importTemplates(t, singleLists(edited(t, "096-cement.json", `"attribute": "additives", "required": false`, `"attribute": "additives", "required": true`)), templates.Options{Apply: true, AllowDraft: true})
	var rev struct {
		Attributes []templates.Shown
		GTINFlag   bool `json:"no_gtin_confirmed"`
	}
	mod.do("GET", fmt.Sprintf("/catalog/moderation/requests/%d", id), nil, 200, "", &rev)
	if len(rev.Attributes) != 4 || rev.GTINFlag {
		t.Fatalf("review: %+v", rev)
	}
	mod.confirm(id, 1, 204, "")
	mod.moderate(id, 1, "approve", "", 204, "")
	var r reqDTO
	owner.do("GET", url, nil, 200, "", &r)
	c := withPermission(t, auth.PermCatalogModerate).formCard(*r.ProductID)
	if c.Characteristics["bag_weight_kg"] != "50" || c.Unit != "bag" {
		t.Fatalf("card: %+v", c)
	}
	// The database keeps what the moderator saw.
	id2 := owner.newRequest(company, with(f, "gtin", newGTIN(), "characteristics", with(p.ok, "additives", "жоқ")))
	owner.do("POST", fmt.Sprintf("%s/%d/submit", cr(company), id2), nil, 204, "", nil)
	if _, err := testDB.Exec(`UPDATE catalog_requests SET characteristics = '{}' WHERE id = $1`, id2); err == nil {
		t.Error("characteristics changed under review")
	}

	// 00026 goes down (no multi_enum here); 00025 (and 00024 below it) refuses
	// while its data exists, and loses nothing.
	goose.SetBaseFS(migrations.FS)
	if err := goose.DownToContext(context.Background(), testDB, ".", 23); err == nil || !strings.Contains(err.Error(), "00025 cannot be rolled back") {
		t.Fatalf("down: %v", err)
	}
	if v, err := goose.GetDBVersionContext(context.Background(), testDB); err != nil || v < 25 {
		t.Fatalf("version %d %v", v, err)
	}
	// Migrations above 00025 went down before it refused; later tests need them.
	must(goose.UpContext(context.Background(), testDB, "."))
}

func TestOfferPackKind(t *testing.T) {
	productForm(t)
	hideRealCards(t)
	mod := withPermission(t, auth.PermCatalogModerate)
	owner, company := verifiedSupplier(t)
	var created struct{ ID int64 }
	mod.do("POST", "/admin/products", formFields("cables-wires"), 201, "", &created)
	cable := m{"seller_sku": "C-1", "vat_status": "with_vat", "pack_size": "100", "pack_kind": "coil", "stock_quantity": "1000", "city": "Алматы",
		"retail": lvl(50000, "piece", "1", "1"), "wholesale": nil, "large_wholesale": nil}
	owner.do("POST", so(company), with(cable, "product_id", created.ID, "pack_kind", "bucket"), 400, "invalid_pack_kind", nil)
	owner.do("POST", so(company), with(cable, "product_id", created.ID, "pack_size", ""), 400, "invalid_pack_size", nil)
	id := owner.newOffer(company, created.ID, cable)
	type packs struct {
		PackKind string `json:"pack_kind"`
		Version  int
		Card     struct{ Packages []string }
	}
	read := func() (v packs) {
		owner.do("GET", fmt.Sprintf("%s/%d", so(company), id), nil, 200, "", &v)
		return
	}
	v := read()
	if v.PackKind != "coil" || strings.Join(v.Card.Packages, ",") != "coil,reel" {
		t.Fatalf("offer: %+v", v)
	}
	url := fmt.Sprintf("%s/%d", so(company), id)
	// Without the field the kind stays; an empty one clears it.
	owner.do("PUT", url, with2(cable, "pack_kind", nil, "version", v.Version, "stock_quantity", "900"), 204, "", nil)
	if v = read(); v.PackKind != "coil" {
		t.Fatalf("lost: %+v", v)
	}
	owner.do("PUT", url, with(cable, "pack_kind", "", "version", v.Version), 204, "", nil)
	if v = read(); v.PackKind != "" {
		t.Fatalf("cleared: %+v", v)
	}
}
