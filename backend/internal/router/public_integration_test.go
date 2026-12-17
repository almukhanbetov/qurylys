package router

import (
	"fmt"
	"net/http"
	"net/http/httptest"
	"net/url"
	"strings"
	"testing"
)

// rawGet returns status, Cache-Control and body of an anonymous GET.
func rawGet(t *testing.T, path string) (int, string, string) {
	t.Helper()
	w := httptest.NewRecorder()
	testRouter.ServeHTTP(w, httptest.NewRequest(http.MethodGet, "/api/v1"+path, nil))
	return w.Code, w.Header().Get("Cache-Control"), w.Body.String()
}

type pubBrandPage struct {
	Items []struct {
		ID       int64
		Name     string
		Products int `json:"product_count"`
	}
	Total int
}

func TestPublicBrands(t *testing.T) {
	hideRealCards(t)
	var brand, empty int64
	must(testDB.QueryRow(`INSERT INTO brands (name) VALUES ('Публичный Бренд') RETURNING id`).Scan(&brand))
	must(testDB.QueryRow(`INSERT INTO brands (name) VALUES ('Бренд Без Товаров') RETURNING id`).Scan(&empty))
	shown, blocked, unlinked := realCard(t, "piece"), realCard(t, "piece"), realCard(t, "piece")
	_, err := testDB.Exec(`UPDATE products SET brand_id = $1 WHERE id IN ($2, $3)`, brand, shown, blocked)
	must(err)
	_, err = testDB.Exec(`UPDATE products SET blocked_at = now(), block_reason = 'тест', blocked_by = 1 WHERE id = $1`, blocked)
	must(err)
	// The same text without a link is not merged into the brand.
	_, err = testDB.Exec(`UPDATE products SET brand = 'Публичный Бренд' WHERE id = $1`, unlinked)
	must(err)

	var pg pubBrandPage
	get(t, "/api/v1/brands?q="+url.QueryEscape("публичный"), 200, &pg)
	if pg.Total != 1 || pg.Items[0].ID != brand || pg.Items[0].Products != 1 {
		t.Fatalf("brands: %+v", pg)
	}
	get(t, "/api/v1/brands?q="+url.QueryEscape("без товаров"), 200, &pg)
	if pg.Total != 0 {
		t.Fatal("a brand without public cards must not be listed")
	}
	get(t, fmt.Sprintf("/api/v1/brands/%d", empty), 404, nil)
	get(t, "/api/v1/brands?page=0", 400, nil)
	_, _, body := rawGet(t, fmt.Sprintf("/brands/%d", brand))
	if strings.Contains(body, "version") || strings.Contains(body, "unlinked") {
		t.Fatalf("public brand leaks admin fields: %s", body)
	}

	// Catalogue filter: only the linked, public card.
	var products page
	get(t, fmt.Sprintf("/api/v1/products?brand=%d", brand), 200, &products)
	if products.Total != 1 || products.Items[0].ID != shown {
		t.Fatalf("brand filter: %+v", products)
	}
	get(t, "/api/v1/products?brand=abc", 400, nil)
	var detail struct {
		BrandID *int64 `json:"brand_id"`
		Brand   *string
	}
	get(t, fmt.Sprintf("/api/v1/products/%d", shown), 200, &detail)
	if detail.BrandID == nil || *detail.BrandID != brand {
		t.Fatalf("product brand link: %+v", detail)
	}
	get(t, fmt.Sprintf("/api/v1/products/%d", unlinked), 200, &detail)
	if detail.BrandID != nil {
		t.Fatal("an unlinked text brand has no brand page")
	}

	// Hiding the last public card hides the brand.
	_, err = testDB.Exec(`UPDATE products SET is_active = FALSE WHERE id = $1`, shown)
	must(err)
	get(t, fmt.Sprintf("/api/v1/brands/%d", brand), 404, nil)
}

// publicSupplier makes a verified supplier with the given name and city.
func publicSupplier(t *testing.T, name, city string) (*client, int64) {
	owner, _ := registered(t)
	var x struct{ ID int64 }
	owner.do("POST", "/companies", with(company(), "name", name, "city", city), 201, "", &x)
	owner.do("POST", ver(x.ID), nil, 204, "", nil)
	owner.upload(ver(x.ID)+"/documents?kind=registration", "талон.pdf", pdfFile, 204, "")
	owner.do("POST", ver(x.ID)+"/submit", nil, 204, "", nil)
	newMRX(t).decide(requestID(t, x.ID), 1, "approve", "", 204, "")
	return owner, x.ID
}

type pubSupplierPage struct {
	Items []struct {
		ID       int64
		Name     string
		City     *string
		Verified bool
	}
	Total  int
	Cities []string
}

