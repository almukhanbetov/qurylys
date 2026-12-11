package legacyimport

import (
	"context"
	"database/sql"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"time"

	"github.com/qurylys/qurylys/backend/internal/audit"
)

// lockEntity serialises imports and rollbacks of one entity.
func lockEntity(ctx context.Context, tx *sql.Tx, entity string) error {
	_, err := tx.ExecContext(ctx, `SELECT pg_advisory_xact_lock(hashtext('legacy_import:' || $1))`, entity)
	return err
}

func startBatch(ctx context.Context, q *sql.Tx, b *Batch, rollsBack int64) (int64, time.Time, error) {
	var id int64
	var at time.Time
	var rb any
	if rollsBack > 0 {
		rb = rollsBack
	}
	err := q.QueryRowContext(ctx, `
		INSERT INTO import_batches (source, entity, mode, input_sha256, rolls_back)
		VALUES ($1, $2, $3, $4, $5) RETURNING id, started_at`,
		b.Source, b.Entity, b.Mode, b.InputSHA, rb).Scan(&id, &at)
	return id, at, err
}

func finishBatch(ctx context.Context, tx *sql.Tx, b *Batch) error {
	counts, err := json.Marshal(b.Counts)
	if err != nil {
		return err
	}
	return tx.QueryRowContext(ctx, `UPDATE import_batches SET counts = $2::jsonb, finished_at = now() WHERE id = $1 RETURNING finished_at`,
		b.ID, string(counts)).Scan(&b.FinishedAt)
}

// recordDryRun keeps the journal of a dry run after its changes were discarded.
func recordDryRun(ctx context.Context, db *sql.DB, b *Batch) error {
	tx, err := db.BeginTx(ctx, nil)
	if err != nil {
		return err
	}
	defer func() { _ = tx.Rollback() }()
	if b.ID, b.StartedAt, err = startBatch(ctx, tx, b, b.RollsBack); err != nil {
		return err
	}
	for _, r := range b.Results {
		if err := writeResult(ctx, tx, b.ID, r); err != nil {
			return err
		}
	}
	if err := finishBatch(ctx, tx, b); err != nil {
		return err
	}
	return tx.Commit()
}

func writeResult(ctx context.Context, tx *sql.Tx, batchID int64, r Result) error {
	var target any
	if r.TargetID > 0 {
		target = r.TargetID
	}
	_, err := tx.ExecContext(ctx, `
		INSERT INTO import_row_results (batch_id, source_id, outcome, reason, target_id) VALUES ($1, $2, $3, $4, $5)`,
		batchID, r.SourceID, r.Outcome, r.Reason, target)
	return err
}

// writeAudit records the run without names or row contents: counts only.
func writeAudit(ctx context.Context, tx *sql.Tx, action string, b *Batch) error {
	return audit.Write(ctx, tx, audit.Event{Action: action, Details: map[string]any{
		"batch_id": b.ID, "source": b.Source, "rolls_back": b.RollsBack, "input_sha256": b.InputSHA, "counts": b.Counts,
	}})
}

type mapping struct {
	sourceID  string
	targetID  int64
	createdBy int64
	value     string
}

type prevMap struct {
	targetID int64
	value    string
}

func mappedTarget(ctx context.Context, tx *sql.Tx, entity, sourceID string) (*prevMap, error) {
	var p prevMap
	err := tx.QueryRowContext(ctx, `
		SELECT target_id, source_value FROM import_id_map WHERE source = $1 AND entity = $2 AND source_id = $3`,
		SourceDIDAR, entity, sourceID).Scan(&p.targetID, &p.value)
	if errors.Is(err, sql.ErrNoRows) {
		return nil, nil
	}
	return &p, err
}

func insertMap(ctx context.Context, tx *sql.Tx, entity, sourceID string, targetID, batchID, createdBy int64, value string) error {
	var created any
	if createdBy > 0 {
		created = createdBy
	}
	_, err := tx.ExecContext(ctx, `
		INSERT INTO import_id_map (source, entity, source_id, target_id, batch_id, created_by_batch, source_value)
		VALUES ($1, $2, $3, $4, $5, $6, $7)`, SourceDIDAR, entity, sourceID, targetID, batchID, created, value)
	return err
}

func deleteMap(ctx context.Context, tx *sql.Tx, entity, sourceID string) error {
	_, err := tx.ExecContext(ctx, `DELETE FROM import_id_map WHERE source = $1 AND entity = $2 AND source_id = $3`,
		SourceDIDAR, entity, sourceID)
	return err
}

