package router

import (
	"context"
	"database/sql"
	"fmt"
	"io"
	"log/slog"
	"net/url"
	"os"
	"strings"
	"testing"

	"github.com/pressly/goose/v3"

	"github.com/qurylys/qurylys/backend/internal/config"
	"github.com/qurylys/qurylys/backend/internal/delivery"
	"github.com/qurylys/qurylys/backend/migrations"
)

// The SA creates people and companies and manages staff (migration 00022,
// docs/plans/sa-user-company-management.md, stage 2).

const testSite = "http://localhost:3193"

// closeLinks cancels what a test left open, so that the tests that roll the
// schema back below 00022 are not refused.
func closeLinks(t *testing.T) {
	t.Helper()
	t.Cleanup(func() {
		_, _ = testDB.Exec(`UPDATE auth_links SET cancelled_at = now() WHERE consumed_at IS NULL AND cancelled_at IS NULL`)
		_, _ = testDB.Exec(`UPDATE company_invitations SET status = 'cancelled' WHERE status = 'pending' AND role = 'owner'`)
	})
}

type createdDTO struct {
	Outcome   string
	InviteID  int64 `json:"invite_id"`
	UserID    int64 `json:"user_id"`
	CompanyID int64 `json:"company_id"`
	Sent      bool
}

// linkToken returns the token of the last message of the kind to the
// address; the link leads to the activation page with the token in the fragment.
func linkToken(t *testing.T, to, kind string) string {
	t.Helper()
	all := messages(t, to)
	for i := len(all) - 1; i >= 0; i-- {
		if all[i].Kind != kind {
			continue
		}
		prefix := testSite + "/activate#"
		if !strings.HasPrefix(all[i].Link, prefix) || all[i].Code != "" {
			t.Fatalf("link of %s: %q", kind, all[i].Link)
		}
		return strings.TrimPrefix(all[i].Link, prefix)
	}
	t.Fatalf("no %s message for %s: %+v", kind, to, all)
	return ""
}

// saCompany is the registration form without consents: the SA gives none for the owner.
func saCompany() m {
	f := businessForm()
	delete(f, "consents")
	return f
}

var consentsOK = m{"personal_data": true, "terms": true}

func activate(t *testing.T, token string) *client {
	t.Helper()
	c := newClient(t)
	c.do("POST", "/auth/links/use", m{"token": token, "password": pass, "consents": consentsOK}, 204, "", nil)
	return c
}

func auditCountFor(t *testing.T, action string, user, company int64) (n int) {
	t.Helper()
	must(testDB.QueryRow(`SELECT count(*) FROM audit_events WHERE action = $1 AND (target_user_id = $2 OR company_id = $3 OR actor_user_id = $2)`,
		action, user, company).Scan(&n))
	return n
}

// noSecretInAudit: neither tokens nor their hashes, nor passwords, reach the journal.
func noSecretInAudit(t *testing.T, secrets ...string) {
	t.Helper()
	for _, s := range secrets {
		var n int
		must(testDB.QueryRow(`SELECT count(*) FROM audit_events WHERE details::text LIKE '%' || $1 || '%'`, s).Scan(&n))
		if n != 0 {
			t.Fatalf("a secret is in the journal: %q", s[:6])
		}
	}
}

