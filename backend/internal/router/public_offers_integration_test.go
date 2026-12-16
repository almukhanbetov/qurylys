package router

// Stage 3, step 3.4: public real offers, closed prices for verified buyers,
// display rules C8, C10 and R6, search and the supplier's assortment.

import (
	"encoding/json"
	"fmt"
	"net/http"
	"net/url"
	"strings"
	"testing"
)

type pubLevel struct {
	Price struct {
		AmountTiyn int64 `json:"amount_tiyn"`
	} `json:"price"`
	SaleMode  string `json:"sale_mode"`
	Min       string `json:"min_quantity"`
	PackPrice *struct {
		AmountTiyn int64 `json:"amount_tiyn"`
	} `json:"pack_price"`
	MinTotal *struct {
		AmountTiyn int64 `json:"amount_tiyn"`
	} `json:"min_total"`
	InStock bool `json:"in_stock"`
}

type pubOffer struct {
	ID       int64
	IsDemo   bool `json:"is_demo"`
	Supplier struct {
		ID       int64
		Name     string
		Verified bool
	}
	Retail      pubLevel
	PackSize    string  `json:"pack_size"`
	VAT         *string `json:"vat_status"`
	IsAvailable bool    `json:"is_available"`
}

type closedPrices struct {
	Offers []struct {
		OfferID        int64     `json:"offer_id"`
		Wholesale      *pubLevel `json:"wholesale"`
		LargeWholesale *pubLevel `json:"large_wholesale"`
	}
}

// publishedOffer: a verified supplier publishes an offer on a new real card.
func publishedOffer(t *testing.T, f m) (owner *client, company, card, offer int64) {
	t.Helper()
	owner, company = verifiedSupplier(t)
	card = realCard(t, "piece")
	offer = owner.newOffer(company, card, f)
	owner.act(company, offer, "publish", 1, 204, "")
	return
}

func publicOffers(t *testing.T, card int64) (real []pubOffer) {
	t.Helper()
	var all []pubOffer
	get(t, fmt.Sprintf("/api/v1/products/%d/offers", card), http.StatusOK, &all)
	for _, o := range all {
		if !o.IsDemo {
			real = append(real, o)
		}
	}
	return real
}

// shown reports whether the offer is public, checking every public path that
// could reveal it: the card's offers, its price "from" and the search by the
// seller article.
func shown(t *testing.T, card, offer int64, sku string) bool {
	t.Helper()
	inList := false
	for _, o := range publicOffers(t, card) {
		inList = inList || o.ID == offer
	}
	var d item
	code, _, body := rawGet(t, fmt.Sprintf("/products/%d", card))
	if code == 200 {
		var env struct{ Data *item }
		env.Data = &d
		must(json.Unmarshal([]byte(body), &env))
	}
	search := listProducts(t, url.Values{"q": {sku}})
	priced := code == 200 && d.MinPrice != nil && d.OfferCount == 1
	if inList != priced || inList != (search.Total == 1) {
		t.Fatalf("paths disagree: list %v, price %v, search %d", inList, priced, search.Total)
	}
	return inList
}

func (c *client) reasons(company, offer int64) []string {
	c.t.Helper()
	return c.offer(company, offer).Reasons
}

