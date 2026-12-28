package router

import (
	"context"
	"encoding/json"
	"fmt"
	"net/http/httptest"
	"strings"
	"sync"
	"testing"

	"github.com/pressly/goose/v3"

	"github.com/qurylys/qurylys/backend/internal/auth"
	"github.com/qurylys/qurylys/backend/migrations"
)

// K2A: a supplier's request to change an existing card, the model of a
// product and the GTIN check before a request is submitted.

type changeDTO struct {
	ID              int64
	Status          string
	Kind            string
	TargetProductID *int64 `json:"target_product_id"`
	ProductID       *int64 `json:"product_id"`
	NameRU          string `json:"name_ru"`
	DescriptionRU   string `json:"description_ru"`
	SubmissionNo    int    `json:"submission_no"`
	CardChanged     bool   `json:"card_changed"`
	Details         struct{ Model string }
	Target          *struct {
		ID      int64
		NameRU  string `json:"name_ru"`
		Version int
		Offers  int `json:"offer_count"`
	}
}

// employeeOf invites a new user into the company as an employee.
func employeeOf(t *testing.T, owner *client, company int64) *client {
	t.Helper()
	emp, mail := registered(t)
	owner.do("POST", fmt.Sprintf("/companies/%d/invitations", company), m{"contact": mail}, 204, "", nil)
	var mine []struct{ ID int64 }
	emp.do("GET", "/me/invitations", nil, 200, "", &mine)
	emp.do("POST", fmt.Sprintf("/me/invitations/%d/accept", mine[0].ID), nil, 204, "", nil)
	return emp
}

// changeFields is what a supplier's form sends back: the request as read, with kv changed.
func changeFields(r changeDTO, card int64, kv ...any) m {
	var cat int64
	must(testDB.QueryRow(`SELECT category_id FROM products WHERE id = $1`, card).Scan(&cat))
	return with(m{"category_id": cat, "name_kk": "Тест карточка", "name_ru": r.NameRU, "brand": "", "unit": "piece",
		"description_kk": "", "description_ru": r.DescriptionRU}, kv...)
}

