package router

// «Администрирование → Бренды» (A9): brand details, the logo, the publication
// status on public pages, permissions, and compatibility with the DIDAR import.

import (
	"bytes"
	"context"
	"fmt"
	"image"
	"image/png"
	"net/url"
	"strings"
	"testing"

	"github.com/qurylys/qurylys/backend/internal/auth"
	"github.com/qurylys/qurylys/backend/internal/legacyimport"
)

type brandFull struct {
	ID           int64
	Name         string
	Version      int
	Products     int    `json:"product_count"`
	CategoryID   *int64 `json:"category_id"`
	CategoryRU   string `json:"category_ru"`
	Country      string
	Distributor  string `json:"official_distributor"`
	Aliases      []string
	Certificates []string
	Published    bool `json:"is_published"`
	Logo         *struct {
		ContentType string `json:"content_type"`
		Size        int
		SHA256      string
	}
}

func pngLogo(t *testing.T) []byte {
	t.Helper()
	var b bytes.Buffer
	must(png.Encode(&b, image.NewRGBA(image.Rect(0, 0, 8, 8))))
	return b.Bytes()
}

func (c *client) brand(id int64) brandFull {
	c.t.Helper()
	var b brandFull
	c.do("GET", fmt.Sprintf("/admin/brands/%d", id), nil, 200, "", &b)
	return b
}

