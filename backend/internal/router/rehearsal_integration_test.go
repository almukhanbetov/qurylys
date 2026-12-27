package router

// Checks of the release rehearsal on the LOCAL COPY of the production database
// (Catalog 2.0, stage 10; scripts/prod-rehearsal.sh). They run only with
// REHEARSAL_DATABASE_URL pointing at the database qurylys_prodcopy on this
// machine: the schema is not reset, no seed is loaded, every other test of the
// package is skipped. The router runs in the test process: no port, no mail
// (local outbox in a temporary folder), no network. The checks make temporary
// test users, companies and cards (example.kz addresses) in the copy only;
// the copy is removed after the rehearsal. Output: counts, codes and paths,
// never the contents of real rows.

import (
	"database/sql"
	"encoding/json"
	"fmt"
	"io"
	"log/slog"
	"net/url"
	"os"
	"slices"
	"strings"
	"testing"

	"github.com/gin-gonic/gin"

	"github.com/qurylys/qurylys/backend/internal/config"
	"github.com/qurylys/qurylys/backend/internal/delivery"
	"github.com/qurylys/qurylys/backend/internal/templates"
)

var rehearsal bool

func rehearsalMain(m *testing.M, dsn string) int {
	u, err := url.Parse(dsn)
	must(err)
	if h := u.Hostname(); h != "127.0.0.1" && h != "localhost" {
		panic("REHEARSAL_DATABASE_URL must point at this machine, not " + h)
	}
	db, err := sql.Open("pgx", dsn)
	must(err)
	var name string
	must(db.QueryRow("SELECT current_database()").Scan(&name))
	if name != "qurylys_prodcopy" {
		panic("REHEARSAL_DATABASE_URL must point at the production copy qurylys_prodcopy, not " + name)
	}
	gin.SetMode(gin.TestMode)
	testDB, rehearsal = db, true
	outboxDir, err = os.MkdirTemp("", "qurylys-rehearsal-outbox")
	must(err)
	testRouter = New(config.Config{AppEnv: config.EnvTest, PublicSiteURL: testSite}, db, slog.New(slog.NewTextHandler(io.Discard, nil)),
		delivery.New(delivery.ModeLocal, outboxDir, delivery.SMTPConfig{}, nil))
	code := m.Run()
	_ = os.RemoveAll(outboxDir)
	_ = db.Close()
	return code
}

func requireRehearsal(t *testing.T) {
	t.Helper()
	if !rehearsal {
		t.Skip("REHEARSAL_DATABASE_URL is not set: the production copy checks run only in scripts/prod-rehearsal.sh")
	}
}

func (c *client) status(method, path string) (int, string, string) {
	w := c.send(c.request(method, path, nil))
	return w.Code, w.Body.String(), w.Header().Get("Cache-Control")
}

// keys lists every object key of a JSON document.
func keys(body string) map[string]bool {
	out := map[string]bool{}
	var walk func(v any)
	walk = func(v any) {
		switch x := v.(type) {
		case map[string]any:
			for k, e := range x {
				out[k] = true
				walk(e)
			}
		case []any:
			for _, e := range x {
				walk(e)
			}
		}
	}
	var v any
	if json.Unmarshal([]byte(body), &v) == nil {
		walk(v)
	}
	return out
}

func column(q string) (out []string) {
	rows, err := testDB.Query(q)
	must(err)
	defer rows.Close()
	for rows.Next() {
		var s string
		must(rows.Scan(&s))
		out = append(out, s)
	}
	return
}

