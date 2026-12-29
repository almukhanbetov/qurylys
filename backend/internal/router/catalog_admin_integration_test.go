package router

// The catalog admin taken from KASPIGOODS (variant B, stage B1): who may open
// it, and that it answers from the QURYLYS tables without closed data.

import (
	"fmt"
	"slices"
	"strings"
	"testing"

	"github.com/qurylys/qurylys/backend/internal/auth"
	"github.com/qurylys/qurylys/backend/internal/catalogadmin"
	"github.com/qurylys/qurylys/backend/internal/offers"
)

const ca = "/catalog-admin"

func TestCatalogAdminAccess(t *testing.T) {
	newClient(t).do("GET", ca+"/overview", nil, 401, "unauthorized", nil)
	user, _ := registered(t)
	user.do("GET", ca+"/overview", nil, 403, "forbidden", nil)
	user.do("GET", ca+"/admin/products", nil, 403, "forbidden", nil)
	for _, p := range []string{auth.PermCatalogModerate, auth.PermCatalogCategories, auth.PermCatalogBrands} {
		withPermission(t, p).do("GET", ca+"/overview", nil, 200, "", nil)
	}
	// B1 is read-only: no write routes, the screens of later stages say so.
	mod := withPermission(t, auth.PermCatalogModerate)
	mod.do("POST", ca+"/categories", m{"code": "x"}, 404, "route_not_found", nil)
	mod.do("GET", ca+"/admin/import-jobs", nil, 404, "catalog_admin_stage", nil)
	mod.do("GET", ca+"/admin/products", nil, 200, "", nil)
	mod.do("GET", ca+"/admin/products?limit=201", nil, 400, "invalid_limit", nil)
	mod.do("GET", ca+"/categories?q="+strings.Repeat("я", 101), nil, 400, "invalid_q", nil)
	mod.do("GET", ca+"/admin/products/999999999", nil, 404, "product_not_found", nil)
}