func TestSACreatesStandaloneUser(t *testing.T) {
	requireDB(t)
	closeLinks(t)
	sa := newSA(t)
	saID := sa.me().ID
	mail := newEmail()

	sa.do("POST", "/admin/users", m{"scenario": "nobody", "full_name": "Х", "email": mail}, 400, "invalid_scenario", nil)
	sa.do("POST", "/admin/users", m{"scenario": "standalone", "full_name": "", "email": mail}, 400, "invalid_full_name", nil)
	sa.do("POST", "/admin/users", m{"scenario": "standalone", "full_name": "Х", "email": "not-an-email"}, 400, "invalid_email", nil)

	var made createdDTO
	sa.do("POST", "/admin/users", m{"scenario": "standalone", "full_name": "Ерлан Жаңа", "email": strings.ToUpper(mail)}, 201, "", &made)
	if made.Outcome != "activation" || !made.Sent || made.InviteID == 0 || made.UserID != 0 {
		t.Fatalf("created: %+v", made)
	}
	// No account yet: the person makes it with the link.
	var n int
	must(testDB.QueryRow(`SELECT count(*) FROM users WHERE email = $1`, mail).Scan(&n))
	if n != 0 {
		t.Fatal("an account was made before the activation")
	}
	token := linkToken(t, mail, delivery.KindAccountInvite)
	// One open link per email.
	sa.do("POST", "/admin/users", m{"scenario": "standalone", "full_name": "Ерлан", "email": mail}, 409, "already_invited", nil)
	// An existing account cannot be created again.
	_, taken := registered(t)
	sa.do("POST", "/admin/users", m{"scenario": "standalone", "full_name": "Х", "email": taken}, 409, "contact_taken", nil)

	// The SA sees the invitation.
	var invites []struct {
		ID        int64
		Email     string
		FullName  string `json:"full_name"`
		SendCount int    `json:"send_count"`
	}
	sa.do("GET", "/admin/invites", nil, 200, "", &invites)
	if len(invites) == 0 || invites[0].ID != made.InviteID || invites[0].Email != mail || invites[0].SendCount != 1 {
		t.Fatalf("invites: %+v", invites)
	}

	// The page asks what the link is; the email is masked.
	var info struct {
		Purpose  string
		FullName string `json:"full_name"`
		Email    string
	}
	newClient(t).do("POST", "/auth/links/inspect", m{"token": token}, 200, "", &info)
	if info.Purpose != "activate" || info.FullName != "Ерлан Жаңа" || info.Email == mail || !strings.Contains(info.Email, "@example.kz") {
		t.Fatalf("link info: %+v", info)
	}
	newClient(t).do("POST", "/auth/links/inspect", m{"token": "short"}, 404, "link_invalid", nil)
	newClient(t).do("POST", "/auth/links/inspect", m{"token": strings.Repeat("A", 43)}, 404, "link_invalid", nil)

	// Consents and a strong password are required; the link stays usable after a refusal.
	c := newClient(t)
	c.do("POST", "/auth/links/use", m{"token": token, "password": pass, "consents": m{"personal_data": true}}, 400, "consent_required", nil)
	c.do("POST", "/auth/links/use", m{"token": token, "password": "short", "consents": consentsOK}, 400, "invalid_password", nil)
	c.do("POST", "/auth/links/use", m{"token": token, "password": pass, "consents": consentsOK}, 204, "", nil)
	me := c.me()
	if me.FullName != "Ерлан Жаңа" || me.Email == nil || *me.Email != mail || len(me.Companies) != 0 {
		t.Fatalf("activated account: %+v", me)
	}
	// Single use.
	newClient(t).do("POST", "/auth/links/use", m{"token": token, "password": pass, "consents": consentsOK}, 404, "link_invalid", nil)
	newClient(t).do("POST", "/auth/login", m{"contact": mail, "password": pass}, 204, "", nil)

	var verified bool
	must(testDB.QueryRow(`SELECT email_verified_at IS NOT NULL FROM users WHERE id = $1`, me.ID).Scan(&verified))
	must(testDB.QueryRow(`SELECT count(*) FROM user_consents WHERE user_id = $1`, me.ID).Scan(&n))
	if !verified || n != 2 {
		t.Fatalf("verified %v, consents %d", verified, n)
	}
	if auditCountFor(t, "user.invited", saID, 0) == 0 || auditCountFor(t, "user.activated", me.ID, 0) != 1 {
		t.Fatal("invitation or activation not in the journal")
	}
	noSecretInAudit(t, token, pass)
	// The link table keeps only the hash.
	must(testDB.QueryRow(`SELECT count(*) FROM auth_links WHERE encode(token_hash, 'escape') LIKE '%' || $1 || '%'`, token[:20]).Scan(&n))
	if n != 0 {
		t.Fatal("the token is stored")
	}
}

func TestSAActivationLinkExpiresAndResends(t *testing.T) {
	requireDB(t)
	closeLinks(t)
	sa := newSA(t)
	mail := newEmail()
	var made createdDTO
	sa.do("POST", "/admin/users", m{"scenario": "standalone", "full_name": "Мерзімі", "email": mail}, 201, "", &made)
	first := linkToken(t, mail, delivery.KindAccountInvite)

	// Resend: a new token, the old one stops working.
	sa.do("POST", fmt.Sprintf("/admin/invites/%d/resend", made.InviteID), nil, 202, "", nil)
	second := linkToken(t, mail, delivery.KindAccountInvite)
	if second == first {
		t.Fatal("the resend kept the token")
	}
	newClient(t).do("POST", "/auth/links/inspect", m{"token": first}, 404, "link_invalid", nil)

	// Expired.
	_, err := testDB.Exec(`UPDATE auth_links SET created_at = now() - interval '8 days', expires_at = now() - interval '1 day'
		WHERE email = $1 AND consumed_at IS NULL AND cancelled_at IS NULL`, mail)
	must(err)
	newClient(t).do("POST", "/auth/links/use", m{"token": second, "password": pass, "consents": consentsOK}, 404, "link_invalid", nil)

	// An expired link does not block a new invitation; cancel closes it.
	var again createdDTO
	sa.do("POST", "/admin/users", m{"scenario": "standalone", "full_name": "Мерзімі", "email": mail}, 201, "", &again)
	third := linkToken(t, mail, delivery.KindAccountInvite)
	sa.do("POST", fmt.Sprintf("/admin/invites/%d/cancel", again.InviteID), nil, 204, "", nil)
	newClient(t).do("POST", "/auth/links/use", m{"token": third, "password": pass, "consents": consentsOK}, 404, "link_invalid", nil)
	sa.do("POST", fmt.Sprintf("/admin/invites/%d/cancel", again.InviteID), nil, 404, "not_found", nil)
}

