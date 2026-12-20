package router

import (
	"bytes"
	"context"
	"fmt"
	"slices"
	"strings"
	"testing"

	"github.com/qurylys/qurylys/backend/internal/auth"
)

// otherSAs takes SA away from every holder but keep for the rest of the test,
// so that keep is the last one, and gives it back afterwards.
func otherSAs(t *testing.T, keep int64) {
	t.Helper()
	rows, err := testDB.Query(`DELETE FROM platform_roles WHERE role = 'sa' AND user_id <> $1 RETURNING user_id`, keep)
	must(err)
	var ids []int64
	for rows.Next() {
		var id int64
		must(rows.Scan(&id))
		ids = append(ids, id)
	}
	must(rows.Err())
	rows.Close()
	t.Cleanup(func() {
		for _, id := range ids {
			_, _ = testDB.Exec(`INSERT INTO platform_roles (user_id, role) VALUES ($1, 'sa') ON CONFLICT DO NOTHING`, id)
		}
	})
}

func auditCount(t *testing.T, action string, target int64) (n int) {
	t.Helper()
	must(testDB.QueryRow(`SELECT count(*) FROM audit_events WHERE action = $1 AND target_user_id = $2`, action, target).Scan(&n))
	return n
}

func TestSuperAdminSignIn(t *testing.T) {
	// The SA code proves nothing by itself: the role must be assigned.
	u, umail := registered(t)
	newClient(t).do("POST", "/auth/login", m{"contact": umail, "password": pass, "role_code": "SA"}, 403, "role_not_assigned", nil)
	if slices.Contains(u.me().RoleCodes, "SA") {
		t.Fatal("SA code offered to a user without the role")
	}

	mail := newEmail()
	id, err := auth.NewRepository(testDB).CreateSA(context.Background(), "Суперадмин", "email", mail, auth.HashPassword(pass))
	must(err)

	// A plain sign-in works, but the role does not act without the second factor.
	plain := newClient(t)
	plain.do("POST", "/auth/login", m{"contact": mail, "password": pass}, 204, "", nil)
	me := plain.me()
	if len(me.PlatformRoles) != 0 || !slices.Contains(me.RoleCodes, "SA") {
		t.Fatalf("plain session: %+v", me)
	}
	plain.do("GET", "/admin/users", nil, 403, "forbidden", nil)

	// A wrong password sends nothing.
	before := len(messages(t, mail))
	newClient(t).do("POST", "/auth/login", m{"contact": mail, "password": "wrong-password-1", "role_code": "SA"}, 401, "invalid_credentials", nil)
	if len(messages(t, mail)) != before {
		t.Fatal("a code was sent after a wrong password")
	}

	// Password, then the code: an SA session.
	c := newClient(t)
	var x ch
	c.do("POST", "/auth/login", m{"contact": mail, "password": pass, "role_code": "sa"}, 202, "", &x)
	if x.Challenge == "" {
		t.Fatal("no challenge")
	}
	c.do("GET", "/admin/users", nil, 401, "unauthorized", nil) // no session yet
	code := lastCode(t, mail)
	c.do("POST", "/auth/login/confirm", m{"challenge": x.Challenge, "code": "000000"}, 400, "invalid_code", nil)
	// A code of another purpose does not open the session.
	c.do("POST", "/auth/register/confirm", m{"challenge": x.Challenge, "code": code}, 400, "invalid_code", nil)
	c.do("POST", "/auth/login/confirm", m{"challenge": x.Challenge, "code": code}, 204, "", nil)
	if r := c.me().PlatformRoles; len(r) != 1 || r[0] != "sa" {
		t.Fatalf("SA session roles: %v", r)
	}
	c.do("GET", "/admin/users", nil, 200, "", nil)
	// Single use.
	newClient(t).do("POST", "/auth/login/confirm", m{"challenge": x.Challenge, "code": code}, 400, "invalid_code", nil)
	if auditCount(t, "user.signed_in_sa", id) != 1 {
		t.Fatal("SA sign-in not audited")
	}

	// The role is checked again when the code arrives.
	y := newClient(t)
	var z ch
	y.do("POST", "/auth/login", m{"contact": mail, "password": pass, "role_code": "SA"}, 202, "", &z)
	other := newSA(t)
	other.do("PUT", fmt.Sprintf("/admin/users/%d/sa", id), m{"enabled": false}, 204, "", nil)
	y.do("POST", "/auth/login/confirm", m{"challenge": z.Challenge, "code": lastCode(t, mail)}, 400, "invalid_code", nil)
	// ...and the open SA session stops acting at once.
	c.do("GET", "/admin/users", nil, 403, "forbidden", nil)

	// Registration never yields SA.
	for _, k := range []string{"role", "platform_roles", "role_code"} {
		newClient(t).do("POST", "/auth/register", m{"full_name": "Х", "contact": newEmail(), "password": pass, k: "sa"}, 400, "invalid_body", nil)
	}
}