func TestCatalogAdminData(t *testing.T) {
	productForm(t)
	mod := withPermission(t, auth.PermCatalogModerate)

	var o catalogadmin.Overview
	mod.do("GET", ca+"/overview", nil, 200, "", &o)
	var cats, products int
	must(testDB.QueryRow(`SELECT (SELECT count(*) FROM categories WHERE is_active), (SELECT count(*) FROM products)`).Scan(&cats, &products))
	if o.Categories != cats || o.Products != products || o.Units == 0 {
		t.Fatalf("overview %+v, want %d categories, %d products", o, cats, products)
	}

	// The characteristics of a leaf are those of its active template version.
	leaf := categoryID("drill-bits")
	var attrs catalogadmin.CategoryAttributes
	mod.do("GET", fmt.Sprintf(ca+"/categories/%d/attributes?lang=ru", leaf), nil, 200, "", &attrs)
	var want, required int
	must(testDB.QueryRow(`SELECT count(*), count(*) FILTER (WHERE ta.required) FROM category_templates ct
		JOIN attribute_template_versions v ON v.template_id = ct.template_id AND v.status = 'active'
		JOIN template_attributes ta ON ta.version_id = v.id WHERE ct.category_id = $1`, leaf).Scan(&want, &required))
	if want == 0 || attrs.Total != want || attrs.Required != required || len(attrs.Items) != want {
		t.Fatalf("attributes of %d: total %d required %d, want %d %d", leaf, attrs.Total, attrs.Required, want, required)
	}
	var detail catalogadmin.CategoryDetail
	mod.do("GET", fmt.Sprintf(ca+"/categories/%d", leaf), nil, 200, "", &detail)
	if detail.ID != leaf || !detail.IsLeaf || len(detail.Path) == 0 || detail.Path[len(detail.Path)-1].ID != leaf {
		t.Fatalf("category %+v", detail)
	}

	// A card made by the form: its values come back, one per option.
	var created struct{ ID int64 }
	mod.do("POST", "/admin/products", formFields("drill-bits"), 201, "", &created)
	var card catalogadmin.ProductCard
	mod.do("GET", fmt.Sprintf(ca+"/admin/products/%d?lang=kk", created.ID), nil, 200, "", &card)
	var values int
	must(testDB.QueryRow(`SELECT count(*) FROM product_attribute_values v
		LEFT JOIN product_attribute_options po ON po.product_id = v.product_id AND po.attribute_id = v.attribute_id
		WHERE v.product_id = $1`, created.ID).Scan(&values))
	if card.ID != created.ID || card.Name == nil || *card.Name != "Тест тауар" || card.PrimaryCategory.ID != leaf || len(card.Values) != values || len(card.Media) == 0 {
		t.Fatalf("card %+v, want %d values", card, values)
	}

	// A demo card with offers: the lowest retail price is exact, and the card
	// shows only public data (no seller codes, no wholesale tiers).
	var demo, minTiyn int64
	must(testDB.QueryRow(`SELECT o.product_id, min(o.price_tiyn) FROM offers o JOIN companies s ON s.id = o.supplier_company_id
		JOIN products p ON p.id = o.product_id
		WHERE p.is_active AND `+offers.DemoCondition+` GROUP BY o.product_id ORDER BY count(*) DESC, o.product_id LIMIT 1`).Scan(&demo, &minTiyn))
	var list catalogadmin.Page[catalogadmin.ProductListItem]
	mod.do("GET", fmt.Sprintf(ca+"/admin/products?demo=true&limit=200&category=%d", categoryOf(demo)), nil, 200, "", &list)
	var item *catalogadmin.ProductListItem
	for i := range list.Items {
		if list.Items[i].ID == demo {
			item = &list.Items[i]
		}
	}
	if item == nil || item.MinPrice == nil || string(*item.MinPrice) != fmt.Sprintf("%d.%02d", minTiyn/100, minTiyn%100) || !item.IsDemo {
		t.Fatalf("list item of %d: %+v, want min %d tiyn", demo, item, minTiyn)
	}
	w := mod.send(mod.request("GET", fmt.Sprintf(ca+"/admin/products/%d", demo), nil))
	if w.Code != 200 || w.Header().Get("Cache-Control") != "no-store" {
		t.Fatalf("card %d: %d %q", demo, w.Code, w.Header().Get("Cache-Control"))
	}
	rows, err := testDB.Query(`SELECT o.seller_sku FROM offers o WHERE o.product_id = $1 AND o.seller_sku IS NOT NULL`, demo)
	must(err)
	defer rows.Close()
	for rows.Next() {
		var sku string
		must(rows.Scan(&sku))
		if strings.Contains(w.Body.String(), sku) {
			t.Errorf("card %d shows the seller code %q", demo, sku)
		}
	}
	tiers, err := testDB.Query(`SELECT t.price_tiyn FROM offer_price_tiers t JOIN offers o ON o.id = t.offer_id WHERE o.product_id = $1`, demo)
	must(err)
	defer tiers.Close()
	for tiers.Next() {
		var tiyn int64
		must(tiers.Scan(&tiyn))
		if strings.Contains(w.Body.String(), fmt.Sprintf(`"%d.%02d"`, tiyn/100, tiyn%100)) {
			t.Errorf("card %d shows a wholesale price %d", demo, tiyn)
		}
	}
}

func categoryOf(product int64) int64 {
	var c int64
	must(testDB.QueryRow(`SELECT category_id FROM products WHERE id = $1`, product).Scan(&c))
	return c
}

type draftDTO struct {
	ID       int64
	Version  int
	Name     string
	Photos   int     `json:"photo_count"`
	ImageIDs []int64 `json:"image_ids"`
	Data     struct {
		CategoryID int64  `json:"category_id"`
		NameRU     string `json:"name_ru"`
		Unit       string
	}
	CreatedBy string `json:"created_by"`
}

