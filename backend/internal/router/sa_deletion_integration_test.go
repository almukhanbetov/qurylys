package router

import (
	"context"
	"database/sql"
	"fmt"
	"net/url"
	"os"
	"strings"
	"testing"

	"github.com/pressly/goose/v3"

	"github.com/qurylys/qurylys/backend/migrations"
)

// Logical deletion and restore by the SA (migration 00021, plan
// docs/plans/sa-user-company-management.md, stage 1).

// undeleteAll restores every row a test deleted, so that later tests that roll
// the schema back below 00021 are not refused.
func undeleteAll(t *testing.T) {
	t.Helper()
	t.Cleanup(func() {
		_, _ = testDB.Exec(`UPDATE users SET status = status_before_delete, status_before_delete = NULL,
			deleted_at = NULL, deleted_by = NULL, delete_reason = NULL WHERE status = 'deleted'`)
		_, _ = testDB.Exec(`UPDATE companies SET status = status_before_delete, status_before_delete = NULL,
			deleted_at = NULL, deleted_by = NULL, delete_reason = NULL WHERE status = 'deleted'`)
	})
}

type deletionDTO struct {
	DeletedAt string `json:"deleted_at"`
	DeletedBy *struct {
		ID   int64
		Name string
	} `json:"deleted_by"`
	Reason         string
	PreviousStatus string `json:"previous_status"`
}

func userStatus(t *testing.T, id int64) (s string) {
	t.Helper()
	must(testDB.QueryRow(`SELECT status FROM users WHERE id = $1`, id).Scan(&s))
	return s
}

func listedUserIDs(c *client, query string) map[int64]bool {
	var p struct{ Items []struct{ ID int64 } }
	c.do("GET", "/admin/users?"+query, nil, 200, "", &p)
	out := map[int64]bool{}
	for _, i := range p.Items {
		out[i.ID] = true
	}
	return out
}

func listedCompanyIDs(c *client, query string) map[int64]bool {
	var p struct{ Items []struct{ ID int64 } }
	c.do("GET", "/admin/companies?"+query, nil, 200, "", &p)
	out := map[int64]bool{}
	for _, i := range p.Items {
		out[i.ID] = true
	}
	return out
}

func lastDetail(t *testing.T, action, key string, user, company int64) (v string) {
	t.Helper()
	must(testDB.QueryRow(`SELECT COALESCE(details->>$2, '') FROM audit_events
		WHERE action = $1 AND (target_user_id = $3 OR company_id = $4) ORDER BY id DESC LIMIT 1`,
		action, key, user, company).Scan(&v))
	return v
}