func TestSuperAdminGrantsAndLastSA(t *testing.T) {
	ad := newSA(t)
	adID := ad.me().ID
	u, umail := registered(t)
	uid := u.me().ID

	// SA grants SA; the new holder acts only after the second factor.
	u.do("PUT", fmt.Sprintf("/admin/users/%d/sa", adID), m{"enabled": false}, 403, "forbidden", nil)
	ad.do("PUT", fmt.Sprintf("/admin/users/%d/sa", uid), m{"enabled": true}, 204, "", nil)
	ad.do("PUT", fmt.Sprintf("/admin/users/%d/sa", uid), m{"enabled": true}, 204, "", nil) // idempotent
	if auditCount(t, "platform_role.granted", uid) != 1 {
		t.Fatal("grant not audited once")
	}
	if len(u.me().PlatformRoles) != 0 {
		t.Fatal("SA acted without the second factor")
	}
	u2 := loginSA(t, umail)
	u2.do("GET", "/admin/users", nil, 200, "", nil)
	ad.do("PUT", "/admin/users/999999999/sa", m{"enabled": true}, 404, "not_found", nil)

	// ad is the last SA but for u; u may take SA from ad.
	otherSAs(t, adID)
	ad.do("PUT", fmt.Sprintf("/admin/users/%d/sa", uid), m{"enabled": true}, 204, "", nil)
	u2.do("PUT", fmt.Sprintf("/admin/users/%d/sa", adID), m{"enabled": false}, 204, "", nil)
	ad.do("GET", "/admin/users", nil, 403, "forbidden", nil)
	// Now u is the last one: neither the role nor the account can be taken.
	u2.do("PUT", fmt.Sprintf("/admin/users/%d/sa", uid), m{"enabled": false}, 409, "last_super_admin", nil)
	u2.do("PUT", fmt.Sprintf("/admin/users/%d/status", uid), m{"blocked": true}, 409, "self_action", nil)
	if _, err := testDB.Exec(`UPDATE users SET status = 'blocked' WHERE id = $1`, uid); err == nil {
		t.Fatal("the database blocked the last SA")
	}
	if _, err := testDB.Exec(`DELETE FROM platform_roles WHERE user_id = $1 AND role = 'sa'`, uid); err == nil {
		t.Fatal("the database revoked the last SA")
	}
	if _, err := testDB.Exec(`DELETE FROM users WHERE id = $1`, uid); err == nil {
		t.Fatal("the database deleted the last SA")
	}
	// A blocked holder does not count as an active SA.
	_, err := testDB.Exec(`INSERT INTO platform_roles (user_id, role) VALUES ($1, 'sa')`, adID)
	must(err)
	u2.do("PUT", fmt.Sprintf("/admin/users/%d/status", adID), m{"blocked": true}, 204, "", nil)
	u2.do("PUT", fmt.Sprintf("/admin/users/%d/sa", uid), m{"enabled": false}, 409, "last_super_admin", nil)
	u2.do("PUT", fmt.Sprintf("/admin/users/%d/status", adID), m{"blocked": false}, 204, "", nil)
	u2.do("PUT", fmt.Sprintf("/admin/users/%d/sa", uid), m{"enabled": false}, 204, "", nil)
}