func TestBrandAdministration(t *testing.T) {
	hideRealCards(t)
	mgr := withPermission(t, auth.PermCatalogBrands)
	var cat int64
	must(testDB.QueryRow(`SELECT min(id) FROM categories WHERE is_active`).Scan(&cat))

	// Create with every field of the dialog.
	var created struct{ ID int64 }
	mgr.do("POST", "/admin/brands", m{
		"name": "  Админ   Бренд ", "category_id": cat, "country": " Қазақстан ", "official_distributor": "ТОО Тест",
		"aliases": []string{"Admin Brand", "админ бренд", " Admin  Brand "}, "certificates": []string{"СТ РК", "ISO 9001"},
		"is_published": true,
	}, 201, "", &created)
	id := created.ID
	b := mgr.brand(id)
	if b.Name != "Админ Бренд" || b.CategoryID == nil || *b.CategoryID != cat || b.CategoryRU == "" || b.Country != "Қазақстан" ||
		b.Distributor != "ТОО Тест" || strings.Join(b.Aliases, "|") != "Admin Brand" ||
		strings.Join(b.Certificates, "|") != "СТ РК|ISO 9001" || !b.Published || b.Logo != nil || b.Version != 1 {
		t.Fatalf("created: %+v", b)
	}
	// Name only, as before: published by default, empty details.
	var plain struct{ ID int64 }
	mgr.do("POST", "/admin/brands", m{"name": "Админ Простой"}, 201, "", &plain)
	if p := mgr.brand(plain.ID); !p.Published || p.Aliases == nil || len(p.Aliases) != 0 || p.CategoryID != nil {
		t.Fatalf("plain: %+v", p)
	}
	mgr.do("POST", "/admin/brands", m{"name": "Админ Ошибка", "category_id": 999999999}, 400, "invalid_category_id", nil)
	mgr.do("POST", "/admin/brands", m{"name": "Админ Ошибка", "country": strings.Repeat("я", 101)}, 400, "invalid_country", nil)

	// Edit: only sent fields change; an old client's {version, name} keeps the rest.
	mgr.do("PUT", fmt.Sprintf("/admin/brands/%d", id), m{"version": 1, "country": "Ресей", "category_id": nil, "is_published": false}, 200, "", nil)
	b = mgr.brand(id)
	if b.Country != "Ресей" || b.CategoryID != nil || b.Published || b.Distributor != "ТОО Тест" || b.Version != 2 {
		t.Fatalf("edited: %+v", b)
	}
	mgr.do("PUT", fmt.Sprintf("/admin/brands/%d", id), m{"version": 2, "name": "Админ Бренд 2"}, 200, "", nil)
	b = mgr.brand(id)
	if b.Name != "Админ Бренд 2" || b.Country != "Ресей" || len(b.Certificates) != 2 || b.Version != 3 {
		t.Fatalf("renamed: %+v", b)
	}
	mgr.do("PUT", fmt.Sprintf("/admin/brands/%d", id), m{"version": 3}, 200, "", nil) // nothing changed
	mgr.do("PUT", fmt.Sprintf("/admin/brands/%d", id), m{"version": 2, "country": "Поздно"}, 409, "brand_conflict", nil)
	if mgr.brand(id).Version != 3 {
		t.Fatal("an empty edit must not change the version")
	}

	// Logo: real type by content, 3 MB, replace, serve, remove.
	logo := pngLogo(t)
	mgr.upload(fmt.Sprintf("/admin/brands/%d/logo?version=3", id), "logo.png", logo, 200, "")
	mgr.upload(fmt.Sprintf("/admin/brands/%d/logo?version=3", id), "logo.png", logo, 409, "brand_conflict")
	mgr.upload(fmt.Sprintf("/admin/brands/%d/logo?version=4", id), "logo.png", []byte("<svg><script>alert(1)</script></svg>"), 415, "logo_type")
	mgr.upload(fmt.Sprintf("/admin/brands/%d/logo?version=4", id), "logo.jpg", append(logo, make([]byte, 3<<20)...), 413, "logo_too_large")
	b = mgr.brand(id)
	if b.Logo == nil || b.Logo.ContentType != "image/png" || b.Logo.Size != len(logo) || b.Version != 4 {
		t.Fatalf("logo: %+v", b)
	}
	w := mgr.send(mgr.request("GET", fmt.Sprintf("/admin/brands/%d/logo", id), nil))
	if w.Code != 200 || w.Header().Get("Content-Type") != "image/png" || w.Header().Get("X-Content-Type-Options") != "nosniff" ||
		!strings.Contains(w.Header().Get("Content-Security-Policy"), "sandbox") || !bytes.Equal(w.Body.Bytes(), logo) {
		t.Fatalf("serve logo: %d %v", w.Code, w.Header())
	}
	moder := newModerator(t) // reads the directory (BrandPicker), may see the logo
	moder.do("GET", fmt.Sprintf("/admin/brands/%d", id), nil, 200, "", nil)
	if w := moder.send(moder.request("GET", fmt.Sprintf("/admin/brands/%d/logo", id), nil)); w.Code != 200 {
		t.Fatalf("reader logo: %d", w.Code)
	}
	mgr.do("DELETE", fmt.Sprintf("/admin/brands/%d/logo", id), m{"version": 4}, 200, "", nil)
	mgr.do("DELETE", fmt.Sprintf("/admin/brands/%d/logo", id), m{"version": 5}, 404, "logo_not_found", nil)
	mgr.do("GET", fmt.Sprintf("/admin/brands/%d/logo", id), nil, 404, "logo_not_found", nil)
	var logos int
	must(testDB.QueryRow(`SELECT count(*) FROM brand_logos WHERE brand_id = $1`, id).Scan(&logos))
	if logos != 0 || mgr.brand(id).Logo != nil {
		t.Fatal("the removed logo must be gone")
	}

	// Permissions: no catalog.brands, no change; guests get nothing.
	admin := newAdmin(t)
	for _, c := range []*client{admin, moder} {
		c.do("PUT", fmt.Sprintf("/admin/brands/%d", id), m{"version": 5, "country": "Взлом"}, 403, "forbidden", nil)
		c.upload(fmt.Sprintf("/admin/brands/%d/logo?version=5", id), "logo.png", logo, 403, "forbidden")
		c.do("DELETE", fmt.Sprintf("/admin/brands/%d/logo", id), m{"version": 5}, 403, "forbidden", nil)
		c.do("POST", "/admin/brands", m{"name": "Админ Чужой"}, 403, "forbidden", nil)
	}
	newClient(t).do("GET", fmt.Sprintf("/admin/brands/%d/logo", id), nil, 401, "unauthorized", nil)
	if b := mgr.brand(id); b.Country != "Ресей" || b.Version != 5 {
		t.Fatalf("a refused request changed the brand: %+v", b)
	}

	// Audit: changes are journaled, the logo by its hash only.
	var audits, bytesLeaked int
	must(testDB.QueryRow(`SELECT count(*), count(*) FILTER (WHERE length(details::text) > 2000) FROM audit_events
		WHERE action LIKE 'catalog.brand_%' AND details->>'brand_id' = $1`, fmt.Sprint(id)).Scan(&audits, &bytesLeaked))
	if audits < 5 || bytesLeaked != 0 {
		t.Fatalf("audit %d, oversized %d", audits, bytesLeaked)
	}
}

