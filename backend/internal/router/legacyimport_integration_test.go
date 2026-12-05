package router

// DIDAR brands import: dry run, apply, repeat without duplicates, matches to
// existing brands, rejected and disputed rows, rollback through the journal,
// the off switch.

import (
	"context"
	"strings"
	"testing"

	"github.com/qurylys/qurylys/backend/internal/legacyimport"
)

func brandsInput(lines ...string) *strings.Reader {
	return strings.NewReader(strings.Join(lines, "\n"))
}

func importBrands(t *testing.T, apply bool, lines ...string) *legacyimport.Batch {
	t.Helper()
	b, err := legacyimport.ImportBrands(context.Background(), testDB, brandsInput(lines...),
		legacyimport.Options{Apply: apply, Enabled: true})
	if err != nil {
		t.Fatal(err)
	}
	return b
}

func outcomes(b *legacyimport.Batch) map[string]string {
	out := map[string]string{}
	for _, r := range b.Results {
		out[r.SourceID] = r.Outcome + ":" + r.Reason
	}
	return out
}

func cleanImport(t *testing.T) {
	t.Helper()
	t.Cleanup(func() {
		for _, q := range []string{
			`DELETE FROM import_row_results`, `DELETE FROM import_id_map`,
			`DELETE FROM brands WHERE name LIKE 'DIDAR тест%'`,
		} {
			_, _ = testDB.Exec(q)
		}
		// Rollback batches reference apply batches: remove them first.
		_, _ = testDB.Exec(`DELETE FROM import_batches WHERE rolls_back IS NOT NULL`)
		_, _ = testDB.Exec(`DELETE FROM import_batches`)
	})
}

func brandCount(t *testing.T, like string) (n int) {
	t.Helper()
	must(testDB.QueryRow(`SELECT count(*) FROM brands WHERE name LIKE $1`, like).Scan(&n))
	return n
}