func TestSuperAdminBlocksUsers(t *testing.T) {
	ad := newSA(t)
	u, umail := registered(t)
	uid := u.me().ID
	mrx := newMRX(t)

	mrx.do("PUT", fmt.Sprintf("/admin/users/%d/status", uid), m{"blocked": true}, 403, "forbidden", nil)
	ad.do("PUT", fmt.Sprintf("/admin/users/%d/status", uid), m{"blocked": true}, 204, "", nil)
	u.do("GET", "/me", nil, 401, "unauthorized", nil) // sessions end at once
	newClient(t).do("POST", "/auth/login", m{"contact": umail, "password": pass}, 401, "invalid_credentials", nil)
	ad.do("PUT", fmt.Sprintf("/admin/users/%d/sa", uid), m{"enabled": true}, 409, "user_blocked", nil)
	var v struct {
		Status  string
		History []struct{ Action string }
	}
	ad.do("GET", fmt.Sprintf("/admin/users/%d", uid), nil, 200, "", &v)
	if v.Status != "blocked" || len(v.History) == 0 || v.History[0].Action != "user.blocked" {
		t.Fatalf("user card: %+v", v)
	}

	ad.do("PUT", fmt.Sprintf("/admin/users/%d/status", uid), m{"blocked": false}, 204, "", nil)
	newClient(t).do("POST", "/auth/login", m{"contact": umail, "password": pass}, 204, "", nil)
	if auditCount(t, "user.blocked", uid) != 1 || auditCount(t, "user.unblocked", uid) != 1 {
		t.Fatal("blocking not audited")
	}
	ad.do("PUT", fmt.Sprintf("/admin/users/%d/status", ad.me().ID), m{"blocked": true}, 409, "self_action", nil)
	ad.do("PUT", "/admin/users/999999999/status", m{"blocked": true}, 404, "not_found", nil)
}

func TestSuperAdminSuspendsCompanies(t *testing.T) {
	ad := newSA(t)
	owner, _ := registered(t)
	id := owner.createCompany()
	path := fmt.Sprintf("/admin/companies/%d/status", id)

	owner.do("PUT", path, m{"suspended": true}, 403, "forbidden", nil)
	newMRX(t).do("PUT", path, m{"suspended": true}, 403, "forbidden", nil)
	ad.do("PUT", path, m{"suspended": true}, 204, "", nil)
	owner.do("PUT", fmt.Sprintf("/companies/%d", id), company(), 403, "company_suspended", nil)
	var c struct{ Company struct{ Status string } }
	ad.do("GET", fmt.Sprintf("/admin/companies/%d/members", id), nil, 200, "", &c)
	if c.Company.Status != "suspended" {
		t.Fatalf("status: %+v", c)
	}
	ad.do("PUT", path, m{"suspended": false}, 204, "", nil)
	owner.do("PUT", fmt.Sprintf("/companies/%d", id), company(), 204, "", nil)
	var n int
	must(testDB.QueryRow(`SELECT count(*) FROM audit_events WHERE company_id = $1 AND action IN ('company.suspended', 'company.resumed')`, id).Scan(&n))
	if n != 2 {
		t.Fatalf("audit: %d", n)
	}

	var demo int64
	if err := testDB.QueryRow(`SELECT id FROM companies WHERE is_demo LIMIT 1`).Scan(&demo); err == nil {
		ad.do("PUT", fmt.Sprintf("/admin/companies/%d/status", demo), m{"suspended": true}, 409, "demo_company", nil)
	}
	ad.do("PUT", "/admin/companies/999999999/status", m{"suspended": true}, 404, "not_found", nil)
}

