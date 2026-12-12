package locations

import (
	"context"
	"database/sql"
	"errors"
	"regexp"

	"github.com/qurylys/qurylys/backend/internal/database"
)

type Repository struct{ db *sql.DB }

func NewRepository(db *sql.DB) *Repository { return &Repository{db: db} }

var codeRe = regexp.MustCompile(`^[0-9]{9}$`)

// hasSettlementsSQL: a settlement lies below unit u (at most two levels down).
const hasSettlementsSQL = `EXISTS (
	SELECT 1 FROM kato_units s LEFT JOIN kato_units m ON m.code = s.parent_code
	WHERE s.is_active AND s.is_settlement AND (s.parent_code = u.code OR m.parent_code = u.code))`

func scanUnits(rows *sql.Rows, err error) ([]Unit, error) {
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	out := []Unit{}
	for rows.Next() {
		var u Unit
		if err := rows.Scan(&u.Code, &u.NameKK, &u.NameRU, &u.IsSettlement, &u.HasSettlements, &u.WithinKK, &u.WithinRU); err != nil {
			return nil, err
		}
		out = append(out, u)
	}
	return out, rows.Err()
}

// Children lists the units directly below parent; "" lists the regions and
// cities of republican significance.
func (r *Repository) Children(ctx context.Context, parent string) ([]Unit, error) {
	return scanUnits(r.db.QueryContext(ctx, `
		SELECT u.code, u.name_kk, u.name_ru, u.is_settlement, NOT u.is_settlement AND `+hasSettlementsSQL+`, NULL, NULL
		FROM kato_units u
		WHERE u.is_active AND (CASE WHEN $1 = '' THEN u.parent_code IS NULL ELSE u.parent_code = $1 END)
		ORDER BY u.code`, parent))
}

// Settlements lists the settlements below a district or city administration,
// through its rural okrugs, with the okrug they belong to.
func (r *Repository) Settlements(ctx context.Context, under string) ([]Unit, error) {
	return scanUnits(r.db.QueryContext(ctx, `
		SELECT s.code, s.name_kk, s.name_ru, TRUE, FALSE,
			CASE WHEN m.code <> $1 THEN m.name_kk END, CASE WHEN m.code <> $1 THEN m.name_ru END
		FROM kato_units s JOIN kato_units m ON m.code = s.parent_code
		WHERE s.is_active AND s.is_settlement AND (m.code = $1 OR m.parent_code = $1)
		ORDER BY s.code`, under))
}

type unit struct {
	code, parent, nameRU string
	settlement, active   bool
	level                int
}

func get(ctx context.Context, q database.Querier, code string) (*unit, error) {
	if !codeRe.MatchString(code) {
		return nil, nil
	}
	u := unit{code: code}
	var parent sql.NullString
	err := q.QueryRowContext(ctx, `SELECT parent_code, name_ru, is_settlement, is_active, level FROM kato_units WHERE code = $1`, code).
		Scan(&parent, &u.nameRU, &u.settlement, &u.active, &u.level)
	if errors.Is(err, sql.ErrNoRows) {
		return nil, nil
	}
	u.parent = parent.String
	return &u, err
}

// Loaded tells whether the classifier has been loaded at all.
func Loaded(ctx context.Context, q database.Querier) (bool, error) {
	var ok bool
	err := q.QueryRowContext(ctx, `SELECT EXISTS (SELECT 1 FROM kato_units WHERE is_active)`).Scan(&ok)
	return ok, err
}

// Resolve checks that the codes exist, are active and belong to each other,
// and that the choice goes down as far as the classifier requires. keep is a
// code the company already has: it stays valid after a reload deactivates it.
func Resolve(ctx context.Context, q database.Querier, c Choice, keep string) (Resolved, error) {
	res := Resolved{Choice: c}
	usable := func(u *unit) bool { return u != nil && (u.active || u.code == keep) }
	region, err := get(ctx, q, c.Region)
	if err != nil {
		return res, err
	}
	if !usable(region) || region.level != 1 {
		return res, errRegion
	}
	if region.settlement { // Almaty, Astana, Shymkent: the city is chosen already.
		res.Code, res.City = region.code, PlaceName(region.nameRU)
		if c.Locality != "" {
			return res, errLocality
		}
		if c.District == "" {
			return res, nil
		}
		d, err := get(ctx, q, c.District)
		if err != nil {
			return res, err
		}
		if !usable(d) || d.parent != region.code {
			return res, errDistrict
		}
		res.Code = d.code
		return res, nil
	}
	d, err := get(ctx, q, c.District)
	if err != nil {
		return res, err
	}
	if !usable(d) || d.parent != region.code {
		return res, errDistrict
	}
	res.Code = d.code
	if d.settlement {
		res.City = PlaceName(d.nameRU)
		if c.Locality != "" {
			return res, errLocality
		}
		return res, nil
	}
	l, err := get(ctx, q, c.Locality)
	if err != nil {
		return res, err
	}
	if l == nil && c.Locality == "" {
		var need bool
		if err := q.QueryRowContext(ctx, `SELECT `+hasSettlementsSQL+` FROM kato_units u WHERE u.code = $1`, d.code).Scan(&need); err != nil {
			return res, err
		}
		if need {
			return res, errLocality
		}
		// A district without settlements in the classifier: the district is the place.
		res.City = d.nameRU
		return res, nil
	}
	if !usable(l) || !l.settlement {
		return res, errLocality
	}
	if l.parent != d.code {
		m, err := get(ctx, q, l.parent)
		if err != nil {
			return res, err
		}
		if m == nil || m.parent != d.code || m.settlement {
			return res, errLocality
		}
	}
	res.Code, res.City = l.code, PlaceName(l.nameRU)
	return res, nil
}

// Read turns a stored code back into the choice and the names on its way.
func Read(ctx context.Context, q database.Querier, code string) (*Path, error) {
	rows, err := q.QueryContext(ctx, `
		WITH RECURSIVE up AS (
			SELECT code, parent_code, name_kk, name_ru, is_settlement, level, 0 AS depth FROM kato_units WHERE code = $1
			UNION ALL
			SELECT k.code, k.parent_code, k.name_kk, k.name_ru, k.is_settlement, k.level, up.depth + 1
			FROM kato_units k JOIN up ON k.code = up.parent_code
		)
		SELECT code, name_kk, name_ru, is_settlement FROM up ORDER BY depth DESC`, code)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	var chain []Unit
	for rows.Next() {
		var u Unit
		if err := rows.Scan(&u.Code, &u.NameKK, &u.NameRU, &u.IsSettlement); err != nil {
			return nil, err
		}
		chain = append(chain, u)
	}
	if err := rows.Err(); err != nil || len(chain) == 0 {
		return nil, err
	}
	// Top down: region, then the unit below it, then the chosen settlement;
	// a rural okrug in between is not a choice of the form.
	p := &Path{Choice: Choice{Region: chain[0].Code}, Units: []Unit{chain[0]}}
	if len(chain) > 1 {
		p.District = chain[1].Code
		p.Units = append(p.Units, chain[1])
	}
	if last := chain[len(chain)-1]; len(chain) > 2 {
		p.Locality = last.Code
		p.Units = append(p.Units, last)
	}
	return p, nil
}
