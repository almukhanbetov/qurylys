// Package references loads the official reference lists used by business
// registration: ОКЭД codes (oked_codes), tax regimes (tax_regimes) and the
// КАТО classifier of locations (kato_units). The lists are CSV files in
// deploy/references (docs/registration/company-registration.md, locations.md).
//
// Loading is a dry run unless Apply is set. It adds and updates rows, never
// deletes them: a code may be in use by companies. Codes that are absent from
// the file are listed and deactivated only with DeactivateMissing; a company
// keeps a deactivated code, new registrations cannot choose it.
package references

import (
	"bytes"
	"context"
	"crypto/sha256"
	"database/sql"
	"encoding/csv"
	"encoding/hex"
	"errors"
	"fmt"
	"io"
	"regexp"
	"slices"
	"strconv"
	"strings"
	"unicode/utf8"

	"github.com/qurylys/qurylys/backend/internal/audit"
	"github.com/qurylys/qurylys/backend/internal/database"
	"github.com/qurylys/qurylys/backend/internal/locations"
)

type Kind string

const (
	OKED       Kind = "oked"
	TaxRegimes Kind = "tax-regimes"
	KATO       Kind = "kato"
)

func ParseKind(s string) (Kind, error) {
	switch Kind(s) {
	case OKED, TaxRegimes, KATO:
		return Kind(s), nil
	}
	return "", fmt.Errorf("unknown list %q: use oked, tax-regimes or kato", s)
}

func (k Kind) table() string {
	switch k {
	case OKED:
		return "oked_codes"
	case KATO:
		return "kato_units"
	}
	return "tax_regimes"
}

func (k Kind) companyColumn() string {
	switch k {
	case OKED:
		return "oked"
	case KATO:
		return "kato_code"
	}
	return "tax_regime"
}

type Row struct {
	Line      int
	Code      string
	NameKK    string
	NameRU    string
	SortOrder int // tax regimes only
	Active    bool
	// КАТО only, worked out from the codes and names of the whole file.
	Parent     string
	Level      int
	Settlement bool
}

// Problem is a row that makes the whole file unusable.
type Problem struct {
	Line   int
	Reason string
}

// Skip is a row that is not a list entry, e.g. an ОКЭД section heading.
type Skip struct {
	Line   int
	Code   string
	Reason string
}

type Options struct {
	Apply             bool
	DeactivateMissing bool
	// AllowTest accepts rows marked as test data (names starting with ТЕСТ/TEST,
	// ОКЭД 99.99.x, regime codes starting with test). Only for local stands.
	AllowTest bool
}

type Change struct {
	Code   string
	Before string
	After  string
}

type Missing struct {
	Code      string
	Companies int // companies that have this code
}

type Report struct {
	Kind        Kind
	SHA256      string
	Rows        int
	Skipped     []Skip
	Problems    []Problem
	Added       []string
	Changed     []Change
	Unchanged   int
	Missing     []Missing // active in the database, absent from the file
	Deactivated int
	Applied     bool
}

var (
	okedRe     = regexp.MustCompile(`^[0-9]{2}\.[0-9]{2}\.[0-9]$`)
	okedDigits = regexp.MustCompile(`^[0-9]{5}$`)
	// Headings above a subclass: a section letter, the «0 Всего» total, and
	// divisions, groups and classes with or without dots (stat.gov.kz writes 01, 011, 0111).
	okedLevel   = regexp.MustCompile(`^([A-UА-Я]|[0-9]{1,4}|[0-9]{2}\.[0-9]|[0-9]{2}\.[0-9]{2})$`)
	regimeRe    = regexp.MustCompile(`^[a-z0-9_]{1,40}$`)
	katoRe      = regexp.MustCompile(`^[0-9]{9}$`)
	spaces      = regexp.MustCompile(`\s+`)
	errProblems = errors.New("the file has problems, nothing was loaded")
)

const maxName = 500