func TestSADeletesAndRestoresUser(t *testing.T) {
	requireDB(t)
	undeleteAll(t)
	sa := newSA(t)
	saID := sa.me().ID

	// An employee of somebody else's company, with a platform role and a permission.
	owner, _ := registered(t)
	companyID := owner.createCompany()
	u, mail := registered(t)
	uid := u.me().ID
	_, err := testDB.Exec(`INSERT INTO company_members (company_id, user_id, role) VALUES ($1, $2, 'employee')`, companyID, uid)
	must(err)
	sa.do("PUT", fmt.Sprintf("/admin/users/%d/mrx", uid), m{"enabled": true}, 204, "", nil)
	sa.do("PUT", fmt.Sprintf("/admin/users/%d/permissions/catalog.brands", uid), m{"enabled": true}, 204, "", nil)
	// An outstanding code of the account (a new contact being confirmed).
	u.do("POST", "/me/contacts", m{"contact": newEmail(), "current_password": pass}, 202, "", nil)
	path := fmt.Sprintf("/admin/users/%d", uid)

	// Nobody but an SA session opened with the second factor may delete.
	plainSA := newClient(t)
	plainSA.do("POST", "/auth/login", m{"contact": *sa.me().Email, "password": pass}, 204, "", nil)
	plainSA.do("POST", path+"/delete", m{"reason": "x"}, 403, "forbidden", nil)
	stranger, _ := registered(t)
	stranger.do("POST", path+"/delete", m{"reason": "x"}, 403, "forbidden", nil)
	stranger.do("POST", path+"/restore", nil, 403, "forbidden", nil)
	newClient(t).do("POST", path+"/delete", m{"reason": "x"}, 401, "unauthorized", nil)

	// A reason is required.
	sa.do("POST", path+"/delete", m{"reason": "   "}, 400, "invalid_reason", nil)
	sa.do("POST", path+"/delete", m{"reason": strings.Repeat("а", 501)}, 400, "invalid_reason", nil)
	sa.do("POST", path+"/delete", m{}, 400, "invalid_reason", nil)
	sa.do("POST", "/admin/users/999999999/delete", m{"reason": "нет такого"}, 404, "not_found", nil)
	if userStatus(t, uid) != "active" {
		t.Fatal("refused deletions changed the account")
	}

	sa.do("POST", path+"/delete", m{"reason": "Дубликат аккаунта"}, 204, "", nil)
	sa.do("POST", path+"/delete", m{"reason": "ещё раз"}, 204, "", nil) // already deleted: nothing more happens
	if n := auditCount(t, "user.deleted", uid); n != 1 {
		t.Fatalf("user.deleted written %d times", n)
	}
	if got := lastDetail(t, "user.deleted", "reason", uid, 0); got != "Дубликат аккаунта" {
		t.Fatalf("reason in the journal: %q", got)
	}
	if got := lastDetail(t, "user.deleted", "previous_status", uid, 0); got != "active" {
		t.Fatalf("previous status in the journal: %q", got)
	}

	// Signed out everywhere, codes dead, no new sign-in, no password reset.
	u.do("GET", "/me", nil, 401, "unauthorized", nil)
	var open int
	must(testDB.QueryRow(`SELECT count(*) FROM auth_challenges WHERE user_id = $1 AND consumed_at IS NULL`, uid).Scan(&open))
	if open != 0 {
		t.Fatalf("%d codes still usable", open)
	}
	newClient(t).do("POST", "/auth/login", m{"contact": mail, "password": pass}, 401, "invalid_credentials", nil)
	before := len(messages(t, mail))
	newClient(t).do("POST", "/auth/password/forgot", m{"contact": mail}, 202, "", nil)
	if len(messages(t, mail)) != before {
		t.Fatal("a reset code was sent to a deleted account")
	}

	// Kept: roles, permission, membership; the contact stays taken.
	var roles, members int
	must(testDB.QueryRow(`SELECT (SELECT count(*) FROM platform_roles WHERE user_id = $1) + (SELECT count(*) FROM platform_permissions WHERE user_id = $1),
		(SELECT count(*) FROM company_members WHERE user_id = $1)`, uid).Scan(&roles, &members))
	if roles != 2 || members != 1 {
		t.Fatalf("grants %d, memberships %d after deletion", roles, members)
	}
	before = len(messages(t, mail))
	newClient(t).do("POST", "/auth/register", m{"full_name": "Повтор", "contact": mail, "password": pass}, 202, "", nil)
	if msgs := messages(t, mail); len(msgs) != before+1 || msgs[len(msgs)-1].Code != "" {
		t.Fatal("the contact of a deleted account was offered for a new registration")
	}

	// Lists: hidden by default, shown under the filter; the card says when, who and why.
	if listedUserIDs(sa, "")[uid] || !listedUserIDs(sa, "status=deleted")[uid] || listedUserIDs(sa, "status=active")[uid] {
		t.Fatal("deleted account in the wrong lists")
	}
	var card struct {
		Status   string
		Deletion *deletionDTO
		History  []struct{ Action, Value string }
	}
	sa.do("GET", path, nil, 200, "", &card)
	if card.Status != "deleted" || card.Deletion == nil || card.Deletion.Reason != "Дубликат аккаунта" ||
		card.Deletion.PreviousStatus != "active" || card.Deletion.DeletedBy == nil || card.Deletion.DeletedBy.ID != saID {
		t.Fatalf("card: %+v %+v", card.Status, card.Deletion)
	}
	if len(card.History) == 0 || card.History[0].Action != "user.deleted" || card.History[0].Value != "Дубликат аккаунта" {
		t.Fatalf("history: %+v", card.History)
	}

	// A deleted account is frozen: no blocking, unblocking or grants until restored.
	sa.do("PUT", path+"/status", m{"blocked": false}, 409, "user_deleted", nil)
	sa.do("PUT", path+"/status", m{"blocked": true}, 409, "user_deleted", nil)
	sa.do("PUT", path+"/mrx", m{"enabled": false}, 409, "user_deleted", nil)
	sa.do("PUT", path+"/sa", m{"enabled": true}, 409, "user_deleted", nil)
	sa.do("PUT", path+"/permissions/catalog.moderate", m{"enabled": true}, 409, "user_deleted", nil)
	if userStatus(t, uid) != "deleted" {
		t.Fatal("a deleted account was unblocked")
	}

	// Restore: back to active with everything kept; old sessions stay ended.
	sa.do("POST", path+"/restore", nil, 204, "", nil)
	sa.do("POST", path+"/restore", nil, 204, "", nil) // nothing more to restore
	if n := auditCount(t, "user.restored", uid); n != 1 {
		t.Fatalf("user.restored written %d times", n)
	}
	if userStatus(t, uid) != "active" {
		t.Fatal("not restored to active")
	}
	u.do("GET", "/me", nil, 401, "unauthorized", nil)
	again := newClient(t)
	again.do("POST", "/auth/login", m{"contact": mail, "password": pass}, 204, "", nil)
	if me := again.me(); len(me.Companies) != 1 || me.Companies[0].ID != companyID {
		t.Fatalf("membership after restore: %+v", me.Companies)
	}
	sa.do("GET", path, nil, 200, "", &card)
	if card.Deletion != nil {
		t.Fatal("the card still shows a deletion")
	}

	// A blocked account comes back blocked.
	sa.do("PUT", path+"/status", m{"blocked": true}, 204, "", nil)
	sa.do("POST", path+"/delete", m{"reason": "Заблокирован и удалён"}, 204, "", nil)
	if got := lastDetail(t, "user.deleted", "previous_status", uid, 0); got != "blocked" {
		t.Fatalf("previous status: %q", got)
	}
	sa.do("POST", path+"/restore", nil, 204, "", nil)
	if userStatus(t, uid) != "blocked" {
		t.Fatal("a blocked account was restored as active")
	}
}