// TestRehearsalAccess: who sees what, on the real data of the copy.
func TestRehearsalAccess(t *testing.T) {
	requireRehearsal(t)
	var real int64
	must(testDB.QueryRow(`SELECT min(id) FROM companies WHERE NOT is_demo`).Scan(&real))
	private := []string{
		fmt.Sprintf("/companies/%d", real), fmt.Sprintf("/companies/%d/offers", real), fmt.Sprintf("/companies/%d/catalog-requests", real),
		fmt.Sprintf("/companies/%d/prices?product_id=1", real), fmt.Sprintf("/companies/%d/verification", real),
	}
	platform := []string{"/admin/users", "/admin/companies", "/admin/audit", "/catalog/moderation/requests"}

	guest := newClient(t)
	for _, p := range append(append(slices.Clone(private), platform...), "/me/sessions") {
		if code, _, _ := guest.status("GET", p); code != 401 {
			t.Errorf("guest %s: %d, want 401", p, code)
		}
	}
	stranger, _ := registered(t)
	for _, p := range append(slices.Clone(private), platform...) {
		if code, _, _ := stranger.status("GET", p); code != 403 && code != 404 {
			t.Errorf("a user of no company %s: %d, want 403 or 404", p, code)
		}
	}

	// SA: the platform lists, without secrets; the catalogue only with its permission.
	sa := newSA(t)
	for _, p := range []string{"/admin/users", "/admin/companies", "/admin/audit", fmt.Sprintf("/admin/companies/%d", real)} {
		code, body, cache := sa.status("GET", p)
		if code != 200 || cache != "no-store" {
			t.Errorf("SA %s: %d %q", p, code, cache)
		}
		for _, k := range []string{"password", "password_hash", "token", "secret", "ip", "ip_address", "otp"} {
			if keys(body)[k] {
				t.Errorf("SA %s: key %q in the answer", p, k)
			}
		}
		if strings.Contains(body, "$argon2") || strings.Contains(body, "$2a$") {
			t.Errorf("SA %s: a password hash in the answer", p)
		}
	}
	if code, _, _ := sa.status("GET", "/catalog/moderation/requests"); code != 403 {
		t.Errorf("SA without catalog.moderate reads the moderation queue: %d", code)
	}
	if code, _, _ := newMRX(t).status("GET", "/catalog/moderation/requests"); code != 403 {
		t.Errorf("MRX without catalog.moderate reads the moderation queue: %d", code)
	}
	if code, _, _ := newModerator(t).status("GET", "/catalog/moderation/requests"); code != 200 {
		t.Errorf("moderator: %d", code)
	}

	// Public answers: no BIN, contact, wholesale or secret of any real row.
	paths := []string{"/products", "/products?sort=price_asc", "/products?q=a", "/suppliers", "/brands", "/categories/tree", "/health"}
	for _, id := range column(`SELECT id::text FROM products WHERE is_active ORDER BY id`) {
		paths = append(paths, "/products/"+id, "/products/"+id+"/offers")
	}
	for _, s := range column(`SELECT slug FROM companies WHERE is_supplier AND slug IS NOT NULL ORDER BY id`) {
		paths = append(paths, "/suppliers/"+url.PathEscape(s))
	}
	secrets := column(`SELECT bin FROM companies WHERE bin IS NOT NULL AND bin <> ''
		UNION SELECT email FROM users WHERE email IS NOT NULL UNION SELECT phone FROM users WHERE phone IS NOT NULL`)
	offers, checked := 0, 0
	for _, p := range paths {
		code, body, _ := guest.status("GET", p)
		if code >= 500 {
			t.Errorf("guest %s: %d", p, code)
		}
		if code != 200 {
			continue
		}
		checked++
		k := keys(body)
		for _, bad := range []string{"bin", "email", "phone", "work_phone", "legal_address", "actual_address", "wholesale", "large_wholesale", "price_tiers", "tiers", "password_hash"} {
			if k[bad] {
				t.Errorf("guest %s: key %q", p, bad)
			}
		}
		for _, s := range secrets {
			if len(s) >= 6 && strings.Contains(body, s) {
				t.Errorf("guest %s: a BIN, e-mail or phone of a real row is in the answer", p)
				break
			}
		}
		if strings.HasSuffix(p, "/offers") {
			// Demo offers are shown apart, marked is_demo (R7); public_offers holds the real ones.
			var x struct {
				Data []struct {
					IsDemo bool `json:"is_demo"`
				}
			}
			_ = json.Unmarshal([]byte(body), &x)
			for _, o := range x.Data {
				if !o.IsDemo {
					offers++
				}
			}
		}
	}
	var public int
	must(testDB.QueryRow(`SELECT count(*) FROM public_offers`).Scan(&public))
	if offers != public {
		t.Errorf("real offers through the API %d, in public_offers %d", offers, public)
	}
	t.Logf("public answers checked: %d; public offers: %d", checked, public)

	// Wholesale: a verified buyer sees the tiers of a real public offer; unverified does not.
	var card sql.NullInt64
	must(testDB.QueryRow(`SELECT min(p.product_id) FROM public_offers p JOIN offer_price_tiers t ON t.offer_id = p.id`).Scan(&card))
	buyer, _ := registered(t)
	var x struct{ ID int64 }
	buyer.do("POST", "/companies", with(company(), "is_supplier", false), 201, "", &x)
	prices := fmt.Sprintf("/companies/%d/prices?product_id=%d", x.ID, card.Int64)
	if !card.Valid {
		t.Log("no public offer with wholesale tiers on the copy: the positive wholesale check has no data")
		return
	}
	buyer.do("GET", prices, nil, 403, "wholesale_not_allowed", nil)
	buyer.do("POST", ver(x.ID), nil, 204, "", nil)
	buyer.upload(ver(x.ID)+"/documents?kind=registration", "талон.pdf", pdfFile, 204, "")
	buyer.do("POST", ver(x.ID)+"/submit", nil, 204, "", nil)
	newMRX(t).decide(requestID(t, x.ID), 1, "approve", "", 204, "")
	var got closedPrices
	buyer.do("GET", prices, nil, 200, "", &got)
	if len(got.Offers) == 0 {
		t.Error("a verified buyer sees no wholesale on a real offer with tiers")
	}
	guest.do("GET", prices, nil, 401, "unauthorized", nil)
	stranger.do("GET", prices, nil, 404, "company_not_found", nil)
}