// Parse reads a UTF-8 CSV with a header row. Columns (any order, comma or semicolon):
//
//	oked:        code;name_kk;name_ru[;is_active]   (the stat.gov.kz CSV CODE,NAME_KZ,NAME_RU is accepted as is)
//	tax-regimes: code;name_kk;name_ru[;sort_order][;is_active]
//	kato:        code;name_kk;name_ru[;is_active]   (the stat.gov.kz table te,…,kaz_name,rus_name,… is accepted as is)
func Parse(kind Kind, r io.Reader) (rows []Row, skipped []Skip, problems []Problem, sum string, err error) {
	data, err := io.ReadAll(io.LimitReader(r, 32<<20))
	if err != nil {
		return nil, nil, nil, "", err
	}
	h := sha256.Sum256(data)
	sum = hex.EncodeToString(h[:])
	data = bytes.TrimPrefix(data, []byte("\xef\xbb\xbf"))
	if !utf8.Valid(data) {
		return nil, nil, nil, sum, errors.New("the file is not UTF-8: save it as «CSV UTF-8»")
	}
	first, _, _ := bytes.Cut(data, []byte("\n"))
	cr := csv.NewReader(bytes.NewReader(data))
	if bytes.Count(first, []byte(";")) > bytes.Count(first, []byte(",")) {
		cr.Comma = ';'
	}
	cr.FieldsPerRecord = -1
	records, err := cr.ReadAll()
	if err != nil {
		return nil, nil, nil, sum, fmt.Errorf("csv: %w", err)
	}
	if len(records) == 0 {
		return nil, nil, nil, sum, errors.New("the file is empty")
	}
	col := map[string]int{}
	for i, name := range records[0] {
		name = strings.ToLower(strings.TrimSpace(name))
		switch name { // the stat.gov.kz files spell them so (ОКЭД НК РК 03-2019, КАТО НК РК 11-2025)
		case "name_kz", "kaz_name":
			name = "name_kk"
		case "rus_name":
			name = "name_ru"
		case "te":
			name = "code"
		}
		col[name] = i
	}
	for _, need := range []string{"code", "name_kk", "name_ru"} {
		if _, ok := col[need]; !ok {
			return nil, nil, nil, sum, fmt.Errorf("the header must have columns code, name_kk, name_ru; %q is missing", need)
		}
	}
	if _, ok := col["sort_order"]; ok && kind == OKED {
		return nil, nil, nil, sum, errors.New("sort_order is only for tax-regimes")
	}
	field := func(rec []string, name string) string {
		if i, ok := col[name]; ok && i < len(rec) {
			return strings.TrimSpace(rec[i])
		}
		return ""
	}
	seen := map[string]int{}
	for n, rec := range records[1:] {
		line := n + 2
		if strings.TrimSpace(strings.Join(rec, "")) == "" {
			continue
		}
		bad := func(format string, a ...any) { problems = append(problems, Problem{line, fmt.Sprintf(format, a...)}) }
		code := field(rec, "code")
		row := Row{Line: line, Active: true,
			NameKK: spaces.ReplaceAllString(field(rec, "name_kk"), " "), NameRU: spaces.ReplaceAllString(field(rec, "name_ru"), " ")}
		switch kind {
		case OKED:
			code = strings.ReplaceAll(code, " ", "")
			if okedDigits.MatchString(code) {
				code = code[:2] + "." + code[2:4] + "." + code[4:]
			}
			if okedLevel.MatchString(code) {
				skipped = append(skipped, Skip{line, code, "section, division, group or class: only subclasses NN.NN.N are chosen"})
				continue
			}
			if !okedRe.MatchString(code) {
				bad("code %q: expected NN.NN.N, e.g. 46.73.2", code)
				continue
			}
		case KATO:
			if !katoRe.MatchString(code) {
				bad("code %q: expected 9 digits", code)
				continue
			}
		case TaxRegimes:
			code = strings.ToLower(code)
			if !regimeRe.MatchString(code) {
				bad("code %q: Latin letters, digits and _ only, up to 40", code)
				continue
			}
			if s := field(rec, "sort_order"); s != "" {
				v, err := strconv.Atoi(s)
				if err != nil {
					bad("sort_order %q is not a whole number", s)
					continue
				}
				row.SortOrder = v
			}
		}
		row.Code = code
		if s := strings.ToLower(field(rec, "is_active")); s != "" {
			switch s {
			case "true", "1", "yes", "да", "иә":
			case "false", "0", "no", "нет", "жоқ":
				row.Active = false
			default:
				bad("is_active %q: use true or false", s)
				continue
			}
		}
		if row.NameKK == "" || row.NameRU == "" {
			bad("code %s: name_kk and name_ru are required", code)
			continue
		}
		if utf8.RuneCountInString(row.NameKK) > maxName || utf8.RuneCountInString(row.NameRU) > maxName {
			bad("code %s: a name is longer than %d characters", code, maxName)
			continue
		}
		if prev, ok := seen[code]; ok {
			bad("code %s repeats line %d", code, prev)
			continue
		}
		seen[code] = line
		rows = append(rows, row)
	}
	if kind == KATO {
		problems = append(problems, katoTree(rows, seen)...)
	}
	return rows, skipped, problems, sum, nil
}