func TestSADeleteUserGuards(t *testing.T) {
	requireDB(t)
	undeleteAll(t)
	sa := newSA(t)
	saID := sa.me().ID

	// Not oneself.
	sa.do("POST", fmt.Sprintf("/admin/users/%d/delete", saID), m{"reason": "сам себя"}, 409, "self_action", nil)

	// The last active SA cannot be deleted: the trigger of 00019 refuses any
	// status other than active. Through the API the actor is always another
	// active SA, so the database rule is checked directly.
	otherSAs(t, saID)
	if _, err := testDB.Exec(`UPDATE users SET status = 'deleted', status_before_delete = 'active', deleted_at = now(),
		delete_reason = 'проверка' WHERE id = $1`, saID); err == nil || !strings.Contains(err.Error(), "last active super administrator") {
		t.Fatalf("the last SA was deleted: %v", err)
	}
	// Another SA can be deleted, and is no longer counted as an active SA.
	other, otherMail := registered(t)
	otherID := other.me().ID
	sa.do("PUT", fmt.Sprintf("/admin/users/%d/sa", otherID), m{"enabled": true}, 204, "", nil)
	otherSA := loginSA(t, otherMail)
	sa.do("POST", fmt.Sprintf("/admin/users/%d/delete", otherID), m{"reason": "Уволен"}, 204, "", nil)
	otherSA.do("GET", "/admin/users", nil, 401, "unauthorized", nil)
	// sa is the only active SA again: it cannot lose the role.
	if _, err := testDB.Exec(`UPDATE users SET status = 'blocked' WHERE id = $1`, saID); err == nil {
		t.Fatal("a deleted SA was counted as active")
	}
	sa.do("POST", fmt.Sprintf("/admin/users/%d/restore", otherID), nil, 204, "", nil)

	// The only owner of a company cannot be deleted while the company exists.
	owner, _ := registered(t)
	ownerID := owner.me().ID
	companyID := owner.createCompany()
	ownerPath := fmt.Sprintf("/admin/users/%d", ownerID)
	sa.do("POST", ownerPath+"/delete", m{"reason": "без передачи"}, 409, "last_owner", nil)
	// A blocked sole owner is still the owner.
	sa.do("PUT", ownerPath+"/status", m{"blocked": true}, 204, "", nil)
	sa.do("POST", ownerPath+"/delete", m{"reason": "без передачи"}, 409, "last_owner", nil)
	sa.do("PUT", ownerPath+"/status", m{"blocked": false}, 204, "", nil)

	// With a second owner it can; the remaining owner then cannot step down,
	// because a deleted account is no owner.
	second, _ := registered(t)
	secondID := second.me().ID
	_, err := testDB.Exec(`INSERT INTO company_members (company_id, user_id, role) VALUES ($1, $2, 'owner')`, companyID, secondID)
	must(err)
	sa.do("POST", ownerPath+"/delete", m{"reason": "Передал владение"}, 204, "", nil)
	second.do("PUT", "/me/active-company", m{"company_id": companyID}, 204, "", nil)
	second.do("PATCH", fmt.Sprintf("/companies/%d/members/%d", companyID, secondID), m{"role": "employee"}, 409, "last_owner", nil)
	second.do("DELETE", fmt.Sprintf("/companies/%d/members/%d", companyID, secondID), nil, 409, "last_owner", nil)
	// Nor can the second owner be deleted now.
	sa.do("POST", fmt.Sprintf("/admin/users/%d/delete", secondID), m{"reason": "x"}, 409, "last_owner", nil)

	// Once the company itself is deleted, its owner can be deleted too.
	sa.do("POST", fmt.Sprintf("/admin/companies/%d/delete", companyID), m{"reason": "Закрыта"}, 204, "", nil)
	sa.do("POST", fmt.Sprintf("/admin/users/%d/delete", secondID), m{"reason": "Компания закрыта"}, 204, "", nil)
}