func TestPublicSuppliers(t *testing.T) {
	owner, id := publicSupplier(t, "ТОО Публичный Поставщик", "Шымкент")
	_, hidden := publicSupplier(t, "ТОО Публичный Покупатель", "Шымкент")
	_, err := testDB.Exec(`UPDATE companies SET is_supplier = FALSE WHERE id = $1`, hidden)
	must(err)
	unverified, _ := registered(t)
	draft := unverified.createCompany()

	var pg pubSupplierPage
	get(t, "/api/v1/suppliers?q="+url.QueryEscape("публичный"), 200, &pg)
	if pg.Total != 1 || pg.Items[0].ID != id || !pg.Items[0].Verified || *pg.Items[0].City != "Шымкент" {
		t.Fatalf("suppliers: %+v", pg)
	}
	get(t, "/api/v1/suppliers?city="+url.QueryEscape("Шымкент"), 200, &pg)
	if pg.Total != 1 || !strings.Contains(strings.Join(pg.Cities, ","), "Шымкент") {
		t.Fatalf("city filter: %+v", pg)
	}
	get(t, "/api/v1/suppliers?city="+url.QueryEscape("Нигде"), 200, &pg)
	if pg.Total != 0 {
		t.Fatal("city filter must be exact")
	}
	// Demo, unverified and buyer-only companies are not public.
	var demo int64
	must(testDB.QueryRow(`SELECT min(id) FROM companies WHERE is_demo`).Scan(&demo))
	for _, x := range []int64{demo, draft, hidden, 999999999} {
		get(t, fmt.Sprintf("/api/v1/suppliers/%d", x), 404, nil)
	}
	get(t, "/api/v1/suppliers", 200, &pg)
	for _, it := range pg.Items {
		if it.ID == demo || it.ID == draft || it.ID == hidden {
			t.Fatalf("not a public supplier: %d", it.ID)
		}
	}

	// Only the agreed fields; never cached.
	for _, path := range []string{"/suppliers", fmt.Sprintf("/suppliers/%d", id)} {
		code, cache, body := rawGet(t, path)
		if code != 200 || cache != "no-store" {
			t.Fatalf("%s: %d %q", path, code, cache)
		}
		for _, leak := range []string{"bin", "address", "phone", "representative", "email", "@example.kz", "document", "comment", "member", "price", "verification_", "submission"} {
			if strings.Contains(strings.ToLower(body), leak) {
				t.Fatalf("%s leaks %q: %s", path, leak, body)
			}
		}
	}

	// Losing the verification removes the company at once.
	d := details(owner, id)
	d["legal_address"] = "ул. Новая, 1"
	owner.do("PUT", fmt.Sprintf("/companies/%d", id), d, 204, "", nil)
	get(t, fmt.Sprintf("/api/v1/suppliers/%d", id), 404, nil)
	get(t, "/api/v1/suppliers?q="+url.QueryEscape("публичный"), 200, &pg)
	if pg.Total != 0 {
		t.Fatal("an unverified company must disappear from the list")
	}
}

type supplierDTO struct {
	ID             int64
	Name           string
	CommercialName *string `json:"commercial_name"`
	Region         *struct{ Code string }
	IsNew          bool `json:"is_new"`
	ProductCount   int  `json:"product_count"`
	Delivery       bool
}

type supplierFilters struct {
	Suppliers, New, Products int
	Regions                  []struct {
		Code  string
		Count int
	}
	Cities []struct {
		City, Region string
		Count        int
	}
	Categories []struct {
		Slug  string
		Count int
	}
}