// An activation link whose email got an account in the meantime turns into an invitation.
func TestSAActivationOfTakenEmailBecomesInvitation(t *testing.T) {
	requireDB(t)
	closeLinks(t)
	sa := newSA(t)
	owner, _ := registered(t)
	companyID := owner.createCompany()
	mail := newEmail()
	sa.do("POST", fmt.Sprintf("/admin/companies/%d/members", companyID), m{"full_name": "Кейін", "email": mail, "role": "employee"}, 201, "", nil)
	token := linkToken(t, mail, delivery.KindAccountInvite)
	u := newClient(t).register(mail) // registers itself before opening the link

	newClient(t).do("POST", "/auth/links/use", m{"token": token, "password": pass, "consents": consentsOK}, 409, "account_exists", nil)
	var inv []struct {
		ID   int64
		Role string
	}
	u.do("GET", "/me/invitations", nil, 200, "", &inv)
	if len(inv) != 1 || inv[0].Role != "employee" {
		t.Fatalf("invitations: %+v", inv)
	}
	u.do("POST", fmt.Sprintf("/me/invitations/%d/accept", inv[0].ID), nil, 204, "", nil)
	if cs := u.me().Companies; len(cs) != 1 || cs[0].ID != companyID || cs[0].Role != "employee" {
		t.Fatalf("membership: %+v", cs)
	}
}

func TestSACreatesCompanyWithOwner(t *testing.T) {
	requireDB(t)
	testReferences(t)
	closeLinks(t)
	sa := newSA(t)
	mail := newEmail()

	body := saCompany()
	var made createdDTO
	sa.do("POST", "/admin/companies", m{"company": body, "owner": m{"full_name": "Иесі Жаңа", "email": mail}}, 201, "", &made)
	if made.Outcome != "activation" || made.CompanyID == 0 || !made.Sent {
		t.Fatalf("created: %+v", made)
	}
	var card struct {
		Name         string
		Verification string
		Members      []struct{ UserID int64 }
	}
	sa.do("GET", fmt.Sprintf("/admin/companies/%d", made.CompanyID), nil, 200, "", &card)
	if card.Name != body["name"] || card.Verification != "none" || len(card.Members) != 0 {
		t.Fatalf("card before activation: %+v", card)
	}
	if auditCountFor(t, "company.created_by_sa", 0, made.CompanyID) != 1 {
		t.Fatal("creation not in the journal")
	}

	// The same BIN again: nothing is made, not even the owner's link.
	other := newEmail()
	sa.do("POST", "/admin/companies", m{"company": body, "owner": m{"full_name": "Екінші", "email": other}}, 409, "bin_taken", nil)
	var n int
	must(testDB.QueryRow(`SELECT count(*) FROM auth_links WHERE email = $1`, other).Scan(&n))
	if n != 0 || len(messages(t, other)) != 0 {
		t.Fatal("a refused creation left a link or a message")
	}
	// The owner is required (decision Q11), the form is checked like the registration.
	sa.do("POST", "/admin/companies", m{"company": saCompany(), "owner": m{"full_name": "Х"}}, 400, "invalid_email", nil)
	sa.do("POST", "/admin/companies", m{"company": with2(saCompany(), "legal_form", "ao"), "owner": m{"full_name": "Х", "email": newEmail()}}, 400, "invalid_legal_form", nil)
	// Owner with an open activation link is refused, and the company is not made (one transaction).
	before := companyCount(t)
	sa.do("POST", "/admin/companies", m{"company": saCompany(), "owner": m{"full_name": "Иесі", "email": mail}}, 409, "already_invited", nil)
	if companyCount(t) != before {
		t.Fatal("the company stayed after a refused owner")
	}

	owner := activate(t, linkToken(t, mail, delivery.KindAccountInvite))
	if cs := owner.me().Companies; len(cs) != 1 || cs[0].ID != made.CompanyID || cs[0].Role != "owner" {
		t.Fatalf("owner membership: %+v", cs)
	}
	// The owner sees the company as their own and goes on with the documents (decision Q3).
	var mine struct{ Role, Verification string }
	owner.do("GET", fmt.Sprintf("/companies/%d", made.CompanyID), nil, 200, "", &mine)
	if mine.Role != "owner" || mine.Verification != "none" {
		t.Fatalf("owner view: %+v", mine)
	}

	// The scenario new_company of the user form does the same.
	var viaUser createdDTO
	sa.do("POST", "/admin/users", m{"scenario": "new_company", "full_name": "Үшінші", "email": newEmail(), "company": saCompany()}, 201, "", &viaUser)
	if viaUser.CompanyID == 0 || viaUser.Outcome != "activation" {
		t.Fatalf("new_company: %+v", viaUser)
	}
	sa.do("POST", "/admin/users", m{"scenario": "new_company", "full_name": "Х", "email": newEmail()}, 400, "invalid_company", nil)
}

func companyCount(t *testing.T) (n int) {
	t.Helper()
	must(testDB.QueryRow(`SELECT count(*) FROM companies`).Scan(&n))
	return n
}