// katoTree gives every unit its level, its parent — the nearest unit of the
// file above it — and whether it is a settlement.
func katoTree(rows []Row, seen map[string]int) (problems []Problem) {
	for i := range rows {
		r := &rows[i]
		r.Level = locations.Level(r.Code)
		r.Settlement = locations.IsSettlement(r.Code, r.NameKK, r.NameRU)
		for _, a := range locations.Ancestors(r.Code) {
			if _, ok := seen[a]; ok {
				r.Parent = a
				break
			}
		}
		if r.Level > 1 && r.Parent == "" {
			problems = append(problems, Problem{r.Line, "code " + r.Code + ": no unit above it in the file"})
		}
	}
	return problems
}

// IsTest tells test rows from real ones; they never go to production.
func IsTest(kind Kind, r Row) bool {
	for _, n := range []string{r.NameKK, r.NameRU} {
		u := strings.ToUpper(n)
		if strings.HasPrefix(u, "ТЕСТ") || strings.HasPrefix(u, "TEST") {
			return true
		}
	}
	switch kind {
	case OKED:
		return strings.HasPrefix(r.Code, "99.99.")
	case KATO:
		return strings.HasPrefix(r.Code, "9") // regions are numbered up to 79
	}
	return strings.HasPrefix(r.Code, "test")
}

// Load parses the file and compares it with the database. With Apply and no
// problems it writes the changes and an audit event in one transaction.
func Load(ctx context.Context, db *sql.DB, kind Kind, r io.Reader, opt Options) (*Report, error) {
	rows, skipped, problems, sum, err := Parse(kind, r)
	if err != nil {
		return nil, err
	}
	rep := &Report{Kind: kind, SHA256: sum, Rows: len(rows), Skipped: skipped, Problems: problems}
	if !opt.AllowTest {
		for _, row := range rows {
			if IsTest(kind, row) {
				rep.Problems = append(rep.Problems, Problem{row.Line, "code " + row.Code + " looks like test data (ТЕСТ/TEST, 99.99.x, test…)"})
			}
		}
	}
	if len(rows) == 0 && len(rep.Problems) == 0 {
		rep.Problems = append(rep.Problems, Problem{0, "no entries to load"})
	}
	err = database.WithTx(ctx, db, func(tx *sql.Tx) error {
		if err := compare(ctx, tx, kind, rows, rep); err != nil {
			return err
		}
		if !opt.Apply || len(rep.Problems) > 0 {
			return nil
		}
		return apply(ctx, tx, kind, rows, rep, opt)
	})
	if err != nil {
		return rep, err
	}
	if opt.Apply && len(rep.Problems) > 0 {
		return rep, errProblems
	}
	return rep, nil
}

