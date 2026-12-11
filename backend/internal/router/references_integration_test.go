package router

// Loading the official ОКЭД and tax regime lists: dry run, apply, update,
// deactivation of codes missing from a new file, test rows refused, and a
// company that keeps a deactivated code.

import (
	"context"
	"fmt"
	"strings"
	"testing"

	"github.com/qurylys/qurylys/backend/internal/references"
)

func loadList(t *testing.T, kind references.Kind, opt references.Options, lines ...string) (*references.Report, error) {
	t.Helper()
	return references.Load(context.Background(), testDB, kind, strings.NewReader(strings.Join(lines, "\n")), opt)
}

func activeCodes(t *testing.T, like string) (n int) {
	t.Helper()
	must(testDB.QueryRow(`SELECT count(*) FROM oked_codes WHERE code LIKE $1 AND is_active`, like).Scan(&n))
	return n
}

// missingUse is the number of companies with a code that the file lacks; -1 if it is not listed.
func missingUse(rep *references.Report, code string) int {
	for _, m := range rep.Missing {
		if m.Code == code {
			return m.Companies
		}
	}
	return -1
}

func TestReferenceLoading(t *testing.T) {
	testReferences(t) // test_regime for the registration below
	t.Cleanup(func() {
		_, _ = testDB.Exec(`UPDATE companies SET oked = NULL WHERE oked LIKE '99.98.%'`)
		_, _ = testDB.Exec(`DELETE FROM oked_codes WHERE code LIKE '99.98.%'`)
		_, _ = testDB.Exec(`DELETE FROM tax_regimes WHERE code = 'load_check'`)
	})
	header := "code;name_kk;name_ru"
	first := []string{header, "99.98.1;Жүктеу тексерісі 1;Проверка загрузки 1", "99.98.2;Жүктеу тексерісі 2;Проверка загрузки 2"}

	// Dry run: a report, nothing written.
	rep, err := loadList(t, references.OKED, references.Options{}, first...)
	if err != nil || rep.Applied || len(rep.Added) != 2 || activeCodes(t, "99.98.%") != 0 {
		t.Fatalf("dry run: %v %+v", err, rep)
	}
	// Apply: rows and one audit event with the file checksum.
	rep, err = loadList(t, references.OKED, references.Options{Apply: true}, first...)
	if err != nil || !rep.Applied || activeCodes(t, "99.98.%") != 2 {
		t.Fatalf("apply: %v %+v", err, rep)
	}
	var audited int
	must(testDB.QueryRow(`SELECT count(*) FROM audit_events WHERE action = 'references.loaded' AND details->>'sha256' = $1`, rep.SHA256).Scan(&audited))
	if audited != 1 {
		t.Fatalf("audit events: %d", audited)
	}
	// Repeating the same file changes nothing.
	if rep, _ = loadList(t, references.OKED, references.Options{Apply: true}, first...); rep.Unchanged != 2 || len(rep.Added)+len(rep.Changed) != 0 {
		t.Fatalf("repeat: %+v", rep)
	}

	// A company registers with 99.98.2.
	owner, _ := registered(t)
	var created struct{ ID int64 }
	form := with2(businessForm(), "oked", "99.98.2")
	owner.do("POST", "/companies", form, 201, "", &created)

	// A new file without 99.98.2: listed with its company, kept active by default...
	second := []string{header, "99.98.1;Жүктеу тексерісі (жаңа);Проверка загрузки (новое)"}
	rep, err = loadList(t, references.OKED, references.Options{Apply: true}, second...)
	if err != nil || len(rep.Changed) != 1 || missingUse(rep, "99.98.2") != 1 || activeCodes(t, "99.98.2") != 1 {
		t.Fatalf("missing kept: %v %+v", err, rep)
	}
	// ...and deactivated on request: not offered, not accepted for new choices.
	rep, err = loadList(t, references.OKED, references.Options{Apply: true, DeactivateMissing: true}, second...)
	if err != nil || rep.Deactivated < 1 || activeCodes(t, "99.98.2") != 0 || activeCodes(t, "99.98.1") != 1 {
		t.Fatalf("deactivate: %v %+v", err, rep)
	}
	var opts struct{ OKED []struct{ Code string } }
	owner.do("GET", "/registration/options", nil, 200, "", &opts)
	for _, o := range opts.OKED {
		if o.Code == "99.98.2" {
			t.Fatal("a deactivated code is offered")
		}
	}
	owner.do("POST", "/registration/check", form, 400, "invalid_oked", nil)
	// The company keeps its code and can still save its other details.
	put := with2(form, "consents", nil, "bin", details(owner, created.ID)["bin"], "city", "Шымкент")
	owner.do("PUT", fmt.Sprintf("/companies/%d", created.ID), put, 204, "", nil)
	if got := details(owner, created.ID); got["oked"] != "99.98.2" || got["city"] != "Шымкент" {
		t.Fatalf("company with a deactivated code: %v", got)
	}

	// Test rows and broken files are refused as a whole.
	before := activeCodes(t, "%")
	_, err = loadList(t, references.OKED, references.Options{Apply: true}, header, "99.98.3;Жарамды;Годный", "99.99.5;ТЕСТ;ТЕСТ")
	if err == nil || activeCodes(t, "%") != before {
		t.Fatalf("test rows must be refused without -allow-test: %v", err)
	}
	_, err = loadList(t, references.OKED, references.Options{Apply: true}, header, "99.98.3;Жарамды;Годный", "9.9;x;y")
	if err == nil || activeCodes(t, "%") != before {
		t.Fatalf("a broken file must not be loaded in part: %v", err)
	}

	// Tax regimes: own code, order and names.
	rep, err = loadList(t, references.TaxRegimes, references.Options{Apply: true},
		"code,name_kk,name_ru,sort_order", "load_check,Жүктеу режимі,Режим загрузки,5")
	if err != nil || len(rep.Added) != 1 {
		t.Fatalf("tax regimes: %v %+v", err, rep)
	}
	var order int
	must(testDB.QueryRow(`SELECT sort_order FROM tax_regimes WHERE code = 'load_check' AND is_active`).Scan(&order))
	if order != 5 {
		t.Fatalf("sort_order %d", order)
	}
}
