package router

import (
	"fmt"
	"testing"
)

// testReferences adds test entries to the reference lists (the real lists come
// from the customer) and removes them after the test.
func testReferences(t *testing.T) {
	t.Helper()
	_, err := testDB.Exec(`
		INSERT INTO oked_codes (code, name_kk, name_ru) VALUES ('99.99.1', 'ТЕСТ ОКЭД', 'ТЕСТ ОКЭД'), ('99.99.2', 'ТЕСТ 2', 'ТЕСТ 2')
		ON CONFLICT DO NOTHING;
		INSERT INTO oked_codes (code, name_kk, name_ru, is_active) VALUES ('99.99.9', 'ӨШІРУЛІ', 'ВЫКЛЮЧЕН', FALSE) ON CONFLICT DO NOTHING;
		INSERT INTO tax_regimes (code, name_kk, name_ru) VALUES ('test_regime', 'ТЕСТ РЕЖИМ', 'ТЕСТ РЕЖИМ') ON CONFLICT DO NOTHING`)
	must(err)
	t.Cleanup(func() {
		_, _ = testDB.Exec(`UPDATE companies SET oked = NULL, tax_regime = NULL WHERE oked LIKE '99.99.%' OR tax_regime = 'test_regime'`)
		_, _ = testDB.Exec(`DELETE FROM oked_codes WHERE code LIKE '99.99.%'; DELETE FROM tax_regimes WHERE code = 'test_regime'`)
	})
}

// businessForm is what the registration page sends.
func businessForm() m {
	f := company()
	f["is_supplier"] = false
	extra := m{"legal_form": "too", "oked": "99.99.1", "vat_payer": true, "tax_regime": "test_regime",
		"commercial_name": "Тест Дүкен", "contact_position": "director", "contact_email": "Office@Example.kz",
		"consents": m{"personal_data": true, "terms": true}}
	for k, v := range extra {
		f[k] = v
	}
	return f
}

func with2(f m, kv ...any) m {
	out := m{}
	for k, v := range f {
		out[k] = v
	}
	for i := 0; i < len(kv); i += 2 {
		if kv[i+1] == nil {
			delete(out, kv[i].(string))
		} else {
			out[kv[i].(string)] = kv[i+1]
		}
	}
	return out
}