// companyData fingerprints what a company owns, except its status and the
// deletion columns: deletion and restore must leave all of it as it was.
func companyData(t *testing.T, id int64) (s string) {
	t.Helper()
	must(testDB.QueryRow(`SELECT concat_ws('|',
		(SELECT md5((to_jsonb(c) - '{status,deleted_at,deleted_by,delete_reason,status_before_delete,updated_at}'::text[])::text) FROM companies c WHERE id = $1),
		(SELECT md5(COALESCE(string_agg(o::text, '|' ORDER BY o.id), '')) FROM offers o WHERE supplier_company_id = $1),
		(SELECT md5(COALESCE(string_agg(x::text, '|' ORDER BY x::text), '')) FROM offer_price_tiers x JOIN offers o ON o.id = x.offer_id WHERE o.supplier_company_id = $1),
		(SELECT md5(COALESCE(string_agg(e::text, '|' ORDER BY e.id), '')) FROM offer_events e JOIN offers o ON o.id = e.offer_id WHERE o.supplier_company_id = $1),
		(SELECT md5(COALESCE(string_agg(r::text, '|' ORDER BY r.id), '')) FROM verification_requests r WHERE company_id = $1),
		(SELECT md5(COALESCE(string_agg(d::text, '|' ORDER BY d.id), '')) FROM verification_documents d JOIN verification_requests r ON r.id = d.request_id WHERE r.company_id = $1),
		(SELECT md5(COALESCE(string_agg(q::text, '|' ORDER BY q.id), '')) FROM catalog_requests q WHERE company_id = $1),
		(SELECT md5(COALESCE(string_agg(cm::text, '|' ORDER BY cm.user_id), '')) FROM company_members cm WHERE company_id = $1),
		(SELECT md5(COALESCE(string_agg(b::text, '|' ORDER BY b::text), '')) FROM company_brands b WHERE company_id = $1))`, id).Scan(&s))
	return s
}