func TestChangeRequest(t *testing.T) {
	hideRealCards(t)
	owner, company := verifiedSupplier(t)
	other, otherCompany := verifiedSupplier(t)
	moder := newModerator(t)
	card := realCard(t, "piece")

	// Only a company that offers the card or may sell its brand proposes changes.
	owner.do("POST", cr(company), m{"target_product_id": card}, 403, "change_not_allowed", nil)
	owner.do("POST", cr(company), m{"target_product_id": card + 1_000_000}, 404, "not_found", nil)
	owner.newOffer(company, card, foam("CH-1"))
	emp := employeeOf(t, owner, company)
	emp.do("POST", cr(company), m{"target_product_id": card}, 403, "forbidden", nil)
	other.do("POST", cr(company), m{"target_product_id": card}, 404, "company_not_found", nil)
	other.do("POST", cr(otherCompany), m{"target_product_id": card}, 403, "change_not_allowed", nil)

	id := owner.newRequest(company, m{"target_product_id": card, "name_ru": "ignored"})
	owner.do("POST", cr(company), m{"target_product_id": card}, 409, "change_request_open", nil)
	url := fmt.Sprintf("%s/%d", cr(company), id)
	var r changeDTO
	owner.do("GET", url, nil, 200, "", &r)
	if r.Kind != "change" || r.TargetProductID == nil || *r.TargetProductID != card || r.NameRU != "Тестовая карточка" ||
		r.Target == nil || r.Target.ID != card || r.Target.Offers != 1 || r.CardChanged {
		t.Fatalf("change request: %+v", r)
	}
	var search []struct {
		ID              int64
		CanChange       bool   `json:"can_change"`
		ChangeRequestID *int64 `json:"change_request_id"`
	}
	owner.do("GET", fmt.Sprintf("/companies/%d/offer-cards?q=%s", company, "Тестовая"), nil, 200, "", &search)
	found := false
	for _, s := range search {
		if s.ID == card {
			found = s.CanChange && s.ChangeRequestID != nil && *s.ChangeRequestID == id
		}
	}
	if !found {
		t.Errorf("offer cards: %+v", search)
	}

	// A change request changes neither the GTIN nor has an offer.
	owner.do("PUT", url, changeFields(r, card, "gtin", newGTIN(), "gtin_source_kind", "packaging", "gtin_source", "ТЕСТ"), 400, "invalid_gtin", nil)
	owner.do("PUT", url, changeFields(r, card, "no_gtin_reason", "жоқ"), 400, "invalid_gtin", nil)
	owner.do("PUT", url, changeFields(r, card, "offer", foam("CH-2")), 400, "invalid_offer", nil)
	owner.do("PUT", url, changeFields(r, card, "details", m{"model": strings.Repeat("M", 101)}), 400, "invalid_model", nil)

	// N3, checked on submission: nothing changed; numbers in the name changed.
	owner.do("POST", url+"/submit", nil, 409, "card_unchanged", nil)
	owner.do("PUT", url, changeFields(r, card, "name_ru", "Тестовая карточка 2"), 204, "", nil)
	owner.do("POST", url+"/submit", nil, 409, "card_identity_change", nil)
	owner.do("PUT", url, changeFields(r, card, "unit", "kg"), 204, "", nil)
	owner.do("POST", url+"/submit", nil, 409, "card_locked", nil)
	emp.do("PUT", url, changeFields(r, card, "description_ru", "x"), 403, "forbidden", nil)

	// Filling in empty fields of a card with offers is allowed.
	owner.do("PUT", url, changeFields(r, card, "description_ru", "Толық сипаттама", "details", m{"model": "  M-100 "}), 204, "", nil)
	owner.do("POST", url+"/submit", nil, 204, "", nil)
	owner.do("PUT", url, changeFields(r, card), 409, "catalog_request_not_editable", nil)

	// Only a moderator reviews it: not the SA, MRX, the employee or another supplier.
	for _, c := range []*client{newSA(t), newMRX(t), emp, other} {
		c.do("GET", mod(id), nil, 403, "forbidden", nil)
		c.moderate(id, 1, "approve", "", 403, "forbidden")
		c.do("GET", fmt.Sprintf("/admin/products/%d", card), nil, 403, "forbidden", nil)
	}
	emp.do("GET", url, nil, 403, "forbidden", nil)
	other.do("GET", url, nil, 404, "company_not_found", nil)

	// The moderator compares with the card and sees no prices; there is no GTIN to confirm.
	var v changeDTO
	rec := moder.send(moder.request("GET", mod(id), nil))
	if s := rec.Body.String(); rec.Code != 200 || strings.Contains(s, "price") || strings.Contains(s, "CH-1") {
		t.Fatalf("review: %d %s", rec.Code, s)
	}
	moder.do("GET", mod(id), nil, 200, "", &v)
	if v.Kind != "change" || v.Target == nil || v.Target.NameRU != "Тестовая карточка" || v.DescriptionRU != "Толық сипаттама" ||
		v.Details.Model != "M-100" || v.CardChanged {
		t.Fatalf("review: %+v", v)
	}
	moder.confirm(id, 1, 400, "invalid_gtin")
	moder.do("POST", mod(id)+"/no-gtin", m{"submission_no": 1}, 400, "invalid_no_gtin_reason", nil)
	before := moder.card(card).Version
	moder.moderate(id, 1, "approve", "", 204, "")

	// The card has the change; its history names the request and the company.
	var c struct {
		cardDTO
		DescriptionRU string `json:"description_ru"`
		Details       struct{ Model string }
		Suppliers     []struct {
			CompanyID  int64  `json:"company_id"`
			OwnerState string `json:"owner_state"`
		}
		Changes []struct{ ID int64 } `json:"change_requests"`
	}
	moder.do("GET", fmt.Sprintf("/admin/products/%d", card), nil, 200, "", &c)
	if c.DescriptionRU != "Толық сипаттама" || c.Details.Model != "M-100" || c.Version <= before ||
		len(c.Suppliers) != 1 || c.Suppliers[0].CompanyID != company || c.Suppliers[0].OwnerState != "draft" || len(c.Changes) != 0 {
		t.Fatalf("card: %+v", c)
	}
	if s := moder.raw(fmt.Sprintf("/admin/products/%d", card)); strings.Contains(s, "price") || strings.Contains(s, "stock") || strings.Contains(s, "CH-1") || strings.Contains(s, "seller_sku") {
		t.Errorf("the card shows the supplier's terms: %s", s)
	}
	var reqID, eventCompany string
	must(testDB.QueryRow(`SELECT details->>'request_id', details->>'company' FROM catalog_events
		WHERE product_id = $1 AND action = 'card_edited' ORDER BY id DESC LIMIT 1`, card).Scan(&reqID, &eventCompany))
	if reqID != fmt.Sprint(id) || eventCompany == "" {
		t.Errorf("card event: %s %s", reqID, eventCompany)
	}
	owner.do("GET", url, nil, 200, "", &r)
	if r.Status != "approved" || r.ProductID == nil || *r.ProductID != card {
		t.Fatalf("approved: %+v", r)
	}
	// The filled-in model of a card with offers is locked (N3), in the database too.
	if _, err := testDB.Exec(`UPDATE products SET model = 'M-200' WHERE id = $1`, card); err == nil {
		t.Error("the database let a filled-in model change")
	}

	// The card changes after the request was written: it cannot be applied as it is.
	id = owner.newRequest(company, m{"target_product_id": card})
	url = fmt.Sprintf("%s/%d", cr(company), id)
	owner.do("GET", url, nil, 200, "", &r)
	owner.do("PUT", url, changeFields(r, card, "description_kk", "Сипаттама"), 204, "", nil)
	owner.do("POST", url+"/submit", nil, 204, "", nil)
	var open struct {
		Changes []struct{ ID int64 } `json:"change_requests"`
	}
	moder.do("GET", fmt.Sprintf("/admin/products/%d", card), nil, 200, "", &open)
	if len(open.Changes) != 1 || open.Changes[0].ID != id {
		t.Errorf("open change requests: %+v", open)
	}
	_, err := testDB.Exec(`UPDATE products SET description_ru = 'Модератор' WHERE id = $1`, card)
	must(err)
	moder.do("GET", mod(id), nil, 200, "", &v)
	if !v.CardChanged {
		t.Error("the review does not tell the card changed")
	}
	moder.moderate(id, 1, "approve", "", 409, "card_changed")
	moder.moderate(id, 1, "request_changes", "Карточка өзгерді", 204, "")
	owner.do("POST", url+"/submit", nil, 409, "card_changed", nil)
}