func TestBusinessRegistration(t *testing.T) {
	testReferences(t)
	guest := newClient(t)

	var opts struct {
		OKED       []struct{ Code string }
		TaxRegimes []struct{ Code string } `json:"tax_regimes"`
		LegalForms []string                `json:"legal_forms"`
	}
	guest.do("GET", "/registration/options", nil, 200, "", &opts)
	if len(opts.OKED) != 2 || len(opts.TaxRegimes) != 1 || len(opts.LegalForms) != 2 {
		t.Fatalf("options: %+v (an inactive code must not be offered)", opts)
	}

	// The check runs without an account and names the first wrong field.
	f := businessForm()
	guest.do("POST", "/registration/check", f, 204, "", nil)
	for _, bad := range []struct {
		body m
		code string
	}{
		{with2(f, "bin", "940740000358"), "invalid_bin"},
		{with2(f, "bin", "12345"), "invalid_bin"},
		{with2(f, "consents", m{"personal_data": true, "terms": false}), "invalid_consent_terms"},
		{with2(f, "consents", m{"personal_data": false, "terms": true}), "invalid_consent_personal_data"},
		{with2(f, "consents", nil), "invalid_consent_personal_data"},
		{with2(f, "oked", "77.77.7"), "invalid_oked"},
		{with2(f, "oked", "99.99.9"), "invalid_oked"},
		{with2(f, "oked", "4673"), "invalid_oked"},
		{with2(f, "tax_regime", "nope"), "invalid_tax_regime"},
		{with2(f, "legal_form", "ao"), "invalid_legal_form"},
		{with2(f, "legal_form", nil), "invalid_legal_form"},
		{with2(f, "vat_payer", nil), "invalid_vat_payer"},
		{with2(f, "contact_position", "king"), "invalid_contact_position"},
		{with2(f, "contact_email", "+77010000000"), "invalid_contact_email"},
		{with2(f, "work_phone", "123"), "invalid_work_phone"},
		{with2(f, "actual_address", " "), "invalid_actual_address"},
		// The commercial name is required by the registration form (12.12.2026).
		{with2(f, "commercial_name", nil), "invalid_commercial_name"},
		{with2(f, "commercial_name", "   "), "invalid_commercial_name"},
	} {
		guest.do("POST", "/registration/check", bad.body, 400, bad.code, nil)
	}

	// The account confirms its email, then the company is created with consents.
	owner, _ := registered(t)
	var created struct{ ID int64 }
	owner.do("POST", "/companies", with2(f, "consents", m{"personal_data": true, "terms": false}), 400, "invalid_consent_terms", nil)
	owner.do("POST", "/companies", with2(f, "commercial_name", " "), 400, "invalid_commercial_name", nil)
	owner.do("POST", "/companies", with2(f, "commercial_name", "  Тест Дүкен  "), 201, "", &created)
	got := details(owner, created.ID)
	for k, want := range map[string]any{"legal_form": "too", "oked": "99.99.1", "vat_payer": true, "tax_regime": "test_regime",
		"commercial_name": "Тест Дүкен", "contact_position": "director", "contact_email": "office@example.kz"} {
		if got[k] != want {
			t.Errorf("%s = %v, want %v", k, got[k], want)
		}
	}
	var consents int
	must(testDB.QueryRow(`SELECT count(*) FROM user_consents WHERE company_id = $1 AND version = '2026-12-11'`, created.ID).Scan(&consents))
	if consents != 2 {
		t.Fatalf("consents recorded: %d", consents)
	}
	if _, err := testDB.Exec(`UPDATE user_consents SET version = 'x' WHERE company_id = $1`, created.ID); err == nil {
		t.Fatal("consents must be append-only")
	}

	// The documents of the form go to the existing private application.
	owner.do("POST", ver(created.ID), nil, 204, "", nil)
	owner.upload(ver(created.ID)+"/documents?kind=registration", "тіркеу.pdf", pdfFile, 204, "")
	owner.upload(ver(created.ID)+"/documents?kind=authority", "жеке куәлік.pdf", pdfFile, 204, "")
	owner.do("POST", ver(created.ID)+"/submit", nil, 204, "", nil)
	mrx := newMRX(t)
	var r struct {
		Requisites struct {
			LegalForm string `json:"legal_form"`
			OKED      string
			VATPayer  *bool  `json:"vat_payer"`
			Regime    string `json:"tax_regime"`
			Email     string `json:"contact_email"`
			Shop      string `json:"commercial_name"`
		}
		Documents []docDTO
	}
	mrx.do("GET", fmt.Sprintf("/mrx/requests/%d", requestID(t, created.ID)), nil, 200, "", &r)
	if r.Requisites.LegalForm != "too" || r.Requisites.OKED != "99.99.1" || r.Requisites.VATPayer == nil || !*r.Requisites.VATPayer ||
		r.Requisites.Regime != "test_regime" || r.Requisites.Email != "office@example.kz" || r.Requisites.Shop != "Тест Дүкен" || len(r.Documents) != 2 {
		t.Fatalf("reviewer sees %+v", r)
	}
}