func companyStatus(t *testing.T, id int64) (s string) {
	t.Helper()
	must(testDB.QueryRow(`SELECT status FROM companies WHERE id = $1`, id).Scan(&s))
	return s
}

func TestSADeletesAndRestoresCompany(t *testing.T) {
	requireDB(t)
	undeleteAll(t)
	sa := newSA(t)

	// A verified supplier with a published offer and an employee.
	owner, company, card, offer := publishedOffer(t, foam("SA-DEL-1"))
	if !shown(t, card, offer, "SA-DEL-1") {
		t.Fatal("the offer is not public before the deletion")
	}
	employee, _ := registered(t)
	_, err := testDB.Exec(`INSERT INTO company_members (company_id, user_id, role) VALUES ($1, $2, 'employee')`, company, employee.me().ID)
	must(err)
	employee.do("PUT", "/me/active-company", m{"company_id": company}, 204, "", nil)
	invited := newEmail()
	owner.do("POST", fmt.Sprintf("/companies/%d/invitations", company), m{"contact": invited}, 204, "", nil)
	data := companyData(t, company)
	path := fmt.Sprintf("/admin/companies/%d", company)

	// Only an SA session with the second factor.
	employee.do("POST", path+"/delete", m{"reason": "x"}, 403, "forbidden", nil)
	owner.do("POST", path+"/restore", nil, 403, "forbidden", nil)
	sa.do("POST", path+"/delete", m{"reason": ""}, 400, "invalid_reason", nil)
	sa.do("POST", "/admin/companies/999999999/delete", m{"reason": "нет"}, 404, "not_found", nil)

	sa.do("POST", path+"/delete", m{"reason": "Повторная регистрация"}, 204, "", nil)
	if companyStatus(t, company) != "deleted" {
		t.Fatal("not deleted")
	}
	if got := lastDetail(t, "company.deleted", "reason", 0, company); got != "Повторная регистрация" {
		t.Fatalf("reason in the journal: %q", got)
	}
	if got := lastDetail(t, "company.deleted", "invitations_cancelled", 0, company); got != "1" {
		t.Fatalf("cancelled invitations in the journal: %q", got)
	}

	// Gone for the members and the public; the data stay.
	if shown(t, card, offer, "SA-DEL-1") {
		t.Fatal("the offer of a deleted company is public")
	}
	owner.do("GET", fmt.Sprintf("/companies/%d", company), nil, 404, "company_not_found", nil)
	employee.do("GET", fmt.Sprintf("/companies/%d/members", company), nil, 404, "company_not_found", nil)
	employee.do("PUT", "/me/active-company", m{"company_id": company}, 404, "not_found", nil)
	if me := employee.me(); len(me.Companies) != 0 || me.ActiveCompanyID != nil {
		t.Fatalf("a deleted company in the profile: %+v %v", me.Companies, me.ActiveCompanyID)
	}
	var pending int
	must(testDB.QueryRow(`SELECT count(*) FROM company_invitations WHERE company_id = $1 AND status = 'pending'`, company).Scan(&pending))
	if pending != 0 {
		t.Fatal("an invitation of a deleted company is still pending")
	}
	if companyData(t, company) != data {
		t.Fatal("business data changed by the deletion")
	}

	// Lists and card.
	if listedCompanyIDs(sa, "q="+url.QueryEscape(companyName(t, company)))[company] ||
		!listedCompanyIDs(sa, "status=deleted")[company] {
		t.Fatal("deleted company in the wrong lists")
	}
	var c struct {
		Status   string
		Deletion *deletionDTO
	}
	sa.do("GET", path, nil, 200, "", &c)
	if c.Status != "deleted" || c.Deletion == nil || c.Deletion.Reason != "Повторная регистрация" || c.Deletion.PreviousStatus != "active" {
		t.Fatalf("card: %+v", c)
	}
	// Suspending or resuming a deleted company is refused: only restore brings it back.
	sa.do("PUT", path+"/status", m{"suspended": false}, 409, "company_deleted", nil)

	// Restore: active again, the members work in it, the offer is public, data unchanged.
	sa.do("POST", path+"/restore", nil, 204, "", nil)
	if companyStatus(t, company) != "active" || lastDetail(t, "company.restored", "restored_status", 0, company) != "active" {
		t.Fatal("not restored")
	}
	if !shown(t, card, offer, "SA-DEL-1") {
		t.Fatal("the offer is not public after the restore")
	}
	employee.do("PUT", "/me/active-company", m{"company_id": company}, 204, "", nil)
	employee.do("GET", fmt.Sprintf("/companies/%d/members", company), nil, 200, "", nil)
	if companyData(t, company) != data {
		t.Fatal("business data changed by the restore")
	}
	must(testDB.QueryRow(`SELECT count(*) FROM company_invitations WHERE company_id = $1 AND status = 'pending'`, company).Scan(&pending))
	if pending != 0 {
		t.Fatal("a cancelled invitation came back")
	}

	// A suspended company comes back suspended.
	sa.do("PUT", path+"/status", m{"suspended": true}, 204, "", nil)
	sa.do("POST", path+"/delete", m{"reason": "Приостановлена и удалена"}, 204, "", nil)
	sa.do("POST", path+"/restore", nil, 204, "", nil)
	if companyStatus(t, company) != "suspended" {
		t.Fatal("a suspended company was restored as active")
	}

	// Demo companies belong to the seed; a company under review waits for MRX.
	var demo int64
	must(testDB.QueryRow(`SELECT id FROM companies WHERE is_demo ORDER BY id LIMIT 1`).Scan(&demo))
	sa.do("POST", fmt.Sprintf("/admin/companies/%d/delete", demo), m{"reason": "демо"}, 409, "demo_company", nil)
	_, _, inReview := submitted(t)
	sa.do("POST", fmt.Sprintf("/admin/companies/%d/delete", inReview), m{"reason": "на проверке"}, 409, "company_in_review", nil)
	if companyStatus(t, inReview) != "active" {
		t.Fatal("a company under review was deleted")
	}
}