func TestHiddenBrandIsNotPublic(t *testing.T) {
	hideRealCards(t)
	mgr := withPermission(t, auth.PermCatalogBrands)
	var b struct{ ID int64 }
	mgr.do("POST", "/admin/brands", m{"name": "Скрытый Бренд Тест"}, 201, "", &b)
	card := realCard(t, "piece")
	_, err := testDB.Exec(`UPDATE products SET brand_id = $1, is_active = TRUE WHERE id = $2`, b.ID, card)
	must(err)

	var pg pubBrandPage
	get(t, "/api/v1/brands?q="+url.QueryEscape("скрытый бренд"), 200, &pg)
	if pg.Total != 1 {
		t.Fatalf("a published brand with a public card is listed: %+v", pg)
	}
	mgr.do("PUT", fmt.Sprintf("/admin/brands/%d", b.ID), m{"version": 1, "is_published": false}, 200, "", nil)
	get(t, "/api/v1/brands?q="+url.QueryEscape("скрытый бренд"), 200, &pg)
	if pg.Total != 0 {
		t.Fatal("a hidden brand must not be listed")
	}
	get(t, fmt.Sprintf("/api/v1/brands/%d", b.ID), 404, nil)
	var products page
	get(t, fmt.Sprintf("/api/v1/products?brand=%d", b.ID), 200, &products)
	if products.Total != 0 {
		t.Fatal("the catalogue filter must not show a hidden brand")
	}
	_, _, body := rawGet(t, fmt.Sprintf("/products/%d", card))
	if !strings.Contains(body, `"brand_id":null`) || !strings.Contains(body, "Скрытый Бренд Тест") {
		t.Fatalf("the card keeps its brand text without a link: %s", body)
	}
	// Publishing again restores the public page; details never leak.
	mgr.do("PUT", fmt.Sprintf("/admin/brands/%d", b.ID), m{"version": 2, "is_published": true, "country": "Секрет"}, 200, "", nil)
	_, _, body = rawGet(t, fmt.Sprintf("/brands/%d", b.ID))
	if !strings.Contains(body, "Скрытый Бренд Тест") || strings.Contains(body, "Секрет") || strings.Contains(body, "logo") {
		t.Fatalf("public brand: %s", body)
	}
}

// The brand block of the catalogue (A10): published brands with or without
// products and their logos; nothing else about a brand, nothing of a hidden one.
func TestCatalogBrands(t *testing.T) {
	requireDB(t)
	mgr := withPermission(t, auth.PermCatalogBrands)
	var b struct{ ID int64 }
	mgr.do("POST", "/admin/brands", m{"name": "Каталог Бренд Тест", "country": "Секрет", "official_distributor": "Секрет"}, 201, "", &b)
	path := fmt.Sprintf("/brands/%d/logo", b.ID)
	entry := func() (found bool, logo *string) {
		var list []struct {
			ID   int64
			Logo *string
		}
		get(t, "/api/v1/catalog/brands", 200, &list)
		for _, x := range list {
			if x.ID == b.ID {
				return true, x.Logo
			}
		}
		return false, nil
	}
	if ok, logo := entry(); !ok || logo != nil {
		t.Fatalf("a published brand without products is listed: %v %v", ok, logo)
	}
	get(t, "/api/v1"+path, 404, nil)
	logo := pngLogo(t)
	mgr.upload(fmt.Sprintf("/admin/brands/%d/logo?version=1", b.ID), "logo.png", logo, 200, "")
	if ok, v := entry(); !ok || v == nil || len(*v) != 16 {
		t.Fatal("the logo key is listed")
	}
	w := (&client{t: t}).send((&client{t: t}).request("GET", path, nil))
	if w.Code != 200 || !bytes.Equal(w.Body.Bytes(), logo) || w.Header().Get("Content-Type") != "image/png" ||
		w.Header().Get("X-Content-Type-Options") != "nosniff" || w.Header().Get("Cache-Control") != "public, max-age=3600" {
		t.Fatalf("public logo: %d %v", w.Code, w.Header())
	}
	if _, _, body := rawGet(t, "/catalog/brands"); strings.Contains(body, "Секрет") {
		t.Fatal("brand details must stay private")
	}
	mgr.do("PUT", fmt.Sprintf("/admin/brands/%d", b.ID), m{"version": 2, "is_published": false}, 200, "", nil)
	if ok, _ := entry(); ok {
		t.Fatal("a hidden brand must not be listed")
	}
	get(t, "/api/v1"+path, 404, nil)
}