func TestSuperAdminDashboard(t *testing.T) {
	ad := newSA(t)
	type dash struct {
		Users struct {
			Total, Active, Blocked int
		}
		Access struct {
			SA, MRX     int
			Permissions map[string]int
		}
		Companies struct{ Total, Suspended, Demo int }
	}
	var before, after dash
	ad.do("GET", "/admin/dashboard", nil, 200, "", &before)
	u, _ := registered(t)
	id := u.createCompany()
	ad.do("PUT", fmt.Sprintf("/admin/users/%d/status", u.me().ID), m{"blocked": true}, 204, "", nil)
	ad.do("PUT", fmt.Sprintf("/admin/companies/%d/status", id), m{"suspended": true}, 204, "", nil)
	ad.do("GET", "/admin/dashboard", nil, 200, "", &after)
	if after.Users.Total != before.Users.Total+1 || after.Users.Blocked != before.Users.Blocked+1 || after.Users.Active != before.Users.Active ||
		after.Companies.Total != before.Companies.Total+1 || after.Companies.Suspended != before.Companies.Suspended+1 ||
		after.Access.SA < 1 || len(after.Access.Permissions) != 3 {
		t.Fatalf("dashboard: %+v -> %+v", before, after)
	}
	// Not for anyone else, the plain session of an SA included.
	newMRX(t).do("GET", "/admin/dashboard", nil, 403, "forbidden", nil)
	newClient(t).do("GET", "/admin/dashboard", nil, 401, "unauthorized", nil)
	if c := httpNoStore(t, ad, "/admin/dashboard"); !c {
		t.Fatal("dashboard is cacheable")
	}
}

func httpNoStore(t *testing.T, c *client, path string) bool {
	t.Helper()
	w := c.send(c.request("GET", path, nil))
	return w.Header().Get("Cache-Control") == "no-store"
}

func TestSuperAdminSignsUsersOut(t *testing.T) {
	ad := newSA(t)
	u, umail := registered(t)
	uid := u.me().ID
	second := newClient(t)
	second.do("POST", "/auth/login", m{"contact": umail, "password": pass}, 204, "", nil)
	var v struct{ Sessions int }
	ad.do("GET", fmt.Sprintf("/admin/users/%d", uid), nil, 200, "", &v)
	if v.Sessions != 2 {
		t.Fatalf("sessions: %d", v.Sessions)
	}
	newMRX(t).do("POST", fmt.Sprintf("/admin/users/%d/sessions/revoke", uid), nil, 403, "forbidden", nil)
	var r struct{ Sessions int }
	ad.do("POST", fmt.Sprintf("/admin/users/%d/sessions/revoke", uid), nil, 200, "", &r)
	if r.Sessions != 2 {
		t.Fatalf("revoked: %d", r.Sessions)
	}
	u.do("GET", "/me", nil, 401, "unauthorized", nil)
	second.do("GET", "/me", nil, 401, "unauthorized", nil)
	// Signing out is not blocking: the user signs in again.
	newClient(t).do("POST", "/auth/login", m{"contact": umail, "password": pass}, 204, "", nil)
	if auditCount(t, "user.sessions_revoked", uid) != 1 {
		t.Fatal("not audited")
	}
	ad.do("POST", fmt.Sprintf("/admin/users/%d/sessions/revoke", ad.me().ID), nil, 409, "self_action", nil)
	ad.do("POST", "/admin/users/999999999/sessions/revoke", nil, 404, "not_found", nil)
}