// An existing account named as owner gets an invitation and gives the consents itself (Q2, Q9).
func TestSAOwnerInvitationNeedsConsents(t *testing.T) {
	requireDB(t)
	testReferences(t)
	closeLinks(t)
	sa := newSA(t)
	u, mail := registered(t)
	var made createdDTO
	sa.do("POST", "/admin/companies", m{"company": saCompany(), "owner": m{"email": mail}}, 201, "", &made)
	if made.Outcome != "invitation" || made.UserID != u.me().ID {
		t.Fatalf("created: %+v", made)
	}
	if ms := messages(t, mail); ms[len(ms)-1].Kind != delivery.KindCompanyInvite || ms[len(ms)-1].Link != testSite+"/account/invitations" {
		t.Fatalf("notice: %+v", ms[len(ms)-1])
	}
	var card struct {
		Invitations []struct {
			ID          int64
			Contact     string
			Role        string
			InvitedBySA bool `json:"invited_by_sa"`
		}
	}
	sa.do("GET", fmt.Sprintf("/admin/companies/%d", made.CompanyID), nil, 200, "", &card)
	if len(card.Invitations) != 1 || card.Invitations[0].Role != "owner" || !card.Invitations[0].InvitedBySA {
		t.Fatalf("card invitations: %+v", card.Invitations)
	}

	var inv []struct {
		ID            int64
		Role          string
		NeedsConsents bool `json:"needs_consents"`
	}
	u.do("GET", "/me/invitations", nil, 200, "", &inv)
	if len(inv) != 1 || inv[0].Role != "owner" || !inv[0].NeedsConsents {
		t.Fatalf("invitations: %+v", inv)
	}
	path := fmt.Sprintf("/me/invitations/%d/accept", inv[0].ID)
	u.do("POST", path, nil, 400, "consent_required", nil)
	u.do("POST", path, m{"consents": m{"personal_data": true, "terms": false}}, 400, "consent_required", nil)
	u.do("POST", path, m{"consents": consentsOK}, 204, "", nil)
	if cs := u.me().Companies; len(cs) != 1 || cs[0].Role != "owner" {
		t.Fatalf("membership: %+v", cs)
	}
	var n int
	must(testDB.QueryRow(`SELECT count(*) FROM user_consents WHERE user_id = $1 AND company_id = $2`, u.me().ID, made.CompanyID).Scan(&n))
	if n != 2 {
		t.Fatalf("consents: %d", n)
	}
}

func TestSAManagesMembers(t *testing.T) {
	requireDB(t)
	undeleteAll(t)
	closeLinks(t)
	sa := newSA(t)
	owner, _ := registered(t)
	ownerID := owner.me().ID
	companyID := owner.createCompany()
	members := fmt.Sprintf("/admin/companies/%d/members", companyID)

	// A new person as employee.
	mail := newEmail()
	sa.do("POST", members, m{"full_name": "Қызметкер", "email": mail, "role": "boss"}, 400, "invalid_role", nil)
	sa.do("POST", members, m{"full_name": "Қызметкер", "email": mail, "role": "employee"}, 201, "", nil)
	worker := activate(t, linkToken(t, mail, delivery.KindAccountInvite))
	workerID := worker.me().ID
	if cs := worker.me().Companies; len(cs) != 1 || cs[0].Role != "employee" {
		t.Fatalf("worker: %+v", cs)
	}
	// An existing account: an invitation; a member: refused.
	sa.do("POST", members, m{"email": mail, "role": "employee"}, 409, "already_member", nil)
	_, guest := registered(t)
	var made createdDTO
	sa.do("POST", members, m{"email": guest, "role": "employee"}, 201, "", &made)
	if made.Outcome != "invitation" {
		t.Fatalf("invitation: %+v", made)
	}
	var card struct {
		Invitations []struct{ ID int64 }
	}
	sa.do("GET", fmt.Sprintf("/admin/companies/%d", companyID), nil, 200, "", &card)
	if len(card.Invitations) != 1 {
		t.Fatalf("invitations: %+v", card.Invitations)
	}
	cancel := fmt.Sprintf("/admin/companies/%d/invitations/%d", companyID, card.Invitations[0].ID)
	sa.do("DELETE", cancel, nil, 204, "", nil)
	sa.do("DELETE", cancel, nil, 404, "not_found", nil)

	// Roles: the company keeps an owner.
	sa.do("PATCH", fmt.Sprintf("%s/%d", members, ownerID), m{"role": "employee"}, 409, "last_owner", nil)
	sa.do("DELETE", fmt.Sprintf("%s/%d", members, ownerID), nil, 409, "last_owner", nil)
	sa.do("PATCH", fmt.Sprintf("%s/%d", members, workerID), m{"role": "owner"}, 204, "", nil)
	sa.do("PATCH", fmt.Sprintf("%s/%d", members, ownerID), m{"role": "employee"}, 204, "", nil)
	if lastDetail(t, "company.member_role", "source", ownerID, companyID) != "sa" {
		t.Fatal("role change not in the journal")
	}

	// Removal clears the company selected in the member's sessions.
	owner.do("PUT", "/me/active-company", m{"company_id": companyID}, 204, "", nil)
	sa.do("DELETE", fmt.Sprintf("%s/%d", members, ownerID), nil, 204, "", nil)
	if me := owner.me(); me.ActiveCompanyID != nil || len(me.Companies) != 0 {
		t.Fatalf("after removal: %+v", me)
	}
	sa.do("DELETE", fmt.Sprintf("%s/%d", members, ownerID), nil, 404, "not_found", nil)

	// A deleted company takes no one; its open links close.
	sa.do("POST", members, m{"full_name": "Тағы", "email": newEmail(), "role": "employee"}, 201, "", nil)
	sa.do("POST", fmt.Sprintf("/admin/companies/%d/delete", companyID), m{"reason": "Тест"}, 204, "", nil)
	sa.do("POST", members, m{"full_name": "Х", "email": newEmail(), "role": "employee"}, 409, "company_deleted", nil)
	var open int
	must(testDB.QueryRow(`SELECT count(*) FROM auth_links WHERE company_id = $1 AND consumed_at IS NULL AND cancelled_at IS NULL`, companyID).Scan(&open))
	if open != 0 || lastDetail(t, "company.deleted", "links_cancelled", 0, companyID) != "1" {
		t.Fatalf("open links after deletion: %d", open)
	}
	// Demo companies are not changed.
	var demo int64
	must(testDB.QueryRow(`SELECT id FROM companies WHERE is_demo LIMIT 1`).Scan(&demo))
	sa.do("POST", fmt.Sprintf("/admin/companies/%d/members", demo), m{"full_name": "Х", "email": newEmail(), "role": "employee"}, 409, "demo_company", nil)
}