func TestDIDARBrandsImport(t *testing.T) {
	requireDB(t)
	cleanImport(t)
	_, err := testDB.Exec(`INSERT INTO brands (name) VALUES ('DIDAR тест Существующий')`)
	must(err)
	in := []string{
		`{"id": 1, "name": "DIDAR тест Альфа", "is_active": true}`,
		`{"id": 2, "name": "  didar ТЕСТ   существующий ", "is_active": true}`, // matches the existing brand
		`{"id": 3, "name": "DIDAR тест Неактивный", "is_active": false}`,
		`{"id": 4, "name": "", "is_active": true}`,
		`{"id": 5, "name": "DIDAR тест ` + strings.Repeat("Д", 100) + `", "is_active": true}`,
		`{"id": 6, "name": "DIDAR тест альфа", "is_active": true}`,  // same name as id 1
		`{"id": 1, "name": "DIDAR тест Повтор", "is_active": true}`, // same id as line 1
		`not json`,
		`{"name": "DIDAR тест Без id"}`,
		`{"id": 7, "name": "DIDAR тест Бета"}`,
	}
	before := brandCount(t, "DIDAR тест%")

	// Dry run: decisions are made, nothing is written but the journal.
	dry := importBrands(t, false, in...)
	if dry.Counts.Read != 10 || dry.Counts.Added != 2 || dry.Counts.Matched != 1 || dry.Counts.Skipped != 1 ||
		dry.Counts.Rejected != 4 || dry.Counts.Disputed != 2 || dry.Counts.Updated != 0 {
		t.Fatalf("dry run counts %+v", dry.Counts)
	}
	if brandCount(t, "DIDAR тест%") != before {
		t.Fatal("a dry run wrote brands")
	}
	var maps int
	must(testDB.QueryRow(`SELECT count(*) FROM import_id_map`).Scan(&maps))
	if maps != 0 {
		t.Fatal("a dry run wrote id mappings")
	}

	// Apply: the same decisions, written.
	b := importBrands(t, true, in...)
	o := outcomes(b)
	want := map[string]string{
		"1": "added:", "2": "matched:same_name_exists", "3": "skipped:inactive_in_source", "4": "rejected:name_empty",
		"5": "rejected:name_too_long", "6": "disputed:duplicate_name_in_input:line:1", "line:7": "disputed:duplicate_id_in_input",
		"line:8": "rejected:malformed_line", "line:9": "rejected:id_missing", "7": "added:",
	}
	for k, v := range want {
		if o[k] != v {
			t.Errorf("row %s: %q, want %q", k, o[k], v)
		}
	}
	if brandCount(t, "DIDAR тест%") != before+2 {
		t.Fatalf("brands after apply: %d", brandCount(t, "DIDAR тест%"))
	}

	// Repeat of the same batch: no duplicates, everything already imported.
	again := importBrands(t, true, in...)
	if again.Counts.Added != 0 || again.Counts.Matched != 0 || again.Counts.Skipped != 4 || brandCount(t, "DIDAR тест%") != before+2 {
		t.Fatalf("repeat: %+v", again.Counts)
	}
	if outcomes(again)["1"] != "skipped:already_imported" || outcomes(again)["2"] != "skipped:already_imported" {
		t.Fatalf("repeat outcomes %v", outcomes(again))
	}

	// A renamed source brand is disputed, never applied silently.
	changed := importBrands(t, true, `{"id": 1, "name": "DIDAR тест Альфа Новая", "is_active": true}`)
	if outcomes(changed)["1"] != "disputed:source_name_changed" {
		t.Fatalf("changed: %v", outcomes(changed))
	}

	// Rollback keeps a brand that a card uses and one renamed after import.
	var alpha, beta, card int64
	must(testDB.QueryRow(`SELECT id FROM brands WHERE name = 'DIDAR тест Альфа'`).Scan(&alpha))
	must(testDB.QueryRow(`SELECT id FROM brands WHERE name = 'DIDAR тест Бета'`).Scan(&beta))
	card = realCard(t, "piece")
	_, err = testDB.Exec(`UPDATE products SET brand_id = $1 WHERE id = $2`, alpha, card)
	must(err)
	t.Cleanup(func() { _, _ = testDB.Exec(`UPDATE products SET brand_id = NULL WHERE id = $1`, card) })

	// The off switch: no apply and no rollback.
	if _, err := legacyimport.RollbackBrands(context.Background(), testDB, b.ID, legacyimport.Options{Apply: true}); err != legacyimport.ErrDisabled {
		t.Fatalf("disabled rollback: %v", err)
	}
	if _, err := legacyimport.ImportBrands(context.Background(), testDB, brandsInput(in...), legacyimport.Options{Apply: true}); err != legacyimport.ErrDisabled {
		t.Fatalf("disabled import: %v", err)
	}

	rb, err := legacyimport.RollbackBrands(context.Background(), testDB, b.ID, legacyimport.Options{Apply: true, Enabled: true})
	must(err)
	ro := map[int64]string{}
	for _, r := range rb.Results {
		ro[r.TargetID] = r.Outcome + ":" + r.Reason
	}
	if ro[alpha] != "kept:linked_to_1_cards" || ro[beta] != "removed:" || rb.Counts.Unmapped != 1 {
		t.Fatalf("rollback %v %+v", ro, rb.Counts)
	}
	var existing int
	must(testDB.QueryRow(`SELECT count(*) FROM brands WHERE name = 'DIDAR тест Существующий'`).Scan(&existing))
	if existing != 1 || brandCount(t, "DIDAR тест Бета") != 0 || brandCount(t, "DIDAR тест Альфа") != 1 {
		t.Fatal("rollback removed a brand it did not create or kept one it should remove")
	}

	// Rolling back again changes nothing; re-import restores without duplicates.
	rb2, err := legacyimport.RollbackBrands(context.Background(), testDB, b.ID, legacyimport.Options{Apply: true, Enabled: true})
	must(err)
	if rb2.Counts.Removed != 0 || rb2.Counts.Unmapped != 0 || rb2.Counts.Kept != 1 {
		t.Fatalf("second rollback %+v", rb2.Counts)
	}
	re := importBrands(t, true, in...)
	if re.Counts.Added != 1 || re.Counts.Matched != 1 || outcomes(re)["1"] != "skipped:already_imported" ||
		brandCount(t, "DIDAR тест%") != before+2 {
		t.Fatalf("re-import %+v %v", re.Counts, outcomes(re))
	}

	// Only applied imports can be rolled back; the audit log has counts, no names.
	if _, err := legacyimport.RollbackBrands(context.Background(), testDB, dry.ID, legacyimport.Options{Apply: true, Enabled: true}); err == nil {
		t.Fatal("rolled back a dry run")
	}
	var audits, leaked int
	must(testDB.QueryRow(`SELECT count(*), count(*) FILTER (WHERE details::text LIKE '%DIDAR тест%') FROM audit_events WHERE action LIKE 'import.brands%'`).Scan(&audits, &leaked))
	if audits < 4 || leaked != 0 {
		t.Fatalf("audit %d leaked %d", audits, leaked)
	}
}