func TestSuperAdminCodeLimits(t *testing.T) {
	mail := newEmail()
	_, err := auth.NewRepository(testDB).CreateSA(context.Background(), "Суперадмин", "email", mail, auth.HashPassword(pass))
	must(err)
	start := func() (*client, string) {
		c := newClient(t)
		var x ch
		c.do("POST", "/auth/login", m{"contact": mail, "password": pass, "role_code": "SA"}, 202, "", &x)
		return c, x.Challenge
	}
	// Five wrong codes spend the challenge: the right code no longer works.
	c, ch1 := start()
	for range 5 {
		c.do("POST", "/auth/login/confirm", m{"challenge": ch1, "code": "999999"}, 400, "invalid_code", nil)
	}
	c.do("POST", "/auth/login/confirm", m{"challenge": ch1, "code": lastCode(t, mail)}, 400, "invalid_code", nil)
	// An expired code does not work either.
	c, ch2 := start()
	code := lastCode(t, mail)
	_, err = testDB.Exec(`UPDATE auth_challenges SET expires_at = now() - interval '1 second' WHERE purpose = 'login_mfa' AND consumed_at IS NULL AND contact = $1`, mail)
	must(err)
	c.do("POST", "/auth/login/confirm", m{"challenge": ch2, "code": code}, 400, "invalid_code", nil)
	// A password change elsewhere cancels a pending code.
	c, ch3 := start()
	code = lastCode(t, mail)
	plain := newClient(t)
	plain.do("POST", "/auth/login", m{"contact": mail, "password": pass}, 204, "", nil)
	plain.do("POST", "/me/password", m{"current_password": pass, "password": pass + "-2"}, 204, "", nil)
	c.do("POST", "/auth/login/confirm", m{"challenge": ch3, "code": code}, 400, "invalid_code", nil)
	// Codes go out at most five times in 15 minutes per contact.
	for range 2 {
		x := newClient(t)
		x.do("POST", "/auth/login", m{"contact": mail, "password": pass + "-2", "role_code": "SA"}, 202, "", nil)
	}
	newClient(t).do("POST", "/auth/login", m{"contact": mail, "password": pass + "-2", "role_code": "SA"}, 429, "too_many_requests", nil)
}

type saCompanyCard struct {
	ID                 int64
	Name               string
	BIN                *string
	LegalAddress       *string `json:"legal_address"`
	SubmittedRequestID *int64  `json:"submitted_request_id"`
	Members            []struct {
		UserID int64 `json:"user_id"`
		Email  *string
		Role   string
	}
}

func TestSuperAdminCompanies(t *testing.T) {
	ad := newSA(t)
	owner, email, id := submitted(t)
	var card saCompanyCard
	ad.do("GET", fmt.Sprintf("/admin/companies/%d", id), nil, 200, "", &card)
	if card.ID != id || card.BIN == nil || card.LegalAddress == nil || card.SubmittedRequestID == nil ||
		len(card.Members) != 1 || card.Members[0].UserID != owner.me().ID || card.Members[0].Email == nil || *card.Members[0].Email != email {
		t.Fatalf("card: %+v", card)
	}
	if body := ad.raw(fmt.Sprintf("/admin/companies/%d", id)); strings.Contains(body, "password") || strings.Contains(body, "token") {
		t.Fatalf("secret field in card: %s", body)
	}
	var p struct {
		Items []struct {
			ID           int64
			Verification string
		}
		Total int
	}
	ad.do("GET", "/admin/companies?verification=in_review&type=supplier&demo=real&status=active&q="+*card.BIN, nil, 200, "", &p)
	if p.Total != 1 || p.Items[0].ID != id || p.Items[0].Verification != "in_review" {
		t.Fatalf("filtered: %+v", p)
	}
	ad.do("GET", "/admin/companies?verification=approved&q="+*card.BIN, nil, 200, "", &p)
	if p.Total != 0 {
		t.Fatalf("approved filter: %+v", p)
	}
	for _, q := range []string{"type=x", "status=x", "verification=x", "demo=x"} {
		badRequest(t, ad, "/admin/companies?"+q)
	}
	ad.do("GET", "/admin/companies/999999999", nil, 404, "not_found", nil)
	newMRX(t).do("GET", fmt.Sprintf("/admin/companies/%d", id), nil, 403, "forbidden", nil)
	owner.do("GET", fmt.Sprintf("/admin/companies/%d", id), nil, 403, "forbidden", nil)
	if !httpNoStore(t, ad, fmt.Sprintf("/admin/companies/%d", id)) {
		t.Fatal("card is cacheable")
	}
}

