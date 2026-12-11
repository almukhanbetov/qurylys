// Package legacyimport moves reference data from legacy systems into QURYLYS
// through a journal: every run is a batch, every input row gets an outcome, and
// old ids are mapped to new ones. The first import is DIDAR product brands.
//
// Rules for brands (docs/migration/didar.md):
//   - only the name is imported; the brands table has no other fields (A3);
//   - a source name equal to an existing brand after normalisation and case
//     folding is matched to it, never duplicated; similar names are not merged;
//   - a name that does not fit the brand rules is rejected with a reason;
//   - the same name twice in one input is disputed, not guessed;
//   - an already imported id is skipped; a changed source name is disputed;
//   - inactive source brands are skipped unless explicitly included; included
//     ones are created hidden (is_published = false, docs/migration/didar-brand-admin.md).
//
// Nothing is written without -apply, and applying or rolling back needs
// LEGACY_IMPORT_ENABLED=true (the switch that turns the module off).
package legacyimport

import "time"

const (
	SourceDIDAR  = "didar"
	EntityBrands = "brands"

	ModeDryRun         = "dry_run"
	ModeApply          = "apply"
	ModeRollbackDryRun = "rollback_dry_run"
	ModeRollback       = "rollback"

	OutcomeAdded    = "added"
	OutcomeMatched  = "matched"
	OutcomeSkipped  = "skipped"
	OutcomeRejected = "rejected"
	OutcomeDisputed = "disputed"
	OutcomeRemoved  = "removed"
	OutcomeUnmapped = "unmapped"
	OutcomeKept     = "kept"
)

// BrandRow is one input line: {"id": 12, "name": "Knauf", "is_active": true}.
type BrandRow struct {
	ID       *int64  `json:"id"`
	Name     *string `json:"name"`
	IsActive *bool   `json:"is_active"`
}

// Result is the outcome of one input row (or of one mapping on rollback).
type Result struct {
	SourceID string
	Outcome  string
	Reason   string
	TargetID int64
}

// Counts are the numbers reported for a batch. Updated is always zero for
// brands: an import never changes an existing brand.
type Counts struct {
	Read     int `json:"read"`
	Added    int `json:"added"`
	Updated  int `json:"updated"`
	Matched  int `json:"matched"`
	Skipped  int `json:"skipped"`
	Rejected int `json:"rejected"`
	Disputed int `json:"disputed"`
	Removed  int `json:"removed"`
	Unmapped int `json:"unmapped"`
	Kept     int `json:"kept"`
}

func (c *Counts) add(outcome string) {
	switch outcome {
	case OutcomeAdded:
		c.Added++
	case OutcomeMatched:
		c.Matched++
	case OutcomeSkipped:
		c.Skipped++
	case OutcomeRejected:
		c.Rejected++
	case OutcomeDisputed:
		c.Disputed++
	case OutcomeRemoved:
		c.Removed++
	case OutcomeUnmapped:
		c.Unmapped++
	case OutcomeKept:
		c.Kept++
	}
}

// Batch is the summary returned by every run.
type Batch struct {
	ID         int64
	Source     string
	Entity     string
	Mode       string
	InputSHA   string
	RollsBack  int64
	Counts     Counts
	Results    []Result
	StartedAt  time.Time
	FinishedAt time.Time
}
