package router

import (
	"fmt"
	"net/url"
	"strings"
	"testing"
	"time"
)

type allowedDTO struct {
	ID        int64
	Name      string
	Published bool `json:"is_published"`
}

type companyBrandsDTO struct {
	IsSupplier bool         `json:"is_supplier"`
	Items      []allowedDTO `json:"items"`
	Added      []allowedDTO `json:"added"`
}

// testBrands adds directory brands with unique names (test data only).
func testBrands(t *testing.T, names ...string) (ids []int64, full []string) {
	t.Helper()
	suffix := fmt.Sprintf("ТЕСТ %d", time.Now().UnixNano())
	for i, n := range names {
		name := n + " " + suffix
		var id int64
		must(testDB.QueryRow(`INSERT INTO brands (name, is_published) VALUES ($1, $2) RETURNING id`, name, i != len(names)-1).Scan(&id))
		ids, full = append(ids, id), append(full, name)
	}
	t.Cleanup(func() {
		for _, id := range ids {
			_, _ = testDB.Exec(`UPDATE products SET brand_id = NULL WHERE brand_id = $1 AND NOT EXISTS (SELECT 1 FROM offers o WHERE o.product_id = products.id)`, id)
			_, _ = testDB.Exec(`DELETE FROM company_brands WHERE brand_id = $1`, id)
			_, _ = testDB.Exec(`UPDATE catalog_requests SET brand_id = NULL WHERE brand_id = $1`, id)
			_, _ = testDB.Exec(`DELETE FROM brands WHERE id = $1`, id)
		}
	})
	return ids, full
}

func brandsPath(request int64) string { return fmt.Sprintf("/mrx/requests/%d/brands", request) }