type stored struct {
	names  string
	active bool
}

func describe(kind Kind, r Row) string {
	s := r.NameKK + " | " + r.NameRU
	if kind == TaxRegimes {
		s += " | " + strconv.Itoa(r.SortOrder)
	}
	if kind == KATO {
		s += " | parent " + r.Parent
		if r.Settlement {
			s += " | settlement"
		}
	}
	if !r.Active {
		s += " | inactive"
	}
	return s
}

func compare(ctx context.Context, tx *sql.Tx, kind Kind, rows []Row, rep *Report) error {
	extra := "0, is_active, '', FALSE"
	switch kind {
	case TaxRegimes:
		extra = "sort_order, is_active, '', FALSE"
	case KATO:
		extra = "0, is_active, COALESCE(parent_code, ''), is_settlement"
	}
	q, err := tx.QueryContext(ctx, `SELECT code, name_kk, name_ru, `+extra+` FROM `+kind.table()+` ORDER BY code`)
	if err != nil {
		return err
	}
	defer q.Close()
	have := map[string]stored{}
	for q.Next() {
		var r Row
		if err := q.Scan(&r.Code, &r.NameKK, &r.NameRU, &r.SortOrder, &r.Active, &r.Parent, &r.Settlement); err != nil {
			return err
		}
		have[r.Code] = stored{describe(kind, r), r.Active}
	}
	if err := q.Err(); err != nil {
		return err
	}
	inFile := map[string]bool{}
	for _, r := range rows {
		inFile[r.Code] = true
		old, ok := have[r.Code]
		switch now := describe(kind, r); {
		case !ok:
			rep.Added = append(rep.Added, r.Code)
		case old.names != now:
			rep.Changed = append(rep.Changed, Change{r.Code, old.names, now})
		default:
			rep.Unchanged++
		}
	}
	codes := make([]string, 0, len(have))
	for code, s := range have {
		if s.active && !inFile[code] {
			codes = append(codes, code)
		}
	}
	slices.Sort(codes)
	for _, code := range codes {
		var n int
		if err := tx.QueryRowContext(ctx, `SELECT count(*) FROM companies WHERE `+kind.companyColumn()+` = $1`, code).Scan(&n); err != nil {
			return err
		}
		rep.Missing = append(rep.Missing, Missing{code, n})
	}
	return nil
}

func apply(ctx context.Context, tx *sql.Tx, kind Kind, rows []Row, rep *Report, opt Options) error {
	if kind == KATO {
		if err := applyKATO(ctx, tx, rows); err != nil {
			return err
		}
		rows = nil
	}
	for _, r := range rows {
		var err error
		if kind == OKED {
			_, err = tx.ExecContext(ctx, `
				INSERT INTO oked_codes (code, name_kk, name_ru, is_active) VALUES ($1, $2, $3, $4)
				ON CONFLICT (code) DO UPDATE SET name_kk = EXCLUDED.name_kk, name_ru = EXCLUDED.name_ru, is_active = EXCLUDED.is_active`,
				r.Code, r.NameKK, r.NameRU, r.Active)
		} else {
			_, err = tx.ExecContext(ctx, `
				INSERT INTO tax_regimes (code, name_kk, name_ru, sort_order, is_active) VALUES ($1, $2, $3, $4, $5)
				ON CONFLICT (code) DO UPDATE SET name_kk = EXCLUDED.name_kk, name_ru = EXCLUDED.name_ru,
					sort_order = EXCLUDED.sort_order, is_active = EXCLUDED.is_active`,
				r.Code, r.NameKK, r.NameRU, r.SortOrder, r.Active)
		}
		if err != nil {
			return fmt.Errorf("line %d: %w", r.Line, err)
		}
	}
	if opt.DeactivateMissing && len(rep.Missing) > 0 {
		codes := make([]string, len(rep.Missing))
		for i, m := range rep.Missing {
			codes[i] = m.Code
		}
		res, err := tx.ExecContext(ctx, `UPDATE `+kind.table()+` SET is_active = FALSE WHERE code = ANY($1)`, codes)
		if err != nil {
			return err
		}
		n, _ := res.RowsAffected()
		rep.Deactivated = int(n)
	}
	rep.Applied = true
	return audit.Write(ctx, tx, audit.Event{Action: "references.loaded", Details: map[string]any{
		"list": string(kind), "sha256": rep.SHA256, "rows": rep.Rows, "added": len(rep.Added),
		"changed": len(rep.Changed), "deactivated": rep.Deactivated,
	}})
}