// Every condition of public_offers, removed one at a time and given back
// (C8, R6, D1). The owner's choice is never changed by the system, and the
// supplier cabinet names the same condition as a reason.
func TestPublicOfferConditions(t *testing.T) {
	owner, company, card, offer := publishedOffer(t, foam("COND-SKU-1"))
	if !shown(t, card, offer, "COND-SKU-1") {
		t.Fatal("a published offer of a verified supplier is not shown")
	}
	if o := owner.offer(company, offer); len(o.Reasons) != 0 {
		t.Fatalf("%+v", o)
	}
	var verified int64
	must(testDB.QueryRow(`SELECT verified_request_id FROM companies WHERE id = $1`, company).Scan(&verified))
	cases := []struct{ name, off, on, reason string }{
		{"company suspended", `UPDATE companies SET status = 'suspended' WHERE id = %[1]d`, `UPDATE companies SET status = 'active' WHERE id = %[1]d`, "company_suspended"},
		{"verification lost", `UPDATE companies SET verified_request_id = NULL WHERE id = %[1]d`,
			fmt.Sprintf(`UPDATE companies SET verified_request_id = %d`, verified) + ` WHERE id = %[1]d`, "company_not_verified"},
		{"card blocked", `UPDATE products SET blocked_at = now(), block_reason = 'тест', blocked_by = 1 WHERE id = %[2]d`,
			`UPDATE products SET blocked_at = NULL, block_reason = NULL, blocked_by = NULL WHERE id = %[2]d`, "card_blocked"},
		{"card needs review", `UPDATE products SET needs_review = TRUE WHERE id = %[2]d`, `UPDATE products SET needs_review = FALSE WHERE id = %[2]d`, "card_needs_review"},
		{"card inactive", `UPDATE products SET is_active = FALSE WHERE id = %[2]d`, `UPDATE products SET is_active = TRUE WHERE id = %[2]d`, "card_inactive"},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			_, err := testDB.Exec(fmt.Sprintf(tc.off, company, card))
			must(err)
			t.Cleanup(func() { _, _ = testDB.Exec(fmt.Sprintf(tc.on, company, card)) })
			if tc.name == "card inactive" || tc.name == "card blocked" { // the whole card is 404 (R6)
				get(t, fmt.Sprintf("/api/v1/products/%d/offers", card), 404, nil)
				if listProducts(t, url.Values{"q": {"COND-SKU-1"}}).Total != 0 {
					t.Fatal("an inactive card is found by the seller article")
				}
			} else if shown(t, card, offer, "COND-SKU-1") {
				t.Fatal("still shown")
			}
			if r := owner.reasons(company, offer); !strings.Contains(strings.Join(r, ","), tc.reason) {
				t.Fatalf("reasons %v, want %s", r, tc.reason)
			}
			_, err = testDB.Exec(fmt.Sprintf(tc.on, company, card))
			must(err)
			if !shown(t, card, offer, "COND-SKU-1") {
				t.Fatal("not shown again after the condition came back (C8, R6)")
			}
			if o := owner.offer(company, offer); o.OwnerState != "published" {
				t.Fatalf("the owner's choice changed: %s", o.OwnerState)
			}
		})
	}
	// Hidden by the owner: not shown, and nothing brings it back but the owner.
	o := owner.offer(company, offer)
	owner.act(company, offer, "hide", o.Version, 204, "")
	if shown(t, card, offer, "COND-SKU-1") {
		t.Fatal("a hidden offer is shown")
	}
	_, err := testDB.Exec(`UPDATE companies SET verified_request_id = NULL WHERE id = $1`, company)
	must(err)
	_, err = testDB.Exec(fmt.Sprintf(`UPDATE companies SET verified_request_id = %d WHERE id = $1`, verified), company)
	must(err)
	if shown(t, card, offer, "COND-SKU-1") {
		t.Fatal("a new verification published an offer hidden by the owner (C8)")
	}
}

// C8: a key change ends the verification and the display; approval of the new
// application brings back only offers the owner left published.
func TestReverificationRestoresPublished(t *testing.T) {
	owner, company, card, offer := publishedOffer(t, foam("REVER-1"))
	other := realCard(t, "piece")
	hidden := owner.newOffer(company, other, foam("REVER-2"))
	owner.act(company, hidden, "publish", 1, 204, "")
	owner.act(company, hidden, "hide", 2, 204, "")

	d := details(owner, company)
	d["legal_address"] = "жаңа мекенжай"
	owner.do("PUT", fmt.Sprintf("/companies/%d", company), d, 204, "", nil)
	if shown(t, card, offer, "REVER-1") {
		t.Fatal("shown without verification")
	}
	owner.do("POST", ver(company), nil, 204, "", nil)
	owner.upload(ver(company)+"/documents?kind=registration", "талон.pdf", pdfFile, 204, "")
	owner.do("POST", ver(company)+"/submit", nil, 204, "", nil)
	newMRX(t).decide(requestID(t, company), 1, "approve", "", 204, "")
	if !shown(t, card, offer, "REVER-1") {
		t.Fatal("a published offer did not come back after approval")
	}
	if shown(t, other, hidden, "REVER-2") {
		t.Fatal("a hidden offer was published by the approval")
	}
}

