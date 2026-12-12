package references

import (
	"os"
	"strings"
	"testing"
)

func TestParseOKED(t *testing.T) {
	in := "\xef\xbb\xbfcode,name_kk,name_ru\n" +
		"G,Сауда,Торговля\n" + // section heading
		"46.7,Топ,Группа\n" + // group heading
		"46.73.0,Құрылыс материалдары,Оптовая торговля стройматериалами\n" +
		"47521,Бөлшек,Розница\n" + // digits only: normalised
		"46.73.0,Қайта,Повтор\n" +
		"4.6.7,Қате,Ошибка\n" +
		"46.74.0,,Нет казахского\n"
	rows, skipped, problems, sum, err := Parse(OKED, strings.NewReader(in))
	if err != nil {
		t.Fatal(err)
	}
	if len(rows) != 2 || rows[0].Code != "46.73.0" || rows[1].Code != "47.52.1" {
		t.Fatalf("rows: %+v", rows)
	}
	if len(skipped) != 2 || len(problems) != 3 || len(sum) != 64 {
		t.Fatalf("skipped %+v problems %+v sum %q", skipped, problems, sum)
	}
	if problems[0].Line != 6 || !strings.Contains(problems[0].Reason, "repeats line 4") {
		t.Fatalf("duplicate: %+v", problems[0])
	}
}

// The official file of stat.gov.kz: CODE,NAME_KZ,NAME_RU, codes without dots,
// every level of the hierarchy and the «0 Всего» total.
func TestParseStatGovFile(t *testing.T) {
	in := "\"CODE\",\"NAME_KZ\",\"NAME_RU\"\n" +
		"A,\"Ауыл, орман\",\"Сельское, лесное\"\n" +
		"01,Өсімдік,Растениеводство\n011,Бір жылдық,Однолетние\n0111,Дәнді,Зерновые\n" +
		"01111,Дәнді дақылдар,Выращивание зерновых\n0,Барлығы,Всего\n"
	rows, skipped, problems, _, err := Parse(OKED, strings.NewReader(in))
	if err != nil || len(problems) > 0 {
		t.Fatal(err, problems)
	}
	if len(rows) != 1 || rows[0].Code != "01.11.1" || rows[0].NameKK != "Дәнді дақылдар" || len(skipped) != 5 {
		t.Fatalf("rows %+v skipped %+v", rows, skipped)
	}
}

func TestParseTaxRegimes(t *testing.T) {
	in := "code;name_kk;name_ru;sort_order;is_active\n" +
		"General;Жалпы;Общий;10;да\n" + // the code is lowered
		"old_one;Ескі;Старый;;false\n" +
		"bad code;А;Б;1;true\n" +
		"x;А;Б;первый;true\n"
	rows, _, problems, _, err := Parse(TaxRegimes, strings.NewReader(in))
	if err != nil {
		t.Fatal(err)
	}
	if len(rows) != 2 || rows[0].Code != "general" || rows[0].SortOrder != 10 || !rows[0].Active || rows[1].Active {
		t.Fatalf("rows: %+v", rows)
	}
	if len(problems) != 2 {
		t.Fatalf("problems: %+v", problems)
	}
	if _, _, _, _, err := Parse(OKED, strings.NewReader("code;name_ru\n")); err == nil {
		t.Fatal("a header without name_kk must be refused")
	}
	if _, _, _, _, err := Parse(OKED, strings.NewReader("code;name_kk;name_ru\n46.73.0;\xff;x\n")); err == nil {
		t.Fatal("non-UTF-8 must be refused")
	}
}

// The test lists for local stands are all marked as test data, so they can
// never be loaded without -allow-test.
func TestFixturesAreTestData(t *testing.T) {
	for kind, file := range map[Kind]string{OKED: "testdata/oked-test.csv", TaxRegimes: "testdata/tax-regimes-test.csv", KATO: "testdata/kato-test.csv"} {
		f, err := os.Open(file)
		if err != nil {
			t.Fatal(err)
		}
		rows, _, problems, _, err := Parse(kind, f)
		f.Close()
		if err != nil || len(problems) > 0 || len(rows) == 0 {
			t.Fatalf("%s: %v %+v", file, err, problems)
		}
		for _, r := range rows {
			if !IsTest(kind, r) {
				t.Fatalf("%s: %s is not marked as test data", file, r.Code)
			}
		}
	}
}

// The official КАТО of stat.gov.kz as stored in deploy/references: every unit
// finds its parent, settlements are told from administrative units, and the
// cities of republican significance hold their districts directly.
func TestParseOfficialKATO(t *testing.T) {
	f, err := os.Open("../../../deploy/references/kato-nk-rk-11-2025-2026-11-17.csv")
	if err != nil {
		t.Fatal(err)
	}
	defer f.Close()
	rows, skipped, problems, _, err := Parse(KATO, f)
	if err != nil || len(problems) > 0 || len(skipped) > 0 {
		t.Fatalf("%v %+v %+v", err, problems, skipped)
	}
	by := map[string]Row{}
	settlements, regions := 0, 0
	for _, r := range rows {
		by[r.Code] = r
		if r.Settlement {
			settlements++
		}
		if r.Level == 1 {
			regions++
		}
		if IsTest(KATO, r) {
			t.Fatalf("%s looks like test data", r.Code)
		}
	}
	if len(rows) != 15585 || regions != 20 || settlements != 13019 {
		t.Fatalf("rows %d regions %d settlements %d", len(rows), regions, settlements)
	}
	// No settlement has units below it.
	for _, r := range rows {
		if p, ok := by[r.Parent]; ok && p.Settlement && p.Level > 1 {
			t.Fatalf("%s is below the settlement %s", r.Code, p.Code)
		}
	}
	for code, want := range map[string]struct {
		parent     string
		settlement bool
	}{
		"750000000": {"", true},           // Алматы қ.
		"751110000": {"750000000", false}, // Алмалы ауданы: no level 2 in between
		"100000000": {"", false},          // Абай облысы
		"101000000": {"100000000", false}, // Семей Қ.Ә.
		"101010000": {"101000000", true},  // Семей қ.
		"103230000": {"103200000", false}, // Қараауыл а.о.
		"103230100": {"103230000", true},  // Қараауыл а.
	} {
		r := by[code]
		if r.Parent != want.parent || r.Settlement != want.settlement {
			t.Fatalf("%s: %+v", code, r)
		}
	}
}

func TestParseKATOProblems(t *testing.T) {
	in := "code,name_kk,name_ru\n910000000,ТЕСТ облысы,ТЕСТ область\n" +
		"913230100,ТЕСТ а.,с.ТЕСТ\n" + // its district and okrug are absent: belongs to the region
		"920000100,ТЕСТ а.,с.ТЕСТ\n" + // no region 92
		"12345,Қате,Ошибка\n"
	rows, _, problems, _, err := Parse(KATO, strings.NewReader(in))
	if err != nil {
		t.Fatal(err)
	}
	if len(rows) != 3 || rows[1].Parent != "910000000" || len(problems) != 2 {
		t.Fatalf("rows %+v problems %+v", rows, problems)
	}
}