// A13: filters, search, sorting and counts of the public supplier list.
func TestPublicSupplierFilters(t *testing.T) {
	testKATO(t)
	var rnd string
	must(testDB.QueryRow(`SELECT 'q' || substr(md5(random()::text), 1, 10)`).Scan(&rnd))
	exec := func(q string, args ...any) {
		t.Helper()
		_, err := testDB.Exec(q, args...)
		must(err)
	}
	// A category tree of its own; category and brand lock once the card has an offer.
	var parent, child int64
	must(testDB.QueryRow(`INSERT INTO categories (slug, name_kk, name_ru) VALUES ('p-' || $1, 'Ата ' || $1 || 'cat', 'Отец ' || $1 || 'cat') RETURNING id`, rnd).Scan(&parent))
	must(testDB.QueryRow(`INSERT INTO categories (slug, parent_id, name_kk, name_ru) VALUES ('c-' || $1, $2, 'Бала', 'Дитя') RETURNING id`, rnd, parent).Scan(&child))
	t.Cleanup(func() {
		exec(`DELETE FROM categories WHERE id = $1`, child)
		exec(`DELETE FROM categories WHERE id = $1`, parent)
	})
	brands, names := testBrands(t, "Разрешённый", "Товара", "Скрытый")
	card := realCard(t, "piece")
	exec(`UPDATE products SET category_id = $2, brand_id = $3 WHERE id = $1`, card, child, brands[1])
	owner, a := publicSupplier(t, "ТОО Альфа "+rnd, "Город А "+rnd)
	offer := owner.newOffer(a, card, foam("F-1"))
	owner.act(a, offer, "publish", 1, 204, "")
	_, b := publicSupplier(t, "ТОО Бета "+rnd, "Город Б "+rnd)
	exec(`INSERT INTO company_brands (company_id, brand_id, granted_by) VALUES ($1, $2, 1), ($1, $3, 1)`, b, brands[0], brands[2])
	var region string
	must(testDB.QueryRow(`SELECT min(code) FROM kato_units WHERE level = 1 AND code LIKE '9%'`).Scan(&region))
	exec(`UPDATE companies SET commercial_name = $2, kato_code = $3 WHERE id = $1`, a, "Торговый "+rnd, region)
	exec(`UPDATE offers SET delivery_available = TRUE WHERE id = $1`, offer)
	ids := func(query string) string {
		t.Helper()
		var pg struct{ Items []supplierDTO }
		get(t, "/api/v1/suppliers?"+query, 200, &pg)
		out := []string{}
		for _, it := range pg.Items {
			switch it.ID {
			case a:
				out = append(out, "a")
			case b:
				out = append(out, "b")
			default:
				out = append(out, "other")
			}
		}
		return strings.Join(out, "")
	}
	e := url.QueryEscape
	all := "q=" + rnd
	for _, c := range []struct{ name, query, want string }{
		{"both names are searched", "q=" + e("торговый "+rnd), "a"},
		{"by name", all + "&sort=name", "ba"}, // «ТОО Бета» before «Торговый»
		{"most products first", all + "&sort=products", "ab"},
		{"latest approval first", all + "&sort=newest", "ba"},
		{"cities are alternatives", all + "&sort=name&city=" + e("Город А "+rnd) + "&city=" + e("Город Б "+rnd), "ba"},
		{"region", all + "&region=" + region, "a"},
		{"region and another city", all + "&region=" + region + "&city=" + e("Город Б "+rnd), ""},
		{"category", "category=c-" + rnd, "a"},
		{"parent category", "category=p-" + rnd, "a"},
		{"unknown category", all + "&category=no-such", ""},
		{"search by category", "q=" + rnd + "cat", "a"},
		{"search by a permitted brand", "q=" + e(names[0]), "b"},
		{"search by the brand of an offer", "q=" + e(names[1]), "a"},
		{"a hidden brand finds nothing", "q=" + e(names[2]), ""},
		{"brand", fmt.Sprintf("brand=%d", brands[0]), "b"},
		{"brand of an offer", fmt.Sprintf("brand=%d", brands[1]), "a"},
		{"hidden brand", fmt.Sprintf("brand=%d", brands[2]), ""},
		{"wildcards are text", "q=" + e("%"+rnd), ""},
	} {
		if got := ids(c.query); got != c.want {
			t.Errorf("%s: got %q, want %q", c.name, got, c.want)
		}
	}
	var s supplierDTO
	var products page
	get(t, fmt.Sprintf("/api/v1/suppliers/%d", a), 200, &s)
	get(t, fmt.Sprintf("/api/v1/products?supplier=%d", a), 200, &products)
	if s.ProductCount != 1 || products.Total != s.ProductCount || !s.Delivery || !s.IsNew ||
		s.Region == nil || s.Region.Code != region || s.CommercialName == nil || *s.CommercialName != "Торговый "+rnd {
		t.Fatalf("supplier: %+v, products %d", s, products.Total)
	}
	var f supplierFilters
	get(t, "/api/v1/suppliers/filters", 200, &f)
	var pg pubSupplierPage
	get(t, "/api/v1/suppliers", 200, &pg)
	cats := map[string]int{}
	for _, c := range f.Categories {
		cats[c.Slug] = c.Count
	}
	if f.Suppliers != pg.Total || f.New < 2 || f.Products < 1 || cats["p-"+rnd] != 1 || cats["c-"+rnd] != 1 ||
		len(f.Regions) != 1 || f.Regions[0].Code != region || f.Regions[0].Count != 1 {
		t.Fatalf("filters: %+v, total %d", f, pg.Total)
	}

	// New for 30 days after the approval; the guard triggers do not let a test move the date.
	tx, err := testDB.Begin()
	must(err)
	_, err = tx.Exec(`SET LOCAL session_replication_role = replica`)
	must(err)
	_, err = tx.Exec(`UPDATE verification_requests SET decided_at = now() - interval '31 days' WHERE id = (SELECT verified_request_id FROM companies WHERE id = $1)`, a)
	must(err)
	must(tx.Commit())
	if got := ids(all + "&new=true"); got != "b" {
		t.Errorf("new: %q", got)
	}

	// Hiding the offer clears the count, the category and the delivery.
	owner.act(a, offer, "hide", 2, 204, "")
	s = supplierDTO{}
	get(t, fmt.Sprintf("/api/v1/suppliers/%d", a), 200, &s)
	if s.ProductCount != 0 || s.Delivery || ids("category=c-"+rnd) != "" {
		t.Fatalf("hidden offer still counted: %+v", s)
	}
	for _, bad := range []string{"sort=price", "new=1", "brand=x", "region=abc", "category=" + e("a b"), "city=" + strings.Repeat("a", 101), strings.Repeat("city=a&", 51)} {
		get(t, "/api/v1/suppliers?"+bad, 400, nil)
	}
	code, cache, body := rawGet(t, "/suppliers/filters")
	if code != 200 || cache != "no-store" || strings.Contains(body, "name\":\"") {
		t.Fatalf("filters: %d %q %s", code, cache, body)
	}
}