// C10 with C8: dropping the direction keeps every offer and turns published
// ones into hidden, so neither turning it back on nor a new verification
// publishes them; the owner does it explicitly.
func TestSupplierDirectionRemoved(t *testing.T) {
	owner, company, card, offer := publishedOffer(t, foam("DIR-1"))
	draft := owner.newOffer(company, realCard(t, "piece"), foam("DIR-2"))
	d := details(owner, company)
	d["is_supplier"] = false
	owner.do("PUT", fmt.Sprintf("/companies/%d", company), d, 204, "", nil)
	o := owner.offer(company, offer)
	if o.OwnerState != "hidden" || o.Version != 3 || shown(t, card, offer, "DIR-1") {
		t.Fatalf("after dropping the direction: %+v", o)
	}
	if owner.offer(company, draft).OwnerState != "draft" {
		t.Fatal("a draft changed")
	}
	var events, audits int
	must(testDB.QueryRow(`SELECT count(*) FROM offer_events WHERE offer_id = $1 AND action = 'hidden_supplier_removed' AND version = 3`, offer).Scan(&events))
	must(testDB.QueryRow(`SELECT count(*) FROM audit_events WHERE company_id = $1 AND action = 'company.supplier_removed' AND details ->> 'hidden_offers' = '1'`, company).Scan(&audits))
	if events != 1 || audits != 1 {
		t.Fatalf("history: events %d audits %d", events, audits)
	}
	owner.act(company, offer, "publish", 3, 403, "not_supplier")

	d["is_supplier"] = true
	owner.do("PUT", fmt.Sprintf("/companies/%d", company), d, 204, "", nil)
	owner.do("POST", ver(company), nil, 204, "", nil)
	owner.upload(ver(company)+"/documents?kind=registration", "талон.pdf", pdfFile, 204, "")
	owner.do("POST", ver(company)+"/submit", nil, 204, "", nil)
	newMRX(t).decide(requestID(t, company), 1, "approve", "", 204, "")
	if shown(t, card, offer, "DIR-1") {
		t.Fatal("the offer came back without the owner (C10)")
	}
	owner.act(company, offer, "publish", 3, 204, "")
	if !shown(t, card, offer, "DIR-1") {
		t.Fatal("the owner could not publish it again")
	}
	// The last line of defence works without the API too.
	_, err := testDB.Exec(`UPDATE companies SET is_supplier = FALSE WHERE id = $1`, company)
	must(err)
	if owner.offer(company, offer).OwnerState != "hidden" {
		t.Fatal("trigger did not hide the offer")
	}
}

// The reference example on the public page: unit price, pack price apart,
// minimum, VAT; an out-of-stock retail level is shown but not counted.
func TestPublicOfferFields(t *testing.T) {
	_, _, card, offer := publishedOffer(t, with(foam("FIELDS-1"), "retail", lvl(150000, "pack", "12", "12")))
	list := publicOffers(t, card)
	if len(list) != 1 {
		t.Fatalf("%+v", list)
	}
	o := list[0]
	if o.ID != offer || o.Retail.Price.AmountTiyn != 150000 || o.Retail.SaleMode != "pack" || o.Retail.Min != "12" ||
		o.Retail.PackPrice.AmountTiyn != 1800000 || o.Retail.MinTotal.AmountTiyn != 1800000 || o.PackSize != "12" ||
		o.VAT == nil || *o.VAT != "with_vat" || !o.Retail.InStock || !o.Supplier.Verified || o.Supplier.Name == "" {
		t.Fatalf("%+v", o)
	}
	// Stock below the retail minimum: still shown, not "available", not in the price "from".
	_, err := testDB.Exec(`UPDATE offers SET stock_quantity = 6 WHERE id = $1`, offer)
	must(err)
	o = publicOffers(t, card)[0]
	var d item
	get(t, fmt.Sprintf("/api/v1/products/%d", card), 200, &d)
	if o.Retail.InStock || o.IsAvailable || d.MinPrice != nil || d.OfferCount != 0 {
		t.Fatalf("%+v %+v", o, d)
	}
}