func TestSuperAdminVerificationReadOnly(t *testing.T) {
	ad := newSA(t)
	_, _, company := submitted(t)
	req := requestID(t, company)
	var list struct {
		Items []struct {
			ID        int64
			CompanyID int64 `json:"company_id"`
			Status    string
		}
		Total int
	}
	var bin string
	must(testDB.QueryRow(`SELECT bin FROM companies WHERE id = $1`, company).Scan(&bin))
	ad.do("GET", "/admin/verification?status=in_review&q="+bin, nil, 200, "", &list)
	if list.Total != 1 || list.Items[0].ID != req || list.Items[0].CompanyID != company {
		t.Fatalf("list: %+v", list)
	}
	var v struct {
		reviewDTO
		CompanyID int64 `json:"company_id"`
	}
	ad.do("GET", fmt.Sprintf("/admin/verification/%d", req), nil, 200, "", &v)
	if v.ID != req || v.CompanyID != company || len(v.Documents) != 1 || v.Status != "in_review" {
		t.Fatalf("view: %+v", v)
	}
	doc := fmt.Sprintf("/admin/verification/%d/documents/%d", req, v.Documents[0].ID)
	w := ad.send(ad.request("GET", doc, nil))
	if w.Code != 200 || !bytes.Equal(w.Body.Bytes(), pdfFile) || w.Header().Get("Cache-Control") != "no-store" {
		t.Fatalf("document: %d %q", w.Code, w.Header().Get("Cache-Control"))
	}
	// Every opening is written, without the document itself.
	var n int
	var d string
	must(testDB.QueryRow(`SELECT count(*), max(details::text) FROM audit_events WHERE action = 'verification.document_viewed'
		AND company_id = $1 AND actor_user_id = $2`, company, ad.me().ID).Scan(&n, &d))
	if n != 1 || strings.Contains(d, "PDF") || !strings.Contains(d, `"document_id"`) {
		t.Fatalf("document view audit: %d %s", n, d)
	}
	ad.send(ad.request("GET", doc, nil))
	must(testDB.QueryRow(`SELECT count(*) FROM audit_events WHERE action = 'verification.document_viewed' AND company_id = $1`, company).Scan(&n))
	if n != 2 {
		t.Fatalf("second opening not written: %d", n)
	}
	ad.do("GET", fmt.Sprintf("/admin/verification/%d/documents/999999999", req), nil, 404, "not_found", nil)
	// The SA does not decide: the MRX routes stay closed to them.
	ad.decide(req, 1, "approve", "", 403, "forbidden")
	ad.do("GET", fmt.Sprintf("/mrx/requests/%d", req), nil, 403, "forbidden", nil)
	mrx := newMRX(t)
	mrx.do("GET", fmt.Sprintf("/admin/verification/%d", req), nil, 403, "forbidden", nil)
	mrx.do("GET", doc, nil, 403, "forbidden", nil)
	newClient(t).do("GET", "/admin/verification", nil, 401, "unauthorized", nil)
	badRequest(t, ad, "/admin/verification?status=draft")
	// Drafts are not shown.
	o, _ := registered(t)
	draft := o.createCompany()
	o.do("POST", ver(draft), nil, 204, "", nil)
	ad.do("GET", fmt.Sprintf("/admin/verification/%d", requestID(t, draft)), nil, 404, "not_found", nil)
}

type journal struct {
	Items []struct {
		Source  string
		ID      int64
		Action  string
		Actor   *struct{ ID int64 }
		Company *struct{ ID int64 }
		Target  *struct{ ID int64 }
		Details map[string]any
	}
	Total int
}