// An imported brand keeps its id and card link when edited; a rollback then
// keeps it as changed after import. Inactive DIDAR brands come in hidden.
func TestImportedBrandEditing(t *testing.T) {
	hideRealCards(t)
	cleanImport(t)
	in := strings.NewReader(`{"id": 501, "name": "DIDAR тест Правка", "is_active": true}` + "\n" +
		`{"id": 502, "name": "DIDAR тест Скрытый", "is_active": false}`)
	batch, err := legacyimport.ImportBrands(context.Background(), testDB, in,
		legacyimport.Options{Apply: true, Enabled: true, IncludeInactive: true})
	must(err)
	var id, hidden int64
	var published bool
	must(testDB.QueryRow(`SELECT target_id FROM import_id_map WHERE source_id = '501'`).Scan(&id))
	must(testDB.QueryRow(`SELECT b.id, b.is_published FROM import_id_map m JOIN brands b ON b.id = m.target_id WHERE m.source_id = '502'`).Scan(&hidden, &published))
	if published {
		t.Fatal("an inactive DIDAR brand must come in hidden")
	}
	card := realCard(t, "piece")
	_, err = testDB.Exec(`UPDATE products SET brand_id = $1 WHERE id = $2`, id, card)
	must(err)

	mgr := withPermission(t, auth.PermCatalogBrands)
	mgr.do("PUT", fmt.Sprintf("/admin/brands/%d", id), m{"version": 1, "country": "Қазақстан", "aliases": []string{"Didar Pravka"}}, 200, "", nil)
	mgr.upload(fmt.Sprintf("/admin/brands/%d/logo?version=2", id), "l.png", pngLogo(t), 200, "")
	var brandID int64
	var mapped int64
	must(testDB.QueryRow(`SELECT brand_id FROM products WHERE id = $1`, card).Scan(&brandID))
	must(testDB.QueryRow(`SELECT target_id FROM import_id_map WHERE source_id = '501'`).Scan(&mapped))
	if brandID != id || mapped != id {
		t.Fatalf("id or link changed: card %d, map %d, brand %d", brandID, mapped, id)
	}
	// The hidden one gets a logo only: still a change after import.
	mgr.upload(fmt.Sprintf("/admin/brands/%d/logo?version=1", hidden), "l.png", pngLogo(t), 200, "")
	rb, err := legacyimport.RollbackBrands(context.Background(), testDB, batch.ID, legacyimport.Options{Apply: true, Enabled: true})
	must(err)
	got := map[int64]string{}
	for _, r := range rb.Results {
		got[r.TargetID] = r.Outcome + ":" + r.Reason
	}
	if got[id] != "kept:linked_to_1_cards" || got[hidden] != "kept:changed_after_import" {
		t.Fatalf("rollback: %v", got)
	}
	_, _ = testDB.Exec(`DELETE FROM brands WHERE id = $1`, hidden)
	_, _ = testDB.Exec(`UPDATE products SET brand_id = NULL WHERE id = $1`, card)
	_, _ = testDB.Exec(`DELETE FROM brands WHERE id = $1`, id)
}