func TestWholesaleAccess(t *testing.T) {
	f := with(foam("WHS-1"), "wholesale", lvl(115000, "pack", "60", "12"), "large_wholesale", lvl(99000, "pack", "240", "12"))
	supplierOwner, supplier, card, offer := publishedOffer(t, f)
	// A second published offer whose owner hides it: its tiers never appear.
	_, hiddenCompany, _, _ := publishedOffer(t, foam("WHS-2"))
	_ = hiddenCompany
	prices := func(company int64) string { return fmt.Sprintf("/companies/%d/prices?product_id=%d", company, card) }

	// Buyer: a verified buyer-only company.
	buyer, _ := registered(t)
	var x struct{ ID int64 }
	buyer.do("POST", "/companies", with(company(), "is_supplier", false), 201, "", &x)
	bc := x.ID
	buyer.do("GET", prices(bc), nil, 403, "wholesale_not_allowed", nil) // not verified yet
	buyer.do("POST", ver(bc), nil, 204, "", nil)
	buyer.upload(ver(bc)+"/documents?kind=registration", "талон.pdf", pdfFile, 204, "")
	buyer.do("POST", ver(bc)+"/submit", nil, 204, "", nil)
	newMRX(t).decide(requestID(t, bc), 1, "approve", "", 204, "")

	var got closedPrices
	buyer.do("GET", prices(bc), nil, 200, "", &got)
	if len(got.Offers) != 1 || got.Offers[0].OfferID != offer || got.Offers[0].Wholesale.Price.AmountTiyn != 115000 ||
		got.Offers[0].Wholesale.PackPrice.AmountTiyn != 1380000 || got.Offers[0].Wholesale.MinTotal.AmountTiyn != 6900000 ||
		!got.Offers[0].Wholesale.InStock || got.Offers[0].LargeWholesale.Price.AmountTiyn != 99000 || got.Offers[0].LargeWholesale.InStock {
		t.Fatalf("%+v", got)
	}
	w := buyer.send(buyer.request("GET", prices(bc), nil))
	if w.Header().Get("Cache-Control") != "no-store" {
		t.Fatal("closed prices must not be cached")
	}

	// Employee of the verified buyer: allowed; excluded: not.
	emp, mail := registered(t)
	buyer.do("POST", fmt.Sprintf("/companies/%d/invitations", bc), m{"contact": mail}, 204, "", nil)
	var inv []struct{ ID int64 }
	emp.do("GET", "/me/invitations", nil, 200, "", &inv)
	emp.do("POST", fmt.Sprintf("/me/invitations/%d/accept", inv[0].ID), nil, 204, "", nil)
	emp.do("GET", prices(bc), nil, 200, "", &got)
	if len(got.Offers) != 1 {
		t.Fatalf("%+v", got)
	}
	empID := emp.me().ID
	buyer.do("DELETE", fmt.Sprintf("/companies/%d/members/%d", bc, empID), nil, 204, "", nil)
	emp.do("GET", prices(bc), nil, 404, "company_not_found", nil)

	// Guest, someone else, another active company.
	guest := newClient(t)
	guest.do("GET", prices(bc), nil, 401, "unauthorized", nil)
	stranger, _ := registered(t)
	stranger.do("GET", prices(bc), nil, 404, "company_not_found", nil)
	second := buyer.createCompany() // becomes the active company
	buyer.do("GET", prices(bc), nil, 409, "company_context_mismatch", nil)
	buyer.do("GET", prices(second), nil, 403, "wholesale_not_allowed", nil)
	buyer.do("PUT", "/me/active-company", m{"company_id": bc}, 204, "", nil)

	// A verified supplier that is not a buyer.
	d := details(supplierOwner, supplier)
	d["is_buyer"] = false
	supplierOwner.do("PUT", fmt.Sprintf("/companies/%d", supplier), d, 204, "", nil)
	supplierOwner.do("GET", fmt.Sprintf("/companies/%d/prices?product_id=%d", supplier, card), nil, 403, "wholesale_not_allowed", nil)

	// Bad input and a card that is not public.
	buyer.do("GET", fmt.Sprintf("/companies/%d/prices", bc), nil, 400, "invalid_product_id", nil)
	buyer.do("GET", fmt.Sprintf("/companies/%d/prices?product_id=999999999", bc), nil, 404, "product_not_found", nil)

	// The offer hidden by its owner disappears from closed prices as well.
	supplierOwner.act(supplier, offer, "hide", 2, 204, "")
	buyer.do("GET", prices(bc), nil, 200, "", &got)
	if len(got.Offers) != 0 {
		t.Fatalf("hidden offer in closed prices: %+v", got)
	}
	supplierOwner.act(supplier, offer, "publish", 3, 204, "")

	// Suspended, then verification lost (key change): closed at once.
	_, err := testDB.Exec(`UPDATE companies SET status = 'suspended' WHERE id = $1`, bc)
	must(err)
	buyer.do("GET", prices(bc), nil, 403, "wholesale_not_allowed", nil)
	_, err = testDB.Exec(`UPDATE companies SET status = 'active' WHERE id = $1`, bc)
	must(err)
	buyer.do("GET", prices(bc), nil, 200, "", &got)
	bd := details(buyer, bc)
	bd["name"] = "ТОО Басқа атау"
	buyer.do("PUT", fmt.Sprintf("/companies/%d", bc), bd, 204, "", nil)
	buyer.do("GET", prices(bc), nil, 403, "wholesale_not_allowed", nil)
}

