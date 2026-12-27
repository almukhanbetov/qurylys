package templates

import (
	"context"
	"database/sql"
	"errors"
	"fmt"

	"github.com/jackc/pgx/v5/pgtype"

	"github.com/qurylys/qurylys/backend/internal/database"
)

type Repository struct {
	db *sql.DB
}

func NewRepository(db *sql.DB) *Repository { return &Repository{db: db} }

// ForCategory returns the published template of an active leaf category; nil if
// there is none. found is false for an unknown or inactive category.
func (r *Repository) ForCategory(ctx context.Context, categoryID int64) (t *Template, found bool, err error) {
	c, err := forCategory(ctx, r.db, categoryID)
	return c.template, c.found, err
}

type categoryTemplate struct {
	found, leaf bool
	versionID   int64
	template    *Template
}

func forCategory(ctx context.Context, q database.Querier, categoryID int64) (c categoryTemplate, err error) {
	var version sql.NullInt64
	err = q.QueryRowContext(ctx, `
		SELECT v.id, NOT EXISTS (SELECT 1 FROM categories ch WHERE ch.parent_id = c.id) FROM categories c
		LEFT JOIN category_templates ct ON ct.category_id = c.id
			AND NOT EXISTS (SELECT 1 FROM categories ch WHERE ch.parent_id = c.id)
		LEFT JOIN attribute_template_versions v ON v.template_id = ct.template_id AND v.status = 'active'
		WHERE c.id = $1 AND c.is_active`, categoryID).Scan(&version, &c.leaf)
	if errors.Is(err, sql.ErrNoRows) {
		return c, nil
	}
	if err != nil {
		return c, fmt.Errorf("category template: %w", err)
	}
	c.found = true
	if version.Valid {
		t, err := Load(ctx, q, version.Int64)
		if err != nil {
			return c, err
		}
		c.versionID, c.template = version.Int64, &t
	}
	return c, nil
}

// Load reads one version by its id, an archived one as well: cards and requests
// keep the version they were filled in against.
func Load(ctx context.Context, q database.Querier, versionID int64) (Template, error) {
	t := Template{Attributes: []Field{}}
	if err := q.QueryRowContext(ctx, `
		SELECT t.code, v.version, t.name_kk, t.name_ru, v.units, v.packages, v.gtin_optional
		FROM attribute_template_versions v JOIN attribute_templates t ON t.id = v.template_id
		WHERE v.id = $1`, versionID).Scan(&t.Code, &t.Version, &t.NameKK, &t.NameRU, pgtype.NewMap().SQLScanner(&t.Units), pgtype.NewMap().SQLScanner(&t.Packages), &t.GTINOptional); err != nil {
		return t, fmt.Errorf("template version: %w", err)
	}
	options, err := loadOptions(ctx, q, `SELECT attribute_id FROM template_attributes WHERE version_id = $1`, versionID)
	if err != nil {
		return t, err
	}
	rows, err := q.QueryContext(ctx, `
		SELECT a.id, `+attributeColumns+`, ta.required, ta.filter, ta.searchable, ta.variant,
			COALESCE(s.code, ''), COALESCE(ta.show_if_options, '{}')
		FROM template_attributes ta
		JOIN attributes a ON a.id = ta.attribute_id
		LEFT JOIN attributes s ON s.id = ta.show_if_attribute_id
		WHERE ta.version_id = $1 ORDER BY ta.position`, versionID)
	if err != nil {
		return t, fmt.Errorf("template attributes: %w", err)
	}
	defer rows.Close()
	for rows.Next() {
		var id int64
		var f Field
		var c Condition
		if err := rows.Scan(append(append([]any{&id}, f.Attribute.dest()...),
			&f.Required, &f.Filter, &f.Searchable, &f.Variant, &c.Attribute, pgtype.NewMap().SQLScanner(&c.In))...); err != nil {
			return t, err
		}
		if c.Attribute != "" {
			f.ShowIf = &c
		}
		f.Options = options[id]
		t.Attributes = append(t.Attributes, f)
	}
	return t, rows.Err()
}

const attributeColumns = `a.code, a.value_type, a.name_kk, a.name_ru, COALESCE(a.unit_kk, ''), COALESCE(a.unit_ru, ''),
	COALESCE(trim_scale(a.min_value)::text, ''), COALESCE(trim_scale(a.max_value)::text, ''), COALESCE(a.unit_code, ''),
	COALESCE((SELECT u.quantity FROM measure_units u WHERE u.code = a.unit_code), ''), COALESCE(a.max_length, 0)`

func (a *Attribute) dest() []any {
	return []any{&a.Code, &a.Type, &a.NameKK, &a.NameRU, &a.UnitKK, &a.UnitRU, &a.Min, &a.Max, &a.UnitCode, &a.Quantity, &a.MaxLength}
}

// loadOptions returns the active options by attribute id; attrs is a fixed
// subquery of this package, never input.
func loadOptions(ctx context.Context, q database.Querier, attrs string, args ...any) (map[int64][]Option, error) {
	rows, err := q.QueryContext(ctx, `
		SELECT attribute_id, code, name_kk, name_ru FROM attribute_options
		WHERE is_active AND attribute_id IN (`+attrs+`) ORDER BY attribute_id, position, id`, args...)
	if err != nil {
		return nil, fmt.Errorf("attribute options: %w", err)
	}
	defer rows.Close()
	out := map[int64][]Option{}
	for rows.Next() {
		var id int64
		var o Option
		if err := rows.Scan(&id, &o.Code, &o.NameKK, &o.NameRU); err != nil {
			return nil, err
		}
		out[id] = append(out[id], o)
	}
	return out, rows.Err()
}