func TestCompanyBrandPermissions(t *testing.T) {
	ids, names := testBrands(t, "Альфа", "Бета", "Гамма", "Скрытый")
	alpha, beta, gamma, hidden := ids[0], ids[1], ids[2], ids[3]
	suffix := names[0][len("Альфа "):]

	owner, _, company := submitted(t)
	req := requestID(t, company)
	mrx := newMRX(t)

	// Only a reviewer: an ordinary user, the company owner and an administrator are refused.
	for _, c := range []*client{func() *client { c, _ := registered(t); return c }(), owner, newAdmin(t)} {
		c.do("GET", "/mrx/brands?q=x", nil, 403, "forbidden", nil)
		c.do("GET", brandsPath(req), nil, 403, "forbidden", nil)
		c.do("POST", brandsPath(req), m{"brand_ids": []int64{alpha}}, 403, "forbidden", nil)
	}
	newClient(t).do("POST", brandsPath(req), m{"brand_ids": []int64{alpha}}, 401, "unauthorized", nil)

	// The search covers the directory, hidden brands included.
	var found []allowedDTO
	mrx.do("GET", "/mrx/brands?q="+url.QueryEscape(suffix), nil, 200, "", &found)
	if len(found) != 4 {
		t.Fatalf("search: %+v", found)
	}

	// Before a permission the supplier cannot choose a brand, by id or by text.
	f := cardFields(t)
	owner.do("POST", cr(company), with2(f, "brand_id", alpha), 403, "brand_not_allowed", nil)
	owner.do("POST", cr(company), with2(f, "brand", names[0]), 403, "brand_not_allowed", nil)
	owner.do("POST", cr(company), with2(f, "brand_id", 999999999), 403, "brand_not_allowed", nil)
	var list []allowedDTO
	owner.do("GET", fmt.Sprintf("/companies/%d/brands", company), nil, 200, "", &list)
	if len(list) != 0 {
		t.Fatalf("allowed before: %+v", list)
	}

	// The reviewer allows: nothing chosen and unknown ids are refused.
	var v companyBrandsDTO
	mrx.do("GET", brandsPath(req), nil, 200, "", &v)
	if !v.IsSupplier || len(v.Items) != 0 {
		t.Fatalf("before: %+v", v)
	}
	mrx.do("POST", brandsPath(req), m{"brand_ids": []int64{}}, 400, "invalid_brand_ids", nil)
	mrx.do("POST", brandsPath(req), m{"brand_ids": []int64{alpha, 999999999}}, 400, "invalid_brand_ids", nil)
	// One brand.
	mrx.do("POST", brandsPath(req), m{"brand_ids": []int64{alpha}}, 200, "", &v)
	if len(v.Added) != 1 || v.Added[0].ID != alpha || len(v.Items) != 1 {
		t.Fatalf("one: %+v", v)
	}
	// Several, one of them allowed before, one repeated, one hidden.
	mrx.do("POST", brandsPath(req), m{"brand_ids": []int64{alpha, beta, beta, hidden}}, 200, "", &v)
	if len(v.Added) != 2 || len(v.Items) != 3 {
		t.Fatalf("several: %+v", v)
	}
	// Again: no duplicates, nothing lost.
	v = companyBrandsDTO{}
	mrx.do("POST", brandsPath(req), m{"brand_ids": []int64{alpha, beta}}, 200, "", &v)
	if len(v.Added) != 0 || len(v.Items) != 3 {
		t.Fatalf("repeat: %+v", v)
	}
	var rows, events int
	must(testDB.QueryRow(`SELECT count(*) FROM company_brands WHERE company_id = $1`, company).Scan(&rows))
	var auditActor int64
	must(testDB.QueryRow(`SELECT count(*), max(actor_user_id) FROM audit_events
		WHERE action = 'verification.brands_allowed' AND company_id = $1`, company).Scan(&events, &auditActor))
	if rows != 3 || events != 2 || auditActor != mrx.me().ID {
		t.Fatalf("rows %d, audit events %d by %d", rows, events, auditActor)
	}
	var logged string
	must(testDB.QueryRow(`SELECT details::text FROM audit_events WHERE action = 'verification.brands_allowed' AND company_id = $1
		ORDER BY id LIMIT 1`, company).Scan(&logged))
	if !strings.Contains(logged, fmt.Sprint(alpha)) || !strings.Contains(logged, names[0]) {
		t.Fatalf("audit details: %s", logged)
	}

	// A permission does not change the public visibility of a brand.
	var published bool
	must(testDB.QueryRow(`SELECT is_published FROM brands WHERE id = $1`, hidden).Scan(&published))
	if published {
		t.Fatal("hidden brand published by a permission")
	}
	get(t, fmt.Sprintf("/api/v1/brands/%d", alpha), 404, nil)

	// The supplier sees its brands; another company does not see them.
	owner.do("GET", fmt.Sprintf("/companies/%d/brands", company), nil, 200, "", &list)
	if len(list) != 3 {
		t.Fatalf("supplier list: %+v", list)
	}
	other, _ := registered(t)
	other.do("GET", fmt.Sprintf("/companies/%d/brands", company), nil, 404, "company_not_found", nil)

	// By id the server writes the name; by text (older apps) any case and spacing.
	var r reqDTO
	idA := owner.newRequest(company, with2(f, "brand_id", alpha, "brand", "подмена"))
	owner.do("GET", fmt.Sprintf("%s/%d", cr(company), idA), nil, 200, "", &r)
	var brandText string
	var brandID *int64
	must(testDB.QueryRow(`SELECT brand, brand_id FROM catalog_requests WHERE id = $1`, idA).Scan(&brandText, &brandID))
	if brandText != names[0] || brandID == nil || *brandID != alpha {
		t.Fatalf("by id: %q %v", brandText, brandID)
	}
	idB := owner.newRequest(company, with2(cardFields(t), "brand", "  "+strings.ToUpper(names[1])))
	must(testDB.QueryRow(`SELECT brand, brand_id FROM catalog_requests WHERE id = $1`, idB).Scan(&brandText, &brandID))
	if brandText != names[1] || brandID == nil || *brandID != beta {
		t.Fatalf("by text: %q %v", brandText, brandID)
	}
	// A brand of the directory that is not permitted: refused, also by a direct request.
	owner.do("POST", cr(company), with2(cardFields(t), "brand_id", gamma), 403, "brand_not_allowed", nil)
	owner.do("PUT", fmt.Sprintf("%s/%d", cr(company), idA), with2(f, "brand_id", gamma), 403, "brand_not_allowed", nil)
	// Another company's brands are not this company's.
	owner2, _, company2 := submitted(t)
	owner2.do("POST", cr(company2), with2(cardFields(t), "brand_id", alpha), 403, "brand_not_allowed", nil)

	// A request saved before permissions keeps its brand while other fields change.
	idOld := owner.newRequest(company, cardFields(t))
	_, err := testDB.Exec(`UPDATE catalog_requests SET brand = 'Старый текст ТЕСТ' WHERE id = $1`, idOld)
	must(err)
	old := cardFields(t)
	owner.do("PUT", fmt.Sprintf("%s/%d", cr(company), idOld), with2(old, "brand", "Старый текст ТЕСТ", "name_ru", "Пена 750 мл исправлено"), 204, "", nil)
	owner.do("GET", fmt.Sprintf("%s/%d", cr(company), idOld), nil, 200, "", &r)
	must(testDB.QueryRow(`SELECT brand, brand_id FROM catalog_requests WHERE id = $1`, idOld).Scan(&brandText, &brandID))
	if r.NameRU != "Пена 750 мл исправлено" || brandText != "Старый текст ТЕСТ" || brandID != nil {
		t.Fatalf("old request: %+v %q %v", r, brandText, brandID)
	}
	// Changing it to another free text is a brand change and is checked.
	owner.do("PUT", fmt.Sprintf("%s/%d", cr(company), idOld), with2(old, "brand", "Другой ТЕСТ"), 403, "brand_not_allowed", nil)
	// No brand stays possible.
	owner.do("PUT", fmt.Sprintf("%s/%d", cr(company), idOld), with2(old, "brand", ""), 204, "", nil)

	// Approval links the card to the chosen brand.
	owner.do("POST", fmt.Sprintf("%s/%d/submit", cr(company), idA), nil, 204, "", nil)
	moderator := newModerator(t)
	moderator.confirm(idA, 1, 204, "")
	moderator.moderate(idA, 1, "approve", "", 204, "")
	var productBrand *int64
	must(testDB.QueryRow(`SELECT p.brand_id FROM products p JOIN catalog_requests r ON r.product_id = p.id WHERE r.id = $1`, idA).Scan(&productBrand))
	if productBrand == nil || *productBrand != alpha {
		t.Fatalf("card brand: %v", productBrand)
	}
	// The card is test data: its GTIN is removed afterwards, as migration tests
	// that go down past 00009 would (see TestVerificationMigrationKeepsData).
	t.Cleanup(func() {
		_, err := testDB.Exec(`UPDATE products SET is_active = FALSE, needs_review = TRUE, gtin = NULL, gtin_source_kind = NULL, gtin_source = NULL,
			gtin_confirmed_at = NULL, gtin_confirmed_by = NULL WHERE id = (SELECT product_id FROM catalog_requests WHERE id = $1)`, idA)
		if err != nil {
			t.Errorf("cleanup: %v", err)
		}
	})

	// A brand with permissions is in use.
	var version int
	must(testDB.QueryRow(`SELECT version FROM brands WHERE id = $1`, beta).Scan(&version))
	withPermission(t, "catalog.brands").do("DELETE", fmt.Sprintf("/admin/brands/%d", beta), m{"version": version}, 409, "brand_in_use", nil)

	// A company without the supplier direction gets no brands.
	buyer, _ := registered(t)
	buyerCompany := buyer.createCompanyAs(true, false)
	buyer.do("POST", ver(buyerCompany), nil, 204, "", nil)
	buyer.upload(ver(buyerCompany)+"/documents?kind=registration", "талон.pdf", pdfFile, 204, "")
	buyer.do("POST", ver(buyerCompany)+"/submit", nil, 204, "", nil)
	mrx.do("POST", brandsPath(requestID(t, buyerCompany)), m{"brand_ids": []int64{alpha}}, 409, "not_supplier", nil)

	// A reviewer may not grant to a company they belong to.
	_, err = testDB.Exec(`INSERT INTO platform_roles (user_id, role) VALUES ($1, 'mrx')`, owner2.me().ID)
	must(err)
	owner2.do("POST", brandsPath(requestID(t, company2)), m{"brand_ids": []int64{alpha}}, 403, "conflict_of_interest", nil)
}