// A brand permission is enough to propose a change of a card of that brand;
// demo and blocked cards cannot be changed.
func TestChangeRequestByBrand(t *testing.T) {
	hideRealCards(t)
	owner, company := verifiedSupplier(t)
	ids, _ := testBrands(t, "Өзгеріс")
	card := realCard(t, "piece")
	_, err := testDB.Exec(`UPDATE products SET brand_id = $2 WHERE id = $1`, card, ids[0])
	must(err)
	owner.do("POST", cr(company), m{"target_product_id": card}, 403, "change_not_allowed", nil)
	_, err = testDB.Exec(`INSERT INTO company_brands (company_id, brand_id, granted_by) VALUES ($1, $2, 1)`, company, ids[0])
	must(err)
	_, err = testDB.Exec(`UPDATE products SET blocked_at = now(), block_reason = 'ТЕСТ', blocked_by = 1 WHERE id = $1`, card)
	must(err)
	owner.do("POST", cr(company), m{"target_product_id": card}, 403, "change_not_allowed", nil)
	_, err = testDB.Exec(`UPDATE products SET blocked_at = NULL, block_reason = NULL, blocked_by = NULL WHERE id = $1`, card)
	must(err)
	id := owner.newRequest(company, m{"target_product_id": card})
	var r struct {
		Brand   string
		BrandID *int64 `json:"brand_id"`
	}
	owner.do("GET", fmt.Sprintf("%s/%d", cr(company), id), nil, 200, "", &r)
	if r.BrandID == nil || *r.BrandID != ids[0] || r.Brand == "" {
		t.Fatalf("brand: %+v", r)
	}
	var demo int64
	if testDB.QueryRow(`SELECT id FROM products WHERE is_demo LIMIT 1`).Scan(&demo) == nil {
		owner.do("POST", cr(company), m{"target_product_id": demo}, 403, "change_not_allowed", nil)
	}
	// The kind and the card of a request never change.
	if _, err := testDB.Exec(`UPDATE catalog_requests SET kind = 'new', target_product_id = NULL, target_version = NULL WHERE id = $1`, id); err == nil {
		t.Error("the database let a change request become a new one")
	}
}