func TestSAEditsUser(t *testing.T) {
	requireDB(t)
	closeLinks(t)
	sa := newSA(t)
	u, mail := registered(t)
	id := u.me().ID
	path := fmt.Sprintf("/admin/users/%d", id)

	sa.do("PATCH", path, m{"full_name": "Жаңа Аты"}, 204, "", nil)
	if u.me().FullName != "Жаңа Аты" {
		t.Fatal("name not changed")
	}
	if lastDetail(t, "user.updated", "fields", id, 0) != `["full_name"]` {
		t.Fatalf("journal fields: %s", lastDetail(t, "user.updated", "fields", id, 0))
	}
	// Removing the only contact is refused.
	phoneOnly := newClient(t).register("+77017770001")
	sa.do("PATCH", fmt.Sprintf("/admin/users/%d", phoneOnly.me().ID), m{"remove_phone": true}, 409, "last_contact", nil)
	sa.do("PATCH", path, m{"full_name": ""}, 400, "invalid_full_name", nil)

	// Password reset by link: the open sessions end.
	var sent struct{ Sent bool }
	sa.do("POST", path+"/password-reset", nil, 202, "", &sent)
	if !sent.Sent {
		t.Fatal("reset not sent")
	}
	token := linkToken(t, mail, delivery.KindAdminPasswordReset)
	var info struct{ Purpose string }
	newClient(t).do("POST", "/auth/links/inspect", m{"token": token}, 200, "", &info)
	if info.Purpose != "reset_password" {
		t.Fatalf("purpose %q", info.Purpose)
	}
	newClient(t).do("POST", "/auth/links/use", m{"token": token, "password": pass + "-new"}, 204, "", nil)
	u.do("GET", "/me", nil, 401, "unauthorized", nil)
	newClient(t).do("POST", "/auth/login", m{"contact": mail, "password": pass}, 401, "invalid_credentials", nil)
	newClient(t).do("POST", "/auth/login", m{"contact": mail, "password": pass + "-new"}, 204, "", nil)
	newClient(t).do("POST", "/auth/links/use", m{"token": token, "password": pass + "-3"}, 404, "link_invalid", nil)
	// A reset link lives one hour.
	sa.do("POST", path+"/password-reset", nil, 202, "", nil)
	late := linkToken(t, mail, delivery.KindAdminPasswordReset)
	_, err := testDB.Exec(`UPDATE auth_links SET created_at = now() - interval '61 minutes', expires_at = now() - interval '1 minute'
		WHERE user_id = $1 AND consumed_at IS NULL AND cancelled_at IS NULL`, id)
	must(err)
	newClient(t).do("POST", "/auth/links/use", m{"token": late, "password": pass + "-3"}, 404, "link_invalid", nil)

	// Email change: the new address confirms; the old one works until then.
	_, taken := registered(t)
	sa.do("POST", path+"/email", m{"email": taken}, 409, "contact_taken", nil)
	sa.do("POST", path+"/email", m{"email": mail}, 409, "same_email", nil)
	fresh := newEmail()
	sa.do("POST", path+"/email", m{"email": fresh}, 202, "", nil)
	change := linkToken(t, fresh, delivery.KindConfirmNewEmail)
	var card struct {
		PendingLinks []struct{ Purpose, Email string } `json:"pending_links"`
	}
	sa.do("GET", path, nil, 200, "", &card)
	if len(card.PendingLinks) != 1 || card.PendingLinks[0].Purpose != "change_email" || card.PendingLinks[0].Email != fresh {
		t.Fatalf("pending links: %+v", card.PendingLinks)
	}
	newClient(t).do("POST", "/auth/login", m{"contact": mail, "password": pass + "-new"}, 204, "", nil)
	newClient(t).do("POST", "/auth/links/use", m{"token": change}, 204, "", nil)
	newClient(t).do("POST", "/auth/login", m{"contact": mail, "password": pass + "-new"}, 401, "invalid_credentials", nil)
	newClient(t).do("POST", "/auth/login", m{"contact": fresh, "password": pass + "-new"}, 204, "", nil)
	if lastDetail(t, "user.email_changed", "source", id, 0) == "" && auditCountFor(t, "user.email_changed", id, 0) == 0 {
		t.Fatal("email change not in the journal")
	}
	noSecretInAudit(t, token, change, fresh)

	// A blocked account gets no reset link, and blocking closes its links.
	sa.do("POST", path+"/email", m{"email": newEmail()}, 202, "", nil)
	sa.do("PUT", path+"/status", m{"blocked": true}, 204, "", nil)
	sa.do("POST", path+"/password-reset", nil, 409, "user_blocked", nil)
	sa.do("GET", path, nil, 200, "", &card)
	if len(card.PendingLinks) != 0 {
		t.Fatalf("links of a blocked account: %+v", card.PendingLinks)
	}
}