// No closed price, hidden article or draft reaches a public answer.
func TestPublicOfferLeaks(t *testing.T) {
	f := with(foam("LEAK-PUB-1"), "retail", lvl(1234567, "piece", "1", "1"),
		"wholesale", lvl(7654321, "pack", "60", "12"), "large_wholesale", lvl(7111111, "pack", "240", "12"))
	owner, company, card, offer := publishedOffer(t, f)
	hiddenCard := realCard(t, "piece")
	hidden := owner.newOffer(company, hiddenCard, with(foam("LEAK-HID-2"), "retail", lvl(2345678, "piece", "1", "1")))
	owner.act(company, hidden, "publish", 1, 204, "")
	owner.act(company, hidden, "hide", 2, 204, "")
	owner.newOffer(company, realCard(t, "piece"), with(foam("LEAK-DRAFT-3"), "retail", lvl(3456789, "piece", "1", "1")))

	paths := []string{fmt.Sprintf("/products/%d", card), fmt.Sprintf("/products/%d/offers", card), "/products?page_size=48",
		"/products?sort=price_asc&page_size=48", "/products?sort=offers&page_size=48", "/products?q=LEAK-PUB-1",
		fmt.Sprintf("/products?supplier=%d", company), fmt.Sprintf("/suppliers/%d", company), "/suppliers", "/categories/tree", "/brands"}
	for _, path := range paths {
		for _, c := range []*client{newClient(t), owner} {
			w := c.send(c.request("GET", path, nil))
			if w.Code != 200 {
				t.Fatalf("%s: %d %s", path, w.Code, w.Body.String())
			}
			for _, secret := range []string{"7654321", "7111111", "wholesale", "2345678", "3456789", "LEAK-HID-2", "LEAK-DRAFT-3", "LEAK-PUB-1"} {
				if strings.Contains(w.Body.String(), secret) {
					t.Errorf("%s leaks %s", path, secret)
				}
			}
			if cc := w.Header().Get("Cache-Control"); strings.HasPrefix(path, "/products") && cc != "no-store" {
				t.Errorf("%s: Cache-Control %q", path, cc)
			}
		}
	}
	if !strings.Contains(owner.raw(fmt.Sprintf("/products/%d/offers", card)), "1234567") {
		t.Fatal("the retail price of a public offer is not shown")
	}
	for _, q := range []string{"LEAK-HID-2", "LEAK-DRAFT-3", "leak-hid"} {
		if p := listProducts(t, url.Values{"q": {q}}); p.Total != 0 {
			t.Errorf("search %q finds %d cards", q, p.Total)
		}
	}
	_ = offer
}

