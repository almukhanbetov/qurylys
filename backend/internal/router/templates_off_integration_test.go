package router

// The rollback after the template import (deploy/sql/catalog-v2-templates-off.sql):
// the imported templates are archived, nothing is deleted. Categories lose
// their form template; cards and requests keep their version and open as
// before; a later import publishes the templates again as the next version.

import (
	"fmt"
	"os"
	"strings"
	"testing"

	"github.com/qurylys/qurylys/backend/internal/auth"
	"github.com/qurylys/qurylys/backend/internal/templates"
)

// templatesOff is the statement of the rollback script that writes, as it is in the file.
func templatesOff(t *testing.T) string {
	t.Helper()
	b, err := os.ReadFile("../../../deploy/sql/catalog-v2-templates-off.sql")
	must(err)
	s := string(b)
	i := strings.Index(s, "\nUPDATE attribute_template_versions")
	if i < 0 || strings.Count(s, "\nUPDATE ") != 1 || strings.Contains(s, "DELETE") || strings.Contains(s, "INSERT") {
		t.Fatal("the script must write with one UPDATE and nothing else")
	}
	j := strings.Index(s[i:], ";")
	return s[i : i+j]
}

func TestTemplatesOffRollback(t *testing.T) {
	productForm(t)
	hideRealCards(t)
	mod := withPermission(t, auth.PermCatalogModerate)
	cement := categoryID("cement")
	var card struct{ ID int64 }
	mod.do("POST", "/admin/products", formFields("cement"), 201, "", &card)
	owner, company := verifiedSupplier(t)
	p := formProducts["cement"]
	f := with(cardFields(t), "category_id", cement, "unit", p.unit, "characteristics", p.ok)
	req := owner.newRequest(company, f)
	owner.do("POST", fmt.Sprintf("%s/%d/submit", cr(company), req), nil, 204, "", nil)
	draft := owner.newRequest(company, with(f, "gtin", newGTIN()))

	var v1 int64
	must(testDB.QueryRow(`SELECT template_version_id FROM products WHERE id = $1`, card.ID).Scan(&v1))
	before, values := catalogSum(), perCard()
	cardBefore := mod.formCard(card.ID)
	user, _ := registered(t)
	path := fmt.Sprintf("/categories/%d/template", cement)

	// Archive: a manual template stays; a second run changes nothing.
	var manual int64
	must(testDB.QueryRow(`UPDATE attribute_templates SET managed = 'manual' WHERE code = 'bricks' RETURNING id`).Scan(&manual))
	off := templatesOff(t)
	res, err := testDB.Exec(off)
	must(err)
	if n, _ := res.RowsAffected(); n != int64(len(pilotSlugs)-1) {
		t.Fatalf("archived %d versions, want %d", n, len(pilotSlugs)-1)
	}
	res, err = testDB.Exec(off)
	must(err)
	if n, _ := res.RowsAffected(); n != 0 {
		t.Fatalf("a second run archived %d", n)
	}
	var active int
	must(testDB.QueryRow(`SELECT count(*) FROM attribute_template_versions WHERE status = 'active' AND template_id <> $1`, manual).Scan(&active))
	if active != 0 {
		t.Fatalf("%d imported versions still active", active)
	}
	user.do("GET", fmt.Sprintf("/categories/%d/template", categoryID("bricks")), nil, 200, "", new(templates.Template))
	_, err = testDB.Exec(`UPDATE attribute_templates SET managed = 'import' WHERE id = $1`, manual)
	must(err)

	// Nothing else changed; the card and the requests open with their values.
	if catalogSum() != before || fmt.Sprint(perCard()) != fmt.Sprint(values) {
		t.Fatal("archiving changed cards, offers, requests or categories")
	}
	var none *templates.Template
	user.do("GET", path, nil, 200, "", &none)
	if none != nil {
		t.Fatalf("an archived template is still offered: %+v", none)
	}
	got := mod.formCard(card.ID)
	if fmt.Sprint(got.Characteristics) != fmt.Sprint(cardBefore.Characteristics) || len(got.Attributes) == 0 || len(got.Attributes) != len(cardBefore.Attributes) {
		t.Fatalf("card after archiving: %+v, before %+v", got.Characteristics, cardBefore.Characteristics)
	}
	var rev struct{ Attributes []templates.Shown }
	mod.do("GET", fmt.Sprintf("/catalog/moderation/requests/%d", req), nil, 200, "", &rev)
	if len(rev.Attributes) == 0 {
		t.Fatal("the request under review lost its characteristics")
	}
	owner.do("GET", fmt.Sprintf("%s/%d", cr(company), draft), nil, 200, "", nil)
	// The request under review is decided as before.
	mod.confirm(req, 1, 204, "")
	mod.moderate(req, 1, "approve", "", 204, "")
	var r reqDTO
	owner.do("GET", fmt.Sprintf("%s/%d", cr(company), req), nil, 200, "", &r)
	if r.ProductID == nil || mod.formCard(*r.ProductID).Characteristics["cement_type"] != p.ok["cement_type"] {
		t.Fatalf("approved after archiving: %+v", r)
	}

	// The import publishes the same templates again as version 2; the card keeps version 1.
	rep := importTemplates(t, pilotFiles(), templates.Options{Apply: true, AllowDraft: true})
	if !rep.Applied {
		t.Fatalf("re-import: %+v", rep)
	}
	var tpl templates.Template
	user.do("GET", path, nil, 200, "", &tpl)
	var v int64
	must(testDB.QueryRow(`SELECT template_version_id FROM products WHERE id = $1`, card.ID).Scan(&v))
	if tpl.Version != 2 || v != v1 {
		t.Fatalf("re-import: template version %d, card version id %d (was %d)", tpl.Version, v, v1)
	}
	must(testDB.QueryRow(`SELECT count(*) FROM attribute_template_versions WHERE status = 'active'`).Scan(&active))
	if active != len(pilotSlugs) {
		t.Fatalf("%d active versions after the re-import", active)
	}
}