func TestSACompanyEdit(t *testing.T) {
	requireDB(t)
	testReferences(t)
	closeLinks(t)
	sa := newSA(t)
	var made createdDTO
	ownerMail := newEmail()
	sa.do("POST", "/admin/companies", m{"company": saCompany(), "owner": m{"full_name": "Иесі", "email": ownerMail}}, 201, "", &made)
	path := fmt.Sprintf("/admin/companies/%d", made.CompanyID)

	var form map[string]any
	sa.do("GET", path+"/details", nil, 200, "", &form)
	if form["name"] != "ТОО Тест" || form["legal_form"] != "too" || form["status"] != "active" {
		t.Fatalf("details: %+v", form)
	}
	stripForm(form)
	form["name"] = "ТОО Өзгерді"
	form["commercial_name"] = "Жаңа Дүкен"
	sa.do("PUT", path, form, 204, "", nil)
	form = map[string]any{}
	sa.do("GET", path+"/details", nil, 200, "", &form)
	stripForm(form)
	if form["name"] != "ТОО Өзгерді" || form["commercial_name"] != "Жаңа Дүкен" {
		t.Fatalf("after the edit: %+v", form)
	}
	var fields string
	must(testDB.QueryRow(`SELECT details->>'fields' FROM audit_events WHERE action = 'company.updated_by_sa' AND company_id = $1 ORDER BY id DESC LIMIT 1`,
		made.CompanyID).Scan(&fields))
	if !strings.Contains(fields, "name") || !strings.Contains(fields, "commercial_name") || strings.Contains(fields, "Өзгерді") {
		t.Fatalf("journal fields: %s", fields)
	}

	// The owner submits the documents (decision Q3); key details are then
	// frozen until the MRX decision (the agreed verification order).
	owner := activate(t, linkToken(t, ownerMail, delivery.KindAccountInvite))
	owner.do("POST", ver(made.CompanyID), nil, 204, "", nil)
	owner.upload(ver(made.CompanyID)+"/documents?kind=registration", "талон.pdf", pdfFile, 204, "")
	owner.do("POST", ver(made.CompanyID)+"/submit", nil, 204, "", nil)
	form["name"] = "ТОО Тексеруде"
	sa.do("PUT", path, form, 409, "company_in_review", nil)
	form["name"] = "ТОО Өзгерді"
	form["work_phone"] = "8 701 000 00 99"
	sa.do("PUT", path, form, 204, "", nil)

	// Invalid input is refused like in the owner's form.
	sa.do("PUT", path, with2(form, "bin", "123"), 400, "invalid_bin", nil)
	sa.do("PUT", "/admin/companies/999999999", form, 404, "not_found", nil)
	sa.do("GET", "/admin/companies/999999999/details", nil, 404, "not_found", nil)
}

// stripForm keeps the details only, as the edit form sends them.
func stripForm(form map[string]any) {
	for _, k := range []string{"id", "status", "verification", "role", "location_units"} {
		delete(form, k)
	}
}

// Only an SA session (SA code and the second factor) reaches the new routes.
func TestSAManageRoutesNeedSA(t *testing.T) {
	requireDB(t)
	u, _ := registered(t)
	mrx := withPermission(t)
	_, err := testDB.Exec(`INSERT INTO platform_roles (user_id, role) VALUES ($1, 'mrx')`, mrx.me().ID)
	must(err)
	routes := []struct{ method, path string }{
		{"POST", "/admin/users"}, {"POST", "/admin/companies"}, {"GET", "/admin/companies/1/details"},
		{"PUT", "/admin/companies/1"}, {"POST", "/admin/companies/1/members"}, {"PATCH", "/admin/companies/1/members/1"},
		{"DELETE", "/admin/companies/1/members/1"}, {"DELETE", "/admin/companies/1/invitations/1"},
		{"PATCH", "/admin/users/1"}, {"POST", "/admin/users/1/email"}, {"POST", "/admin/users/1/password-reset"},
		{"GET", "/admin/invites"}, {"POST", "/admin/invites/1/resend"}, {"POST", "/admin/invites/1/cancel"},
	}
	// An SA who signed in without the SA code has no SA session.
	plain := loginSAFor(t, newSA(t), newEmail())
	for _, r := range routes {
		newClient(t).do(r.method, r.path, m{}, 401, "unauthorized", nil)
		u.do(r.method, r.path, m{}, 403, "forbidden", nil)
		mrx.do(r.method, r.path, m{}, 403, "forbidden", nil)
		plain.do(r.method, r.path, m{}, 403, "forbidden", nil)
	}
}