func companyName(t *testing.T, id int64) (s string) {
	t.Helper()
	must(testDB.QueryRow(`SELECT name FROM companies WHERE id = $1`, id).Scan(&s))
	return s
}

func TestSADeletionJournalAndDashboard(t *testing.T) {
	requireDB(t)
	undeleteAll(t)
	sa := newSA(t)
	u, _ := registered(t)
	uid := u.me().ID
	var d struct {
		Users     struct{ Total, Deleted int }
		Companies struct{ Total, Deleted int }
	}
	sa.do("GET", "/admin/dashboard", nil, 200, "", &d)
	total, deleted := d.Users.Total, d.Users.Deleted
	sa.do("POST", fmt.Sprintf("/admin/users/%d/delete", uid), m{"reason": "Проверка журнала"}, 204, "", nil)
	sa.do("GET", "/admin/dashboard", nil, 200, "", &d)
	if d.Users.Total != total-1 || d.Users.Deleted != deleted+1 {
		t.Fatalf("dashboard: total %d→%d, deleted %d→%d", total, d.Users.Total, deleted, d.Users.Deleted)
	}

	// The journal shows the action with the reason and nothing secret.
	var j struct {
		Items []struct {
			Action  string
			Details map[string]any
		}
	}
	sa.do("GET", fmt.Sprintf("/admin/audit?source=security&user=%d", uid), nil, 200, "", &j)
	found := false
	for _, e := range j.Items {
		if e.Action == "user.deleted" {
			found = e.Details["reason"] == "Проверка журнала" && e.Details["previous_status"] == "active"
		}
		for k := range e.Details {
			if strings.Contains(k, "password") || strings.Contains(k, "code") || strings.Contains(k, "token") {
				t.Fatalf("secret key %q in the journal", k)
			}
		}
	}
	if !found {
		t.Fatalf("user.deleted not in the journal: %+v", j.Items)
	}
}