func TestRegistrationCompatibility(t *testing.T) {
	testReferences(t)
	owner, _ := registered(t)
	// An older client: no new fields, no consents.
	id := owner.createCompany()
	got := details(owner, id)
	for _, k := range []string{"legal_form", "oked", "vat_payer", "tax_regime", "commercial_name", "contact_position", "contact_email"} {
		if got[k] != nil {
			t.Fatalf("%s = %v for an old client", k, got[k])
		}
	}
	// The new fields can be filled in later; an older client's PUT keeps them.
	upd := with2(businessForm(), "consents", nil, "bin", got["bin"])
	owner.do("PUT", fmt.Sprintf("/companies/%d", id), upd, 204, "", nil)
	old := with2(upd, "legal_form", nil, "oked", nil, "vat_payer", nil, "tax_regime", nil, "commercial_name", nil,
		"contact_position", nil, "contact_email", nil, "city", "Астана")
	owner.do("PUT", fmt.Sprintf("/companies/%d", id), old, 204, "", nil)
	got = details(owner, id)
	if got["oked"] != "99.99.1" || got["vat_payer"] != true || got["city"] != "Астана" {
		t.Fatalf("an older client's PUT must keep the new fields: %v", got)
	}
	// The commercial name is optional and can be cleared.
	owner.do("PUT", fmt.Sprintf("/companies/%d", id), with2(upd, "commercial_name", ""), 204, "", nil)
	if got = details(owner, id); got["commercial_name"] != "" {
		t.Fatalf("commercial name: %v", got["commercial_name"])
	}
	// A company without a commercial name is still reviewed and approved as before.
	owner.do("POST", ver(id), nil, 204, "", nil)
	owner.upload(ver(id)+"/documents?kind=registration", "t.pdf", pdfFile, 204, "")
	owner.do("POST", ver(id)+"/submit", nil, 204, "", nil)
	reviewer := newMRX(t)
	var seen struct{ Requisites m }
	reviewer.do("GET", fmt.Sprintf("/mrx/requests/%d", requestID(t, id)), nil, 200, "", &seen)
	if seen.Requisites["commercial_name"] != "" {
		t.Fatalf("reviewer sees %v", seen.Requisites["commercial_name"])
	}
	reviewer.decide(requestID(t, id), 1, "approve", "", 204, "")
	// An unchanged old number without a control digit stays editable; a new one must be valid.
	_, err := testDB.Exec(`UPDATE companies SET bin = '100000000000' WHERE id = $1`, id)
	must(err)
	owner.do("PUT", fmt.Sprintf("/companies/%d", id), with2(upd, "bin", "100000000000"), 204, "", nil)
	owner.do("PUT", fmt.Sprintf("/companies/%d", id), with2(upd, "bin", "940740000358"), 400, "invalid_bin", nil)
	owner.do("POST", "/companies", with2(company(), "bin", "940740000358"), 400, "invalid_bin", nil)
}

func TestNewKeyDetails(t *testing.T) {
	testReferences(t)
	for _, tc := range []struct {
		field string
		value any
	}{{"legal_form", "ip"}, {"vat_payer", false}} {
		owner, _ := registered(t)
		var created struct{ ID int64 }
		form := businessForm()
		owner.do("POST", "/companies", form, 201, "", &created)
		id := created.ID
		bin := details(owner, id)["bin"]
		put := with2(form, "consents", nil, "bin", bin)
		owner.do("POST", ver(id), nil, 204, "", nil)
		owner.upload(ver(id)+"/documents?kind=registration", "t.pdf", pdfFile, 204, "")
		owner.do("POST", ver(id)+"/submit", nil, 204, "", nil)
		// Under review: a key detail is locked, the others are not.
		owner.do("PUT", fmt.Sprintf("/companies/%d", id), with2(put, tc.field, tc.value), 409, "company_in_review", nil)
		owner.do("PUT", fmt.Sprintf("/companies/%d", id), with2(put, "commercial_name", "Басқа"), 204, "", nil)
		mrx := newMRX(t)
		mrx.decide(requestID(t, id), 1, "approve", "", 204, "")
		if v := details(owner, id); v["commercial_name"] != "Басқа" {
			t.Fatalf("non-key change lost: %v", v)
		}
		var status string
		owner.do("GET", fmt.Sprintf("/companies/%d", id), nil, 200, "", &struct{ Verification *string }{&status})
		if status != "approved" {
			t.Fatalf("%s: status %s", tc.field, status)
		}
		// Approved: changing a key detail drops the verification.
		owner.do("PUT", fmt.Sprintf("/companies/%d", id), with2(put, "tax_regime", "test_regime", "oked", "99.99.2"), 204, "", nil)
		owner.do("GET", fmt.Sprintf("/companies/%d", id), nil, 200, "", &struct{ Verification *string }{&status})
		if status != "approved" {
			t.Fatalf("ОКЭД is not a key detail, got %s", status)
		}
		owner.do("PUT", fmt.Sprintf("/companies/%d", id), with2(put, tc.field, tc.value), 204, "", nil)
		owner.do("GET", fmt.Sprintf("/companies/%d", id), nil, 200, "", &struct{ Verification *string }{&status})
		if status != "reverification" {
			t.Fatalf("%s: status after a key change %s", tc.field, status)
		}
	}
}