// applyKATO writes the classifier in one statement: some 15 000 rows. The
// parent reference is checked at commit, so the order of rows does not matter.
func applyKATO(ctx context.Context, tx *sql.Tx, rows []Row) error {
	n := len(rows)
	codes, parents, kk, ru := make([]string, n), make([]string, n), make([]string, n), make([]string, n)
	levels, settlement, active := make([]int64, n), make([]bool, n), make([]bool, n)
	for i, r := range rows {
		codes[i], parents[i], kk[i], ru[i] = r.Code, r.Parent, r.NameKK, r.NameRU
		levels[i], settlement[i], active[i] = int64(r.Level), r.Settlement, r.Active
	}
	_, err := tx.ExecContext(ctx, `
		INSERT INTO kato_units (code, parent_code, level, is_settlement, name_kk, name_ru, is_active)
		SELECT c, NULLIF(p, ''), l, s, k, r, a
		FROM unnest($1::text[], $2::text[], $3::smallint[], $4::boolean[], $5::text[], $6::text[], $7::boolean[]) AS x(c, p, l, s, k, r, a)
		ON CONFLICT (code) DO UPDATE SET parent_code = EXCLUDED.parent_code, level = EXCLUDED.level,
			is_settlement = EXCLUDED.is_settlement, name_kk = EXCLUDED.name_kk, name_ru = EXCLUDED.name_ru, is_active = EXCLUDED.is_active`,
		codes, parents, levels, settlement, kk, ru, active)
	if err != nil {
		return fmt.Errorf("kato: %w", err)
	}
	return nil
}

// Write prints the report for a person.
func (rep *Report) Write(w io.Writer) {
	mode := "DRY RUN (nothing written; add -apply)"
	if rep.Applied {
		mode = "APPLIED"
	}
	fmt.Fprintf(w, "%s: %s\nfile sha256: %s\nentries: %d, added: %d, changed: %d, unchanged: %d, skipped: %d\n",
		rep.Kind, mode, rep.SHA256, rep.Rows, len(rep.Added), len(rep.Changed), rep.Unchanged, len(rep.Skipped))
	for _, p := range rep.Problems {
		fmt.Fprintf(w, "PROBLEM line %d: %s\n", p.Line, p.Reason)
	}
	for _, c := range rep.Changed {
		fmt.Fprintf(w, "changed %s:\n  was: %s\n  now: %s\n", c.Code, c.Before, c.After)
	}
	if n := len(rep.Skipped); n > 0 {
		fmt.Fprintf(w, "skipped %d heading rows (first: line %d, %s)\n", n, rep.Skipped[0].Line, rep.Skipped[0].Code)
	}
	for _, m := range rep.Missing {
		fmt.Fprintf(w, "not in the file, active in the database: %s (companies: %d)\n", m.Code, m.Companies)
	}
	if rep.Deactivated > 0 {
		fmt.Fprintf(w, "deactivated: %d\n", rep.Deactivated)
	} else if len(rep.Missing) > 0 {
		fmt.Fprintln(w, "missing codes stay active; add -deactivate-missing to hide them from new registrations")
	}
	if len(rep.Problems) > 0 {
		fmt.Fprintln(w, "nothing can be loaded until the problems are fixed")
	}
}