// drafts of new cards (B3, 00029): only catalogue editors keep them, any of
// them may finish one, publication applies every check of a new card and
// takes the photos, and nothing of a draft reaches the catalogue.
func TestProductDrafts(t *testing.T) {
	productForm(t)
	hideRealCards(t)
	t.Cleanup(func() { _, _ = testDB.Exec(`DELETE FROM product_drafts`) })
	mod, other := withPermission(t, auth.PermCatalogModerate), withPermission(t, auth.PermCatalogModerate)
	user, _ := registered(t)
	brands := withPermission(t, auth.PermCatalogBrands)
	const d = "/admin/product-drafts"
	for _, c := range []*client{user, brands} {
		c.do("GET", d, nil, 403, "forbidden", nil)
		c.do("POST", d, m{"data": m{"name_ru": "x"}}, 403, "forbidden", nil)
	}
	newClient(t).do("GET", d, nil, 401, "unauthorized", nil)

	// An unfinished draft: a name and a photo are enough.
	photo := mod.photo()
	var saved struct{ ID, Version int64 }
	mod.do("POST", d, m{"data": m{"name_ru": "  Сверло   черновик "}, "image_ids": []int64{photo}}, 201, "", &saved)
	if saved.Version != 1 {
		t.Fatalf("new draft: %+v", saved)
	}
	path := fmt.Sprintf("%s/%d", d, saved.ID)
	mod.do("POST", d, m{"data": m{"category_id": 999999999}}, 400, "invalid_category", nil)
	mod.do("POST", d, m{"data": m{"unit": "parsec"}}, 400, "invalid_unit", nil)
	mod.do("POST", d, m{"data": m{"name_ru": "x"}, "image_ids": []int64{other.photo()}}, 400, "invalid_images", nil)
	mod.do("POST", d, m{"data": m{"made_up": 1}}, 400, "invalid_body", nil)

	// Another editor sees it and finishes it; an old version is refused.
	full := formFields("drill-bits")
	delete(full, "image_ids")
	other.do("PUT", path, m{"version": 7, "data": full, "image_ids": []int64{photo}}, 409, "draft_conflict", nil)
	incomplete := with(full, "description_kk", "")
	other.do("PUT", path, m{"version": 1, "data": incomplete, "image_ids": []int64{photo}}, 200, "", &saved)
	var got draftDTO
	other.do("GET", path, nil, 200, "", &got)
	if got.Version != 2 || got.Name != "Тестовый товар" || got.Photos != 1 || len(got.ImageIDs) != 1 || got.Data.CategoryID != categoryID("drill-bits") || got.CreatedBy == "" {
		t.Fatalf("draft: %+v", got)
	}
	var list struct{ Items []draftDTO }
	mod.do("GET", d, nil, 200, "", &list)
	if len(list.Items) == 0 || list.Items[0].ID != got.ID {
		t.Fatalf("list: %+v", list.Items)
	}

	// Publication checks the card as a new one; a refusal keeps the draft.
	before := count("products")
	other.do("POST", path+"/publish", m{"version": 2}, 400, "invalid_description_kk", nil)
	other.do("POST", path+"/publish", m{"version": 1}, 409, "draft_conflict", nil)
	other.do("PUT", path, m{"version": 2, "data": full, "image_ids": []int64{photo}}, 200, "", nil)
	var card struct{ ID int64 }
	// The photo was uploaded by mod: other may publish it with the draft.
	other.do("POST", path+"/publish", m{"version": 3}, 201, "", &card)
	other.do("GET", path, nil, 404, "not_found", nil)
	if count("products") != before+1 {
		t.Fatal("publication did not create one card")
	}
	var linked, events, audits int
	must(testDB.QueryRow(`SELECT (SELECT count(*) FROM product_image_links WHERE product_id = $1 AND image_id = $2),
		(SELECT count(*) FROM catalog_events WHERE product_id = $1 AND action = 'card_created' AND details->>'draft_id' = $3),
		(SELECT count(*) FROM audit_events WHERE action LIKE 'catalog.draft_%' AND details->>'draft_id' = $3)`,
		card.ID, photo, fmt.Sprint(saved.ID)).Scan(&linked, &events, &audits))
	if linked != 1 || events != 1 || audits != 3 {
		t.Fatalf("published card: photo %d, event %d, audit %d", linked, events, audits)
	}

	// A deleted draft is gone; a second delete says so.
	var x struct{ ID, Version int64 }
	mod.do("POST", d, m{"data": m{"name_kk": "Жоба"}}, 201, "", &x)
	p2 := fmt.Sprintf("%s/%d", d, x.ID)
	mod.do("DELETE", p2, m{"version": 2}, 409, "draft_conflict", nil)
	mod.do("DELETE", p2, m{"version": 1}, 204, "", nil)
	mod.do("DELETE", p2, m{"version": 1}, 404, "not_found", nil)

	// The catalog admin answers for the new card; drafts are not cards.
	var page catalogadmin.Page[catalogadmin.ProductListItem]
	mod.do("GET", ca+"/admin/products?q=Тестовый&limit=200", nil, 200, "", &page)
	found := false
	for _, it := range page.Items {
		found = found || it.ID == card.ID
	}
	if !found {
		t.Fatal("the published card is not in the catalog admin")
	}
}