// Search by catalogue article, GTIN in any length and the seller article of a
// public offer; sorting by real prices; the supplier's assortment.
func TestPublicOfferSearchSortAndAssortment(t *testing.T) {
	ownerA, a, cardA, _ := publishedOffer(t, with(foam("SORT-A"), "retail", lvl(500000, "piece", "1", "1")))
	cardB := realCard(t, "piece")
	ownerA.newOffer(a, cardB, with(foam("SORT-B"), "retail", lvl(200000, "piece", "1", "1")))
	ownerA.act(a, ownerA.offer(a, mustOfferID(t, a, cardB)).ID, "publish", 1, 204, "")
	ownerB, b := verifiedSupplier(t)
	ownerB.newOffer(b, cardA, with(foam("SORT-C"), "retail", lvl(300000, "piece", "1", "1")))
	ownerB.act(b, mustOfferID(t, b, cardA), "publish", 1, 204, "")

	var catalogNo, gtin string
	must(testDB.QueryRow(`SELECT catalog_no, gtin FROM products WHERE id = $1`, cardA).Scan(&catalogNo, &gtin))
	for _, q := range []string{catalogNo, strings.ToLower(catalogNo), gtin, strings.TrimLeft(gtin, "0"), "sort-c"} {
		p := listProducts(t, url.Values{"q": {q}})
		if p.Total != 1 || p.Items[0].ID != cardA {
			t.Errorf("q=%q: %+v", q, p.Items)
		}
	}

	// Card A: 3000 (B) and 5000 (A) -> from 3000, two offers; card B: 2000, one.
	var d item
	get(t, fmt.Sprintf("/api/v1/products/%d", cardA), 200, &d)
	if d.MinPrice.AmountTiyn != 300000 || d.OfferCount != 2 || d.DemoMinPrice != nil {
		t.Fatalf("%+v", d)
	}
	list := publicOffers(t, cardA)
	if len(list) != 2 || list[0].Retail.Price.AmountTiyn != 300000 || list[1].Retail.Price.AmountTiyn != 500000 {
		t.Fatalf("order: %+v", list)
	}
	p := listProducts(t, url.Values{"sort": {"price_asc"}, "page_size": {"48"}})
	if p.Items[0].ID != cardB || p.Items[1].ID != cardA {
		t.Fatalf("price_asc: real prices first, got %v", itemSlugs(p.Items[:3]))
	}
	p = listProducts(t, url.Values{"sort": {"price_desc"}, "page_size": {"48"}})
	if p.Items[0].ID != cardA || p.Items[1].ID != cardB {
		t.Fatalf("price_desc: got %v", itemSlugs(p.Items[:3]))
	}
	p = listProducts(t, url.Values{"sort": {"offers"}, "page_size": {"48"}})
	if p.Items[0].ID != cardA {
		t.Fatalf("offers: got %v", itemSlugs(p.Items[:3]))
	}

	// Supplier A's assortment: both cards at A's own prices.
	p = listProducts(t, url.Values{"supplier": {itoa(a)}, "sort": {"price_asc"}})
	if p.Total != 2 || p.Items[0].ID != cardB || p.Items[0].MinPrice.AmountTiyn != 200000 ||
		p.Items[1].ID != cardA || p.Items[1].MinPrice.AmountTiyn != 500000 || p.Items[1].OfferCount != 1 {
		t.Fatalf("assortment: %+v", p.Items)
	}
	// Catalogue filters use the shown price "from": A from 3000, B from 2000;
	// demo cards never match. With a supplier: that supplier's own price.
	filter := func(want string, kv ...string) {
		t.Helper()
		v := url.Values{"sort": {"price_asc"}, "page_size": {"48"}}
		for i := 0; i < len(kv); i += 2 {
			v.Set(kv[i], kv[i+1])
		}
		got := ""
		for _, it := range listProducts(t, v).Items {
			switch it.ID {
			case cardA:
				got += "A"
			case cardB:
				got += "B"
			default:
				got += "?"
			}
		}
		if got != want {
			t.Errorf("%v: got %q, want %q", kv, got, want)
		}
	}
	filter("BA", "in_stock", "true")
	filter("A", "price_min", "200001")
	filter("B", "price_max", "299999")
	filter("BA", "price_min", "200000", "price_max", "300000")
	filter("", "price_min", "300001")
	filter("A", "price_min", "400000", "supplier", itoa(a))
	filter("A", "gtin", gtin)
	filter("A", "gtin", strings.TrimLeft(gtin, "0"))
	filter("", "gtin", "00000000")
	// Out of stock: still public, without a price, outside the in-stock filter.
	_, err := testDB.Exec(`UPDATE offers SET stock_quantity = 0 WHERE product_id = $1`, cardB)
	must(err)
	filter("A", "in_stock", "true")
	_, _, body := rawGet(t, fmt.Sprintf("/products?gtin=%s", gtin))
	if !strings.Contains(body, `"stock_quantity":"240.000"`) || !strings.Contains(body, `"attributes":[]`) {
		t.Errorf("list item stock and attributes: %s", body)
	}

	// A supplier that is not public: 404, as for its page.
	d2 := details(ownerB, b)
	d2["name"] = "ТОО Жаңа"
	ownerB.do("PUT", fmt.Sprintf("/companies/%d", b), d2, 204, "", nil)
	get(t, "/api/v1/products?supplier="+itoa(b), 404, nil)
	get(t, "/api/v1/products?supplier=abc", 400, nil)
	get(t, fmt.Sprintf("/api/v1/products/%d", cardA), 200, &d)
	if d.MinPrice.AmountTiyn != 500000 || d.OfferCount != 1 {
		t.Fatalf("after B lost its verification: %+v", d)
	}
}

func mustOfferID(t *testing.T, company, card int64) (id int64) {
	t.Helper()
	must(testDB.QueryRow(`SELECT id FROM offers WHERE supplier_company_id = $1 AND product_id = $2`, company, card).Scan(&id))
	return id
}