func TestGTINCheck(t *testing.T) {
	hideRealCards(t)
	owner, company := verifiedSupplier(t)
	other, otherCompany := verifiedSupplier(t)
	stranger, _ := registered(t)
	check := func(c *client, company int64, g string, status int, code string) (v struct {
		Card *struct {
			ID       int64
			NameRU   *string `json:"name_ru"`
			Usable   bool
			HasOffer bool `json:"has_offer"`
		}
		Request *struct {
			ID     int64
			Status string
		}
	}) {
		t.Helper()
		var out any
		if status == 200 {
			out = &v
		}
		c.do("GET", fmt.Sprintf("/companies/%d/gtin-check?gtin=%s", company, g), nil, status, code, out)
		return
	}
	f := cardFields(t)
	g := f["gtin"].(string)
	if v := check(owner, company, g, 200, ""); v.Card != nil || v.Request != nil {
		t.Fatalf("free GTIN: %+v", v)
	}
	check(owner, company, "123", 400, "invalid_gtin")
	check(stranger, company, g, 404, "company_not_found")

	// The company's own unfinished request: create, update and submit are refused.
	id := owner.newRequest(company, f)
	if v := check(owner, company, g, 200, ""); v.Request == nil || v.Request.ID != id || v.Request.Status != "draft" {
		t.Fatalf("own request: %+v", v)
	}
	owner.do("POST", cr(company), f, 409, "gtin_in_own_request", nil)
	second := owner.newRequest(company, with(f, "gtin", newGTIN()))
	owner.do("PUT", fmt.Sprintf("%s/%d", cr(company), second), f, 409, "gtin_in_own_request", nil)
	_, err := testDB.Exec(`UPDATE catalog_requests SET gtin = $2 WHERE id = $1`, second, "0"+g)
	must(err)
	owner.do("POST", fmt.Sprintf("%s/%d/submit", cr(company), second), nil, 409, "gtin_in_own_request", nil)
	// Another company's request stays private and does not hold it back.
	if v := check(other, otherCompany, g, 200, ""); v.Request != nil || v.Card != nil {
		t.Fatalf("other company: %+v", v)
	}
	other.newRequest(otherCompany, f)

	// A card: named when it can take an offer.
	card := realCard(t, "piece")
	var cg string
	must(testDB.QueryRow(`SELECT gtin FROM products WHERE id = $1`, card).Scan(&cg))
	if v := check(owner, company, cg, 200, ""); v.Card == nil || v.Card.ID != card || !v.Card.Usable || v.Card.HasOffer || v.Card.NameRU == nil {
		t.Fatalf("card: %+v", v)
	}
	_, err = testDB.Exec(`UPDATE products SET needs_review = TRUE WHERE id = $1`, card)
	must(err)
	if v := check(owner, company, cg, 200, ""); v.Card == nil || v.Card.Usable || v.Card.NameRU != nil {
		t.Fatalf("card under review: %+v", v)
	}
	owner.do("POST", cr(company), with(f, "gtin", cg), 409, "gtin_exists", nil)
}

