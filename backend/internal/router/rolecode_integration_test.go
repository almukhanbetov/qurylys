package router

import (
	"fmt"
	"strings"
	"testing"
)

// login signs c in with a role code and returns the started session's company.
func (c *client) loginAs(contact, code string, status int, errCode string) *int64 {
	c.t.Helper()
	c.cookie = ""
	c.do("POST", "/auth/login", m{"contact": contact, "password": pass, "role_code": code}, status, errCode, nil)
	if status != 204 {
		if c.cookie != "" {
			c.t.Fatalf("%s: session given on failure", code)
		}
		return nil
	}
	return c.me().ActiveCompanyID
}

func (c *client) createCompanyAs(buyer, supplier bool) int64 {
	c.t.Helper()
	body := company()
	body["is_buyer"], body["is_supplier"] = buyer, supplier
	var x struct{ ID int64 }
	c.do("POST", "/companies", body, 201, "", &x)
	return x.ID
}

func TestLoginRoleCode(t *testing.T) {
	buyer, buyerMail := registered(t)
	buyerCo := buyer.createCompanyAs(true, false)
	seller, sellerMail := registered(t)
	sellerCo := seller.createCompanyAs(false, true)
	mrx := newMRX(t)
	mrxMail := *mrx.me().Email
	_, plainMail := registered(t)

	if got := strings.Join(buyer.me().RoleCodes, ","); got != "MP" {
		t.Fatalf("buyer codes: %q", got)
	}
	if got := strings.Join(seller.me().RoleCodes, ","); got != "SL" {
		t.Fatalf("seller codes: %q", got)
	}

	// The right code opens a session in the company where the role applies;
	// case and spaces do not matter.
	c := newClient(t)
	if id := c.loginAs(buyerMail, " mp ", 204, ""); id == nil || *id != buyerCo {
		t.Fatalf("buyer company: %v", id)
	}
	if id := c.loginAs(sellerMail, "SL", 204, ""); id == nil || *id != sellerCo {
		t.Fatalf("seller company: %v", id)
	}
	c.loginAs(mrxMail, "MRX", 204, "")

	// Without a code sign-in works as before (existing accounts, Flutter).
	c.loginAs(plainMail, "", 204, "")
	c.do("POST", "/auth/login", m{"contact": buyerMail, "password": pass}, 204, "", nil)

	// Another role's code, a TZ role that cannot be held yet, a role of no company.
	c.loginAs(buyerMail, "SL", 403, "role_not_assigned")
	c.loginAs(sellerMail, "MP", 403, "role_not_assigned")
	c.loginAs(sellerMail, "MRX", 403, "role_not_assigned")
	c.loginAs(mrxMail, "MP", 403, "role_not_assigned")
	c.loginAs(plainMail, "MP", 403, "role_not_assigned")
	c.loginAs(buyerMail, "GD", 403, "role_not_assigned")
	c.loginAs(buyerMail, "SA", 403, "role_not_assigned")

	// Unknown codes, DIDAR codes and DIDAR access words are not codes here.
	for _, code := range []string{"XX", "D_BUYER", "MRXD", "DA", "QRY-1", "M", "mp1", "ЖЖ"} {
		c.loginAs(buyerMail, code, 400, "invalid_role_code")
	}
	// The password is still checked first for real codes: no hint about roles.
	c.cookie = ""
	c.do("POST", "/auth/login", m{"contact": sellerMail, "password": "wrong password", "role_code": "MP"}, 401, "invalid_credentials", nil)

	// A suspended company gives no role; a code never grants one.
	_, err := testDB.Exec(`UPDATE companies SET status = 'suspended' WHERE id = $1`, buyerCo)
	must(err)
	c.loginAs(buyerMail, "MP", 403, "role_not_assigned")
	if codes := buyer.me().RoleCodes; len(codes) != 0 {
		t.Fatalf("suspended company still gives %v", codes)
	}
	if r := buyer.me().PlatformRoles; len(r) != 0 {
		t.Fatalf("roles appeared: %v", r)
	}
}

// With several companies the code starts in the one used most recently.
func TestLoginRoleCodePicksRecentCompany(t *testing.T) {
	owner, mail := registered(t)
	first := owner.createCompanyAs(true, true)
	second := owner.createCompanyAs(true, false)
	owner.do("PUT", "/me/active-company", m{"company_id": first}, 204, "", nil)
	_, err := testDB.Exec(`UPDATE sessions SET last_seen_at = now() + interval '1 minute' WHERE user_id = $1 AND active_company_id = $2`, owner.me().ID, first)
	must(err)

	c := newClient(t)
	if id := c.loginAs(mail, "MP", 204, ""); id == nil || *id != first {
		t.Fatalf("MP: %v, want %d", id, first)
	}
	if id := c.loginAs(mail, "SL", 204, ""); id == nil || *id != first {
		t.Fatalf("SL: %v, want %d (only supplier)", id, first)
	}
	// Without a code several companies leave the choice to the user, as before.
	if id := c.loginAs(mail, "", 204, ""); id != nil {
		t.Fatalf("no code: %v", id)
	}
	_ = second
	if got := fmt.Sprint(owner.me().RoleCodes); got != "[MP SL]" {
		t.Fatalf("codes: %s", got)
	}
}
