package legacyimport

import (
	"bufio"
	"bytes"
	"context"
	"crypto/sha256"
	"database/sql"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"strconv"
	"strings"
	"unicode"
	"unicode/utf8"

	"github.com/qurylys/qurylys/backend/internal/brands"
)

// ErrDisabled: applying or rolling back needs LEGACY_IMPORT_ENABLED=true.
var ErrDisabled = errors.New("legacy import is disabled: set LEGACY_IMPORT_ENABLED=true to apply or roll back")

const maxInput = 32 << 20 // 32 MiB of JSON Lines is far above any brand list

// Options of a brand import.
type Options struct {
	Apply           bool
	Enabled         bool
	IncludeInactive bool
}

// parsedRow is one input line after validation, before it meets the database.
type parsedRow struct {
	key      string // source id, or "line:N" when the id is unusable
	name     string // normalised
	fold     string // lower-cased normalised name, the uniqueness key of brands
	outcome  string // pre-decided outcome (rejected, skipped, disputed) or ""
	reason   string
	sourceID int64
	// hidden: inactive in DIDAR (imported only with -include-inactive); the
	// brand is created unpublished (is_active = false means hidden, A9).
	hidden bool
}

// brandName mirrors the rules of the brands directory (brands.name).
func brandName(raw string) (string, string) {
	v := brands.Normalize(raw)
	switch {
	case v == "":
		return "", "name_empty"
	case utf8.RuneCountInString(v) > 100:
		return "", "name_too_long"
	case strings.ContainsFunc(v, unicode.IsControl):
		return "", "name_invalid"
	}
	return v, ""
}

// parseBrands reads JSON Lines and decides what can be decided without the
// database: malformed lines, invalid names, inactive rows, duplicates.
func parseBrands(r io.Reader, includeInactive bool) ([]parsedRow, string, error) {
	data, err := io.ReadAll(io.LimitReader(r, maxInput+1))
	if err != nil {
		return nil, "", err
	}
	if len(data) > maxInput {
		return nil, "", fmt.Errorf("input is larger than %d bytes", maxInput)
	}
	sum := sha256.Sum256(data)
	var rows []parsedRow
	seenID := map[int64]int{}
	seenName := map[string]int{}
	sc := bufio.NewScanner(bytes.NewReader(data))
	sc.Buffer(make([]byte, 64<<10), 1<<20)
	line := 0
	for sc.Scan() {
		line++
		text := strings.TrimSpace(sc.Text())
		if text == "" {
			continue
		}
		row := parsedRow{key: "line:" + strconv.Itoa(line)}
		var in BrandRow
		dec := json.NewDecoder(strings.NewReader(text))
		dec.DisallowUnknownFields()
		if err := dec.Decode(&in); err != nil {
			row.outcome, row.reason = OutcomeRejected, "malformed_line"
			rows = append(rows, row)
			continue
		}
		if in.ID == nil || *in.ID < 1 {
			row.outcome, row.reason = OutcomeRejected, "id_missing"
			rows = append(rows, row)
			continue
		}
		row.sourceID = *in.ID
		if _, dup := seenID[*in.ID]; dup {
			row.outcome, row.reason = OutcomeDisputed, "duplicate_id_in_input"
			rows = append(rows, row)
			continue
		}
		seenID[*in.ID] = line
		row.key = strconv.FormatInt(*in.ID, 10)
		if in.Name == nil {
			row.outcome, row.reason = OutcomeRejected, "name_empty"
			rows = append(rows, row)
			continue
		}
		name, bad := brandName(*in.Name)
		if bad != "" {
			row.outcome, row.reason = OutcomeRejected, bad
			rows = append(rows, row)
			continue
		}
		row.name, row.fold = name, strings.ToLower(name)
		row.hidden = in.IsActive != nil && !*in.IsActive
		if !includeInactive && row.hidden {
			row.outcome, row.reason = OutcomeSkipped, "inactive_in_source"
			rows = append(rows, row)
			continue
		}
		if first, dup := seenName[row.fold]; dup {
			row.outcome, row.reason = OutcomeDisputed, "duplicate_name_in_input:line:"+strconv.Itoa(first)
			rows = append(rows, row)
			continue
		}
		seenName[row.fold] = line
		rows = append(rows, row)
	}
	if err := sc.Err(); err != nil {
		return nil, "", err
	}
	return rows, hex.EncodeToString(sum[:]), nil
}

// ImportBrands runs one batch. A dry run decides every row inside a
// transaction that is rolled back, then records only the journal.
func ImportBrands(ctx context.Context, db *sql.DB, input io.Reader, opt Options) (*Batch, error) {
	if opt.Apply && !opt.Enabled {
		return nil, ErrDisabled
	}
	rows, sha, err := parseBrands(input, opt.IncludeInactive)
	if err != nil {
		return nil, err
	}
	mode := ModeDryRun
	if opt.Apply {
		mode = ModeApply
	}
	b := &Batch{Source: SourceDIDAR, Entity: EntityBrands, Mode: mode, InputSHA: sha}
	b.Counts.Read = len(rows)

	tx, err := db.BeginTx(ctx, nil)
	if err != nil {
		return nil, err
	}
	defer func() { _ = tx.Rollback() }()
	if err := lockEntity(ctx, tx, EntityBrands); err != nil {
		return nil, err
	}
	if b.ID, b.StartedAt, err = startBatch(ctx, tx, b, 0); err != nil {
		return nil, err
	}
	for _, r := range rows {
		res, err := decideBrand(ctx, tx, b.ID, r, opt.Apply)
		if err != nil {
			return nil, fmt.Errorf("row %s: %w", r.key, err)
		}
		b.Results = append(b.Results, res)
		b.Counts.add(res.Outcome)
	}
	if !opt.Apply {
		// Discard every change, then keep only the journal of the dry run.
		if err := tx.Rollback(); err != nil {
			return nil, err
		}
		return b, recordDryRun(ctx, db, b)
	}
	if err := finishBatch(ctx, tx, b); err != nil {
		return nil, err
	}
	if err := writeAudit(ctx, tx, "import.brands", b); err != nil {
		return nil, err
	}
	return b, tx.Commit()
}