func TestCatalogAdminHints(t *testing.T) {
	productForm(t)
	mod := withPermission(t, auth.PermCatalogModerate)
	var created struct{ ID int64 }
	fields := formFields("drill-bits", "brand_id", nil)
	fields["details"] = m{"manufacturer": "Завод Подсказка", "country_code": nil, "mpn": "", "model": "ПК-1",
		"net_weight_g": 1500, "gross_weight_g": nil, "package_length_mm": nil, "package_width_mm": nil, "package_height_mm": nil}
	mod.do("POST", "/admin/products", fields, 201, "", &created)
	var makers catalogadmin.Page[catalogadmin.Manufacturer]
	mod.do("GET", ca+"/manufacturers?q=подсказ", nil, 200, "", &makers)
	if len(makers.Items) != 1 || makers.Items[0].Name != "Завод Подсказка" || makers.Items[0].Products != 1 {
		t.Fatalf("manufacturers: %+v", makers.Items)
	}
	var g struct {
		GTIN string
		Card *catalogadmin.GTINCard
	}
	gt := fields["gtin"].(m)["gtin"].(string)
	mod.do("GET", ca+"/gtin-check?gtin="+gt, nil, 200, "", &g)
	if g.Card == nil || g.Card.ID != created.ID {
		t.Fatalf("gtin check of %s: %+v", gt, g)
	}
	mod.do("GET", ca+"/gtin-check?gtin="+newGTIN(), nil, 200, "", &g)
	if g.Card != nil {
		t.Fatalf("a free GTIN has a card: %+v", g.Card)
	}
	mod.do("GET", ca+"/gtin-check?gtin=12345", nil, 400, "invalid_gtin", nil)
	var card catalogadmin.ProductCard
	mod.do("GET", fmt.Sprintf(ca+"/admin/products/%d", created.ID), nil, 200, "", &card)
	if card.Model == nil || *card.Model != "ПК-1" || card.Manufacturer == nil || *card.Manufacturer != "Завод Подсказка" {
		t.Fatalf("card details: model %v, manufacturer %v", card.Model, card.Manufacturer)
	}
	// B3.1: the details without a KASPIGOODS field, one variant, and only recorded sources.
	if card.ExtraAttributes["net_weight_g"] != float64(1500) || card.ExtraAttributes["gross_weight_g"] != nil {
		t.Fatalf("extra attributes: %v", card.ExtraAttributes)
	}
	if len(card.Variants) != 1 || !card.Variants[0].IsDefault || len(card.Variants[0].Barcodes) != 1 {
		t.Fatalf("variants: %+v", card.Variants)
	}
	kinds := []string{}
	for _, s := range card.Sources {
		kinds = append(kinds, s.Source+"/"+s.Entity)
	}
	if want := []string{"moderator/product", fields["gtin"].(m)["source_kind"].(string) + "/barcodes", "qurylys/media"}; !slices.Equal(kinds, want) {
		t.Fatalf("sources %v, want %v", kinds, want)
	}
}