func mapsOfBatch(ctx context.Context, tx *sql.Tx, entity string, batchID int64) ([]mapping, error) {
	rows, err := tx.QueryContext(ctx, `
		SELECT source_id, target_id, COALESCE(created_by_batch, 0), source_value FROM import_id_map
		WHERE source = $1 AND entity = $2 AND batch_id = $3 ORDER BY target_id`, SourceDIDAR, entity, batchID)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	var out []mapping
	for rows.Next() {
		var m mapping
		if err := rows.Scan(&m.sourceID, &m.targetID, &m.createdBy, &m.value); err != nil {
			return nil, err
		}
		out = append(out, m)
	}
	return out, rows.Err()
}

func checkApplyBatch(ctx context.Context, tx *sql.Tx, batchID int64, entity string) error {
	var mode, ent string
	err := tx.QueryRowContext(ctx, `SELECT mode, entity FROM import_batches WHERE id = $1`, batchID).Scan(&mode, &ent)
	if errors.Is(err, sql.ErrNoRows) {
		return fmt.Errorf("batch %d does not exist", batchID)
	}
	if err != nil {
		return err
	}
	if mode != ModeApply || ent != entity {
		return fmt.Errorf("batch %d is a %s of %s, only an applied %s import can be rolled back", batchID, mode, ent, entity)
	}
	return nil
}

func brandExists(ctx context.Context, tx *sql.Tx, id int64) (bool, error) {
	var ok bool
	err := tx.QueryRowContext(ctx, `SELECT EXISTS (SELECT 1 FROM brands WHERE id = $1)`, id).Scan(&ok)
	return ok, err
}

// brandByFold uses the same key as the unique index brands_name_key (lower(name)).
func brandByFold(ctx context.Context, tx *sql.Tx, fold string) (int64, error) {
	var id int64
	err := tx.QueryRowContext(ctx, `SELECT id FROM brands WHERE lower(name) = lower($1)`, fold).Scan(&id)
	if errors.Is(err, sql.ErrNoRows) {
		return 0, nil
	}
	return id, err
}

// insertBrand creates a brand with the name only; the other fields stay
// empty (A3: logos, aliases and the rest of DIDAR are not imported).
func insertBrand(ctx context.Context, tx *sql.Tx, name string, published bool) (int64, error) {
	var id int64
	err := tx.QueryRowContext(ctx, `INSERT INTO brands (name, is_published) VALUES ($1, $2) RETURNING id`, name, published).Scan(&id)
	return id, err
}

type brandInfo struct {
	exists   bool
	version  int
	name     string
	products int
}

func brandState(ctx context.Context, tx *sql.Tx, id int64) (brandInfo, error) {
	var s brandInfo
	err := tx.QueryRowContext(ctx, `
		SELECT version, name, (SELECT count(*) FROM products WHERE brand_id = b.id) FROM brands b WHERE id = $1 FOR UPDATE`, id).
		Scan(&s.version, &s.name, &s.products)
	if errors.Is(err, sql.ErrNoRows) {
		return s, nil
	}
	s.exists = err == nil
	return s, err
}

func deleteBrand(ctx context.Context, tx *sql.Tx, id int64) error {
	_, err := tx.ExecContext(ctx, `DELETE FROM brands WHERE id = $1`, id)
	return err
}

// Report prints the journal of one batch: counts and every row that was not
// added, with its reason.
func Report(ctx context.Context, db *sql.DB, batchID int64, w io.Writer) error {
	var mode, source, entity, sha string
	var counts []byte
	var rollsBack sql.NullInt64
	err := db.QueryRowContext(ctx, `SELECT mode, source, entity, input_sha256, counts, rolls_back FROM import_batches WHERE id = $1`, batchID).
		Scan(&mode, &source, &entity, &sha, &counts, &rollsBack)
	if errors.Is(err, sql.ErrNoRows) {
		return fmt.Errorf("batch %d does not exist", batchID)
	}
	if err != nil {
		return err
	}
	fmt.Fprintf(w, "batch %d: %s %s %s", batchID, mode, source, entity)
	if rollsBack.Valid {
		fmt.Fprintf(w, " (rolls back %d)", rollsBack.Int64)
	}
	if sha != "" {
		fmt.Fprintf(w, " input sha256 %s", sha)
	}
	fmt.Fprintf(w, "\ncounts %s\n", counts)
	rows, err := db.QueryContext(ctx, `
		SELECT source_id, outcome, reason, COALESCE(target_id, 0) FROM import_row_results
		WHERE batch_id = $1 AND outcome NOT IN ('added', 'removed') ORDER BY outcome, source_id`, batchID)
	if err != nil {
		return err
	}
	defer rows.Close()
	for rows.Next() {
		var id, outcome, reason string
		var target int64
		if err := rows.Scan(&id, &outcome, &reason, &target); err != nil {
			return err
		}
		fmt.Fprintf(w, "%-9s source %-8s target %-6d %s\n", outcome, id, target, reason)
	}
	return rows.Err()
}