// decideBrand applies the rules to one parsed row. With apply=false it still
// inserts inside the (rolled back) transaction, so the dry run meets the same
// constraints as the real run.
func decideBrand(ctx context.Context, tx *sql.Tx, batchID int64, r parsedRow, apply bool) (Result, error) {
	res := Result{SourceID: r.key, Outcome: r.outcome, Reason: r.reason}
	if res.Outcome == "" {
		if err := mapBrand(ctx, tx, batchID, r, &res); err != nil {
			return res, err
		}
	}
	if err := writeResult(ctx, tx, batchID, res); err != nil {
		return res, err
	}
	return res, nil
}

func mapBrand(ctx context.Context, tx *sql.Tx, batchID int64, r parsedRow, res *Result) error {
	prev, err := mappedTarget(ctx, tx, EntityBrands, r.key)
	if err != nil {
		return err
	}
	if prev != nil {
		exists, err := brandExists(ctx, tx, prev.targetID)
		if err != nil {
			return err
		}
		res.TargetID = prev.targetID
		switch {
		case !exists:
			res.Outcome, res.Reason = OutcomeDisputed, "target_deleted"
		case prev.value != r.name:
			res.Outcome, res.Reason = OutcomeDisputed, "source_name_changed"
		default:
			res.Outcome, res.Reason = OutcomeSkipped, "already_imported"
		}
		return nil
	}
	existing, err := brandByFold(ctx, tx, r.fold)
	if err != nil {
		return err
	}
	if existing != 0 {
		res.Outcome, res.Reason, res.TargetID = OutcomeMatched, "same_name_exists", existing
		return insertMap(ctx, tx, EntityBrands, r.key, existing, batchID, 0, r.name)
	}
	id, err := insertBrand(ctx, tx, r.name, !r.hidden)
	if err != nil {
		return err
	}
	res.Outcome, res.TargetID = OutcomeAdded, id
	return insertMap(ctx, tx, EntityBrands, r.key, id, batchID, batchID, r.name)
}

// RollbackBrands undoes one apply batch through its journal. A brand the
// import created is removed only if nothing uses it and nobody changed it since;
// otherwise it is kept and listed. Matches to existing brands are only unmapped.
func RollbackBrands(ctx context.Context, db *sql.DB, batchID int64, opt Options) (*Batch, error) {
	if opt.Apply && !opt.Enabled {
		return nil, ErrDisabled
	}
	mode := ModeRollbackDryRun
	if opt.Apply {
		mode = ModeRollback
	}
	b := &Batch{Source: SourceDIDAR, Entity: EntityBrands, Mode: mode, RollsBack: batchID}
	tx, err := db.BeginTx(ctx, nil)
	if err != nil {
		return nil, err
	}
	defer func() { _ = tx.Rollback() }()
	if err := lockEntity(ctx, tx, EntityBrands); err != nil {
		return nil, err
	}
	if err := checkApplyBatch(ctx, tx, batchID, EntityBrands); err != nil {
		return nil, err
	}
	if b.ID, b.StartedAt, err = startBatch(ctx, tx, b, batchID); err != nil {
		return nil, err
	}
	maps, err := mapsOfBatch(ctx, tx, EntityBrands, batchID)
	if err != nil {
		return nil, err
	}
	b.Counts.Read = len(maps)
	for _, m := range maps {
		res := Result{SourceID: m.sourceID, TargetID: m.targetID}
		if m.createdBy != batchID {
			res.Outcome, res.Reason = OutcomeUnmapped, "matched_existing_brand"
		} else {
			state, err := brandState(ctx, tx, m.targetID)
			if err != nil {
				return nil, err
			}
			switch {
			case !state.exists:
				res.Outcome, res.Reason = OutcomeUnmapped, "already_deleted"
			case state.products > 0:
				res.Outcome, res.Reason = OutcomeKept, fmt.Sprintf("linked_to_%d_cards", state.products)
			case state.version != 1 || state.name != m.value:
				res.Outcome, res.Reason = OutcomeKept, "changed_after_import"
			default:
				if err := deleteBrand(ctx, tx, m.targetID); err != nil {
					return nil, err
				}
				res.Outcome = OutcomeRemoved
			}
		}
		if res.Outcome != OutcomeKept {
			if err := deleteMap(ctx, tx, EntityBrands, m.sourceID); err != nil {
				return nil, err
			}
		}
		if err := writeResult(ctx, tx, b.ID, res); err != nil {
			return nil, err
		}
		b.Results = append(b.Results, res)
		b.Counts.add(res.Outcome)
	}
	if !opt.Apply {
		if err := tx.Rollback(); err != nil {
			return nil, err
		}
		return b, recordDryRun(ctx, db, b)
	}
	if err := finishBatch(ctx, tx, b); err != nil {
		return nil, err
	}
	if err := writeAudit(ctx, tx, "import.brands_rollback", b); err != nil {
		return nil, err
	}
	return b, tx.Commit()
}