func badRequest(t *testing.T, c *client, path string) {
	t.Helper()
	if w := c.send(c.request("GET", path, nil)); w.Code != 400 {
		t.Fatalf("GET %s: %d %s, want 400", path, w.Code, w.Body.String())
	}
}

func viewCount(t *testing.T, actor int64) (n int) {
	t.Helper()
	must(testDB.QueryRow(`SELECT count(*) FROM audit_events WHERE action = 'audit.viewed' AND actor_user_id = $1`, actor).Scan(&n))
	return n
}

func TestSuperAdminJournal(t *testing.T) {
	ad := newSA(t)
	adID := ad.me().ID
	_, _, company := submitted(t)
	req := requestID(t, company)
	mrx := newMRX(t)
	mrx.decide(req, 1, "approve", "", 204, "")
	u, _ := registered(t)
	uid := u.me().ID
	ad.do("PUT", fmt.Sprintf("/admin/users/%d/status", uid), m{"blocked": true}, 204, "", nil)

	var j journal
	ad.do("GET", fmt.Sprintf("/admin/audit?source=security&user=%d", uid), nil, 200, "", &j)
	if j.Total < 1 || j.Items[0].Source != "security" || j.Items[0].Target == nil || j.Items[0].Target.ID != uid {
		t.Fatalf("security: %+v", j)
	}
	j = journal{}
	ad.do("GET", fmt.Sprintf("/admin/audit?source=verification&company=%d", company), nil, 200, "", &j)
	seen := map[string]int{}
	for _, e := range j.Items {
		if e.Source != "verification" {
			t.Fatalf("source: %+v", e)
		}
		seen[e.Action]++
	}
	if seen["verification.request_submitted"] != 1 || seen["verification.request_approved"] != 1 {
		t.Fatalf("verification events: %v", seen)
	}
	// Without a source, offers are left out and every event is shown once.
	j = journal{}
	ad.do("GET", fmt.Sprintf("/admin/audit?company=%d", company), nil, 200, "", &j)
	keys := map[string]bool{}
	for _, e := range j.Items {
		k := fmt.Sprintf("%s/%d", e.Source, e.ID)
		if keys[k] || e.Source == "offers" {
			t.Fatalf("duplicate or offer: %+v", e)
		}
		keys[k] = true
	}
	// Details are the allowed keys only.
	_, err := testDB.Exec(`INSERT INTO audit_events (actor_user_id, target_user_id, action, details)
		VALUES ($1, $2, 'user.test_event', '{"role":"sa","password":"x","nested":{"a":1},"ip":"127.0.0.1"}')`, adID, uid)
	must(err)
	j = journal{}
	ad.do("GET", fmt.Sprintf("/admin/audit?action=user.test_event&user=%d", uid), nil, 200, "", &j)
	if j.Total != 1 || len(j.Items[0].Details) != 1 || j.Items[0].Details["role"] != "sa" {
		t.Fatalf("details: %+v", j.Items)
	}
	var acts []struct{ Source, Action string }
	ad.do("GET", "/admin/audit/actions", nil, 200, "", &acts)
	if !slices.ContainsFunc(acts, func(a struct{ Source, Action string }) bool { return a.Action == "verification.request_approved" }) {
		t.Fatalf("actions: %+v", acts)
	}
	for _, q := range []string{"source=x", "action=DROP", "user=0", "company=x", "from=2026-13-01", "from=2026-12-02&to=2026-12-01", "page=0"} {
		badRequest(t, ad, "/admin/audit?"+q)
	}
	mrx.do("GET", "/admin/audit", nil, 403, "forbidden", nil)
	newClient(t).do("GET", "/admin/audit", nil, 401, "unauthorized", nil)
}