// 00028 down refuses while change requests or models exist; without them down
// and up keep every value.
func TestProductChangesMigration(t *testing.T) {
	hideRealCards(t)
	owner, company := verifiedSupplier(t)
	card := realCard(t, "piece")
	owner.newOffer(company, card, foam("MIG-1"))
	owner.newRequest(company, m{"target_product_id": card})
	ctx := context.Background()
	goose.SetBaseFS(migrations.FS)
	if err := goose.DownToContext(ctx, testDB, ".", 27); err == nil {
		t.Fatal("00028 down dropped a change request")
	}
	clearDetails(t)
	_, err := testDB.Exec(`UPDATE products SET model = 'M' WHERE id = $1`, card)
	must(err)
	if err := goose.DownToContext(ctx, testDB, ".", 27); err == nil {
		t.Fatal("00028 down dropped a model")
	}
	clearDetails(t)
	before := catalogSum()
	must(goose.DownToContext(ctx, testDB, ".", 27))
	must(goose.UpContext(ctx, testDB, "."))
	if catalogSum() != before {
		t.Fatal("data changed")
	}
}

// Requests sent at the same moment: one GTIN in one company makes one request,
// and one card one open change request of the company. Two companies with one
// GTIN are approved one at a time (TestModerationRaces).
func TestProductChangesRaces(t *testing.T) {
	hideRealCards(t)
	owner, company := verifiedSupplier(t)
	fire := func(n int, body m) (codes []string) {
		reqs := make([]*httptest.ResponseRecorder, n)
		var wg sync.WaitGroup
		for k := range n {
			r := owner.request("POST", cr(company), body)
			wg.Add(1)
			go func() {
				defer wg.Done()
				reqs[k] = httptest.NewRecorder()
				testRouter.ServeHTTP(reqs[k], r)
			}()
		}
		wg.Wait()
		for _, w := range reqs {
			code := fmt.Sprint(w.Code)
			if w.Code != 201 {
				var env struct{ Error struct{ Code string } }
				_ = json.Unmarshal(w.Body.Bytes(), &env)
				code += " " + env.Error.Code
			}
			codes = append(codes, code)
		}
		return
	}
	count := func(codes []string, want string) (n int) {
		for _, c := range codes {
			if c == want {
				n++
			}
		}
		return
	}
	f := cardFields(t)
	if c := fire(5, f); count(c, "201") != 1 || count(c, "409 gtin_in_own_request") != 4 {
		t.Fatalf("one GTIN at once: %v", c)
	}
	var n int
	must(testDB.QueryRow(`SELECT count(*) FROM catalog_requests WHERE company_id = $1`, company).Scan(&n))
	if n != 1 {
		t.Fatalf("requests with the GTIN: %d", n)
	}

	card := realCard(t, "piece")
	owner.newOffer(company, card, foam("RACE-1"))
	if c := fire(5, m{"target_product_id": card}); count(c, "201") != 1 || count(c, "409 change_request_open") != 4 {
		t.Fatalf("one change at once: %v", c)
	}
}

// An older app sends details without the model: the saved model stays, in a
// request and in a card edited by a moderator.
func TestModelKeptByOlderClients(t *testing.T) {
	hideRealCards(t)
	owner, company := verifiedSupplier(t)
	f := cardFields(t)
	id := owner.newRequest(company, with(f, "details", m{"model": "M-7"}))
	url := fmt.Sprintf("%s/%d", cr(company), id)
	owner.do("PUT", url, with(f, "details", m{"manufacturer": "Зауыт"}), 204, "", nil)
	var r changeDTO
	owner.do("GET", url, nil, 200, "", &r)
	if r.Details.Model != "M-7" {
		t.Fatalf("request model: %q", r.Details.Model)
	}
	// An explicit empty model clears it.
	owner.do("PUT", url, with(f, "details", m{"model": ""}), 204, "", nil)
	owner.do("GET", url, nil, 200, "", &r)
	if r.Details.Model != "" {
		t.Fatalf("cleared model: %q", r.Details.Model)
	}

	card := realCard(t, "piece")
	_, err := testDB.Exec(`UPDATE products SET model = 'M-9' WHERE id = $1`, card)
	must(err)
	moder := withPermission(t, auth.PermCatalogModerate)
	moder.do("PUT", fmt.Sprintf("/admin/products/%d", card), cardEdit(moder.card(card), "заполнен производитель", "details", m{"manufacturer": "Зауыт"}), 204, "", nil)
	var model string
	must(testDB.QueryRow(`SELECT model FROM products WHERE id = $1`, card).Scan(&model))
	if model != "M-9" {
		t.Fatalf("card model: %q", model)
	}
}