// TestSoftDeleteMigrationRollback: the rollback of 00021 refuses while deleted
// rows exist; with the operator setting it keeps them blocked/suspended.
func TestSoftDeleteMigrationRollback(t *testing.T) {
	clearDetails(t)
	requireDB(t)
	undeleteAll(t)
	ctx := context.Background()
	sa := newSA(t)
	u, mail := registered(t)
	uid := u.me().ID
	owner, _ := registered(t)
	company := owner.createCompany()
	sa.do("POST", fmt.Sprintf("/admin/companies/%d/delete", company), m{"reason": "Откат"}, 204, "", nil)
	sa.do("POST", fmt.Sprintf("/admin/users/%d/delete", uid), m{"reason": "Откат"}, 204, "", nil)

	goose.SetBaseFS(migrations.FS)
	err := goose.DownToContext(ctx, testDB, ".", 20)
	if err == nil || !strings.Contains(err.Error(), "cannot be rolled back") {
		t.Fatalf("rollback with deleted rows: %v", err)
	}
	if v, err := goose.GetDBVersionContext(ctx, testDB); err != nil || v < 21 {
		t.Fatalf("schema version after the refused rollback: %d %v", v, err)
	}
	if userStatus(t, uid) != "deleted" || companyStatus(t, company) != "deleted" {
		t.Fatal("the refused rollback changed rows")
	}

	// The operator's explicit choice: keep them blocked and suspended.
	dsn, err := url.Parse(os.Getenv("TEST_DATABASE_URL"))
	must(err)
	q := dsn.Query()
	q.Set("options", "-c qurylys.downgrade_deleted=block")
	dsn.RawQuery = strings.ReplaceAll(q.Encode(), "+", "%20") // a space, not a plus, in the libpq options
	op, err := sql.Open("pgx", dsn.String())
	must(err)
	defer op.Close()
	must(goose.DownToContext(ctx, op, ".", 20))
	if userStatus(t, uid) != "blocked" || companyStatus(t, company) != "suspended" {
		t.Fatalf("after the rollback: user %s, company %s", userStatus(t, uid), companyStatus(t, company))
	}
	newClient(t).do("POST", "/auth/login", m{"contact": mail, "password": pass}, 401, "invalid_credentials", nil)
	var reason string
	must(testDB.QueryRow(`SELECT details->>'reason' FROM audit_events WHERE action = 'user.deleted' AND target_user_id = $1`, uid).Scan(&reason))
	if reason != "Откат" {
		t.Fatal("the journal lost the reason")
	}

	// And forward again: the rows stay blocked and suspended, with empty deletion columns.
	must(goose.UpContext(ctx, testDB, "."))
	var cols int
	must(testDB.QueryRow(`SELECT count(*) FROM users WHERE id = $1 AND status = 'blocked' AND deleted_at IS NULL AND status_before_delete IS NULL`, uid).Scan(&cols))
	if cols != 1 {
		t.Fatal("unexpected user row after migrating up again")
	}
}