func TestSuperAdminJournalViews(t *testing.T) {
	ad := newSA(t)
	adID := ad.me().ID
	before := viewCount(t, adID)
	ad.do("GET", "/admin/audit?source=catalog", nil, 200, "", nil)
	ad.do("GET", "/admin/audit?source=catalog", nil, 200, "", nil)
	if n := viewCount(t, adID); n != before+1 {
		t.Fatalf("identical views within a minute: %d", n-before)
	}
	var d string
	must(testDB.QueryRow(`SELECT details::text FROM audit_events WHERE action = 'audit.viewed' AND actor_user_id = $1 ORDER BY id DESC LIMIT 1`, adID).Scan(&d))
	if !strings.Contains(d, `"source": "catalog"`) {
		t.Fatalf("view details: %s", d)
	}
	// Other filters or page are another view.
	ad.do("GET", "/admin/audit?source=offers", nil, 200, "", nil)
	ad.do("GET", "/admin/audit?source=catalog&page=2", nil, 200, "", nil)
	if n := viewCount(t, adID); n != before+3 {
		t.Fatalf("different views: %d", n-before)
	}
	// After a minute the same view is written again. The journal is append-only,
	// so the test moves its own rows back with the guard off for one transaction.
	tx, err := testDB.Begin()
	must(err)
	for _, q := range []string{`ALTER TABLE audit_events DISABLE TRIGGER audit_events_append_only`,
		`UPDATE audit_events SET created_at = created_at - interval '61 seconds' WHERE action = 'audit.viewed' AND actor_user_id = ` + fmt.Sprint(adID),
		`ALTER TABLE audit_events ENABLE TRIGGER audit_events_append_only`} {
		if _, err := tx.Exec(q); err != nil {
			_ = tx.Rollback()
			t.Fatal(err)
		}
	}
	must(tx.Commit())
	ad.do("GET", "/admin/audit?source=catalog", nil, 200, "", nil)
	if n := viewCount(t, adID); n != before+4 {
		t.Fatalf("view after a minute: %d", n-before)
	}
	// Changes are never folded: each block is written.
	u, _ := registered(t)
	uid := u.me().ID
	for _, b := range []bool{true, false, true} {
		ad.do("PUT", fmt.Sprintf("/admin/users/%d/status", uid), m{"blocked": b}, 204, "", nil)
	}
	var n int
	must(testDB.QueryRow(`SELECT count(*) FROM audit_events WHERE target_user_id = $1 AND action LIKE 'user.%' AND action <> 'user.registered'`, uid).Scan(&n))
	if n != 3 {
		t.Fatalf("status changes written: %d", n)
	}
	// A view by another SA is their own.
	other := newSA(t)
	other.do("GET", "/admin/audit?source=catalog", nil, 200, "", nil)
	if viewCount(t, other.me().ID) != 1 {
		t.Fatal("other SA view")
	}
}

func TestSuperAdminSettings(t *testing.T) {
	ad := newSA(t)
	var s struct {
		Environment string
		Migrations  struct{ Applied, Expected int64 }
		Mail        struct{ Mode string }
		SASessions  []struct {
			UserID  int64 `json:"user_id"`
			Current bool
		} `json:"sa_sessions"`
	}
	ad.do("GET", "/admin/settings", nil, 200, "", &s)
	if s.Migrations.Applied == 0 || s.Migrations.Applied != s.Migrations.Expected {
		t.Fatalf("migrations: %+v", s.Migrations)
	}
	if !slices.ContainsFunc(s.SASessions, func(x struct {
		UserID  int64 `json:"user_id"`
		Current bool
	}) bool {
		return x.Current && x.UserID == ad.me().ID
	}) {
		t.Fatalf("sessions: %+v", s.SASessions)
	}
	body := strings.ToLower(ad.raw("/admin/settings"))
	for _, k := range []string{"password", "token", "secret", "database_url", "ip_address", "user_agent", "postgres"} {
		if strings.Contains(body, k) {
			t.Fatalf("settings show %q: %s", k, body)
		}
	}
	newMRX(t).do("GET", "/admin/settings", nil, 403, "forbidden", nil)
	if !httpNoStore(t, ad, "/admin/settings") {
		t.Fatal("settings cacheable")
	}
}