// loginSAFor registers mail, makes it an SA (granted by sa) and returns the
// session of the registration: an ordinary one, without the SA code.
func loginSAFor(t *testing.T, sa *client, mail string) *client {
	t.Helper()
	c := newClient(t).register(mail)
	sa.do("PUT", fmt.Sprintf("/admin/users/%d/sa", c.me().ID), m{"enabled": true}, 204, "", nil)
	return c
}

// Without PUBLIC_SITE_URL there are no links to send: the SA is told so.
func TestSALinksUnavailableWithoutSite(t *testing.T) {
	requireDB(t)
	sa := newSA(t)
	saved := testRouter
	testRouter = New(config.Config{AppEnv: config.EnvTest}, testDB, slog.New(slog.NewTextHandler(io.Discard, nil)),
		delivery.New(delivery.ModeLocal, outboxDir, delivery.SMTPConfig{}, nil))
	defer func() { testRouter = saved }()
	mail := newEmail()
	sa.do("POST", "/admin/users", m{"scenario": "standalone", "full_name": "Х", "email": mail}, 503, "links_unavailable", nil)
	u, _ := registered(t)
	sa.do("POST", fmt.Sprintf("/admin/users/%d/password-reset", u.me().ID), nil, 503, "links_unavailable", nil)
	var n int
	must(testDB.QueryRow(`SELECT count(*) FROM auth_links WHERE email = $1`, mail).Scan(&n))
	if n != 0 {
		t.Fatal("a link was made without a site")
	}
}

// TestAuthLinksMigrationRollback: the rollback of 00022 refuses while open
// links exist; with the operator setting it drops them; up again works.
func TestAuthLinksMigrationRollback(t *testing.T) {
	clearDetails(t)
	requireDB(t)
	closeLinks(t)
	ctx := context.Background()
	sa := newSA(t)
	sa.do("POST", "/admin/users", m{"scenario": "standalone", "full_name": "Откат", "email": newEmail()}, 201, "", nil)

	goose.SetBaseFS(migrations.FS)
	err := goose.DownToContext(ctx, testDB, ".", 21)
	if err == nil || !strings.Contains(err.Error(), "cannot be rolled back") {
		t.Fatalf("rollback with open links: %v", err)
	}
	if v, err := goose.GetDBVersionContext(ctx, testDB); err != nil || v < 22 {
		t.Fatalf("schema version after the refused rollback: %d %v", v, err)
	}

	dsn, err := url.Parse(os.Getenv("TEST_DATABASE_URL"))
	must(err)
	q := dsn.Query()
	q.Set("options", "-c qurylys.downgrade_links=drop")
	dsn.RawQuery = strings.ReplaceAll(q.Encode(), "+", "%20")
	op, err := sql.Open("pgx", dsn.String())
	must(err)
	defer op.Close()
	must(goose.DownToContext(ctx, op, ".", 21))
	var exists bool
	must(testDB.QueryRow(`SELECT to_regclass('auth_links') IS NOT NULL`).Scan(&exists))
	if exists {
		t.Fatal("auth_links survived the rollback")
	}
	must(goose.UpContext(ctx, testDB, "."))
	sa.do("POST", "/admin/users", m{"scenario": "standalone", "full_name": "Қайта", "email": newEmail()}, 201, "", nil)
}