// TestRehearsalTemplates: after the import, every template opens for its
// categories on the real tree, a moderator makes a card by each one with
// every field, and the old app is asked to update only for multi_enum.
func TestRehearsalTemplates(t *testing.T) {
	requireRehearsal(t)
	files := templateFiles(t)
	mod := newModerator(t)
	var opened, cards, fields int
	var multi []string
	for _, f := range files {
		var tp templates.Template
		for i, slug := range f.Categories {
			var raw json.RawMessage
			mod.do("GET", fmt.Sprintf("/categories/%d/template", categoryID(slug)), nil, 200, "", &raw)
			opened++
			if i == 0 {
				must(json.Unmarshal(raw, &tp))
			}
		}
		fields += len(tp.Attributes)
		for _, a := range tp.Attributes {
			if a.Type == templates.TypeMultiEnum {
				multi = append(multi, f.Categories[0])
				break
			}
		}
		w := mod.send(mod.request("POST", "/admin/products", card(f, tp, fill(tp, true, nil))))
		if w.Code != 201 {
			t.Errorf("%s: a card with every field: %d %s", f.Code, w.Code, w.Body.String())
			continue
		}
		cards++
	}
	var options int
	must(testDB.QueryRow(`SELECT count(*) FROM product_attribute_options`).Scan(&options))
	t.Logf("templates %d, categories opened %d, fields %d, cards made %d, templates with multi_enum %d, multi_enum values stored %d",
		len(files), opened, fields, cards, len(multi), options)
	if cards != len(files) || len(multi) == 0 || options == 0 {
		t.Errorf("cards %d of %d, multi_enum templates %d, stored options %d", cards, len(files), len(multi), options)
	}

	// The mobile app 1.0 knows no multi_enum: it is asked to update, not shown a broken form.
	plain := ""
	for _, f := range files {
		if !slices.Contains(multi, f.Categories[0]) {
			plain = f.Categories[0]
			break
		}
	}
	for _, c := range []struct {
		slug, agent, features string
		status                int
	}{
		{multi[0], "QURYLYS-Mobile/1.0", "", 409},
		{multi[0], "QURYLYS-Mobile/1.1", "groups, multi_enum", 200},
		{multi[0], "Mozilla/5.0", "", 200},
		{plain, "QURYLYS-Mobile/1.0", "", 200},
	} {
		r := mod.request("GET", fmt.Sprintf("/categories/%d/template", categoryID(c.slug)), nil)
		r.Header.Set("User-Agent", c.agent)
		if c.features != "" {
			r.Header.Set("X-Qurylys-Features", c.features)
		}
		w := mod.send(r)
		if w.Code != c.status || (c.status == 409) != strings.Contains(w.Body.String(), "client_update_required") {
			t.Errorf("%s %q %q: %d", c.slug, c.agent, c.features, w.Code)
		}
	}
}

// TestRehearsalRequest: the supplier's way on the real tree — a request by a
// v2 template with photos, the moderator's GTIN check and approval, a card.
func TestRehearsalRequest(t *testing.T) {
	requireRehearsal(t)
	owner, company := verifiedSupplier(t)
	mo := newModerator(t)
	var tp templates.Template
	var cat int64 = categoryID("cement")
	mo.do("GET", fmt.Sprintf("/categories/%d/template", cat), nil, 200, "", &tp)
	f := with(cardFields(t), "category_id", cat, "unit", tp.Units[0], "characteristics", asM(fill(tp, true, nil)))
	id := owner.newRequest(company, f)
	owner.do("POST", fmt.Sprintf("%s/%d/submit", cr(company), id), nil, 204, "", nil)
	mo.confirm(id, 1, 204, "")
	mo.moderate(id, 1, "approve", "", 204, "")
	var r reqDTO
	owner.do("GET", fmt.Sprintf("%s/%d", cr(company), id), nil, 200, "", &r)
	if r.Status != "approved" || r.ProductID == nil {
		t.Fatalf("request: %s", r.Status)
	}
	code, _, _ := newClient(t).status("GET", fmt.Sprintf("/products/%d", *r.ProductID))
	t.Logf("request approved, card public: %d", code)
}