// Stage 2 changes neither platform roles nor the verification order: an MRX
// keeps the role and permissions through the SA's edits, email change and
// password reset; the decision on a company the SA created stays with MRX;
// the last active SA cannot be removed through the new paths.
func TestSAStage2KeepsMRXAndLastSA(t *testing.T) {
	requireDB(t)
	testReferences(t)
	closeLinks(t)
	sa := newSA(t)
	saID := sa.me().ID
	otherSAs(t, saID) // sa is the last active SA

	mrx := newMRX(t)
	mrxID := mrx.me().ID
	sa.do("PUT", fmt.Sprintf("/admin/users/%d/permissions/catalog.moderate", mrxID), m{"enabled": true}, 204, "", nil)
	path := fmt.Sprintf("/admin/users/%d", mrxID)
	sa.do("PATCH", path, m{"full_name": "MRX Жаңа"}, 204, "", nil)
	fresh := newEmail()
	sa.do("POST", path+"/email", m{"email": fresh}, 202, "", nil)
	newClient(t).do("POST", "/auth/links/use", m{"token": linkToken(t, fresh, delivery.KindConfirmNewEmail)}, 204, "", nil)
	sa.do("POST", path+"/password-reset", nil, 202, "", nil)
	newClient(t).do("POST", "/auth/links/use", m{"token": linkToken(t, fresh, delivery.KindAdminPasswordReset), "password": pass + "-mrx"}, 204, "", nil)
	again := newClient(t)
	again.do("POST", "/auth/login", m{"contact": fresh, "password": pass + "-mrx"}, 204, "", nil)
	if me := again.me(); me.FullName != "MRX Жаңа" || len(me.PlatformRoles) != 1 || me.PlatformRoles[0] != "mrx" {
		t.Fatalf("MRX after the SA's changes: %+v", me)
	}
	var perms int
	must(testDB.QueryRow(`SELECT count(*) FROM platform_permissions WHERE user_id = $1 AND permission = 'catalog.moderate'`, mrxID).Scan(&perms))
	if perms != 1 {
		t.Fatal("the permission was lost")
	}

	// A company made by the SA: the owner submits, only MRX decides.
	ownerMail := newEmail()
	var made createdDTO
	sa.do("POST", "/admin/companies", m{"company": saCompany(), "owner": m{"full_name": "Иесі", "email": ownerMail}}, 201, "", &made)
	owner := activate(t, linkToken(t, ownerMail, delivery.KindAccountInvite))
	owner.do("POST", ver(made.CompanyID), nil, 204, "", nil)
	owner.upload(ver(made.CompanyID)+"/documents?kind=registration", "талон.pdf", pdfFile, 204, "")
	owner.upload(ver(made.CompanyID)+"/documents?kind=authority", "бұйрық.pdf", pdfFile, 204, "")
	owner.do("POST", ver(made.CompanyID)+"/submit", nil, 204, "", nil)
	rid := requestID(t, made.CompanyID)
	sa.decide(rid, 1, "approve", "", 403, "forbidden")
	again.decide(rid, 1, "approve", "", 204, "")
	var status string
	must(testDB.QueryRow(`SELECT status FROM verification_requests WHERE id = $1`, rid).Scan(&status))
	if status != "approved" {
		t.Fatalf("request after the MRX decision: %s", status)
	}

	// The last SA: not through the new paths either.
	sa.do("POST", fmt.Sprintf("/admin/users/%d/delete", saID), m{"reason": "Тест"}, 409, "self_action", nil)
	saMail := newEmail()
	sa.do("POST", fmt.Sprintf("/admin/users/%d/email", saID), m{"email": saMail}, 202, "", nil)
	newClient(t).do("POST", "/auth/links/use", m{"token": linkToken(t, saMail, delivery.KindConfirmNewEmail)}, 204, "", nil)
	var roles int
	must(testDB.QueryRow(`SELECT count(*) FROM platform_roles WHERE user_id = $1 AND role = 'sa'`, saID).Scan(&roles))
	if roles != 1 {
		t.Fatal("the last SA lost the role")
	}
	loginSA(t, saMail).do("GET", "/admin/users", nil, 200, "", nil)
	if auditCountFor(t, "user.email_changed", saID, 0) == 0 || auditCountFor(t, "company.created_by_sa", saID, made.CompanyID) == 0 {
		t.Fatal("not journaled")
	}
}

// An SA who is also an MRX does not review a company he made or edited as
// the SA: that is acting on the company's behalf (verification.md, conflict
// of interest). Another MRX decides.
func TestSAWhoIsMRXDoesNotReviewHisCompany(t *testing.T) {
	requireDB(t)
	testReferences(t)
	closeLinks(t)
	sa := newSA(t)
	_, err := testDB.Exec(`INSERT INTO platform_roles (user_id, role) VALUES ($1, 'mrx')`, sa.me().ID)
	must(err)
	mrx := newMRX(t)

	other := newSA(t) // a second SA without the MRX role
	review := func(edit bool) (int64, int64) {
		ownerMail := newEmail()
		var made createdDTO
		maker := sa
		if edit {
			maker = other
		}
		maker.do("POST", "/admin/companies", m{"company": saCompany(), "owner": m{"full_name": "Иесі", "email": ownerMail}}, 201, "", &made)
		owner := activate(t, linkToken(t, ownerMail, delivery.KindAccountInvite))
		if edit {
			// Made by the other SA; this one only edits the details before the review.
			var form m
			sa.do("GET", fmt.Sprintf("/admin/companies/%d/details", made.CompanyID), nil, 200, "", &form)
			stripForm(form)
			form["commercial_name"] = "Жаңа атау"
			sa.do("PUT", fmt.Sprintf("/admin/companies/%d", made.CompanyID), form, 204, "", nil)
		}
		owner.do("POST", ver(made.CompanyID), nil, 204, "", nil)
		owner.upload(ver(made.CompanyID)+"/documents?kind=registration", "талон.pdf", pdfFile, 204, "")
		owner.upload(ver(made.CompanyID)+"/documents?kind=authority", "бұйрық.pdf", pdfFile, 204, "")
		owner.do("POST", ver(made.CompanyID)+"/submit", nil, 204, "", nil)
		return made.CompanyID, requestID(t, made.CompanyID)
	}
	for _, edit := range []bool{false, true} {
		_, rid := review(edit)
		sa.do("GET", fmt.Sprintf("/mrx/requests/%d", rid), nil, 403, "conflict_of_interest", nil)
		sa.decide(rid, 1, "approve", "", 403, "conflict_of_interest")
		mrx.decide(rid, 1, "approve", "", 204, "")
	}
}
