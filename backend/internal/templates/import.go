package templates

import (
	"context"
	"database/sql"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"io/fs"
	"slices"
	"strings"

	"github.com/qurylys/qurylys/backend/internal/audit"
	"github.com/qurylys/qurylys/backend/internal/database"
)

type Options struct {
	Apply      bool // default: dry run
	AllowDraft bool // also load templates the customer has not approved (local stands only)
	// Only these template codes; empty: all. One batch of the plan at a time.
	Only []string
}

// Report says what the import changes. Nothing is ever deleted.
type Report struct {
	SHA256         string
	Added, Changed []string // attributes, options, templates and category links
	Unchanged      int      // attributes and templates
	Skipped        []string // drafts waiting for the customer
	Conflicts      []string // edited in the interface: left as they are
	Missing        []string // in the database, not in the files: left as they are
	Problems       []string // any of them stops the whole import
	Applied        bool
}

func (r *Report) Write(w io.Writer) {
	fmt.Fprintf(w, "templates: sha256 %s\n", r.SHA256)
	for _, g := range []struct {
		name  string
		items []string
	}{{"added", r.Added}, {"changed", r.Changed}, {"skipped (not approved)", r.Skipped},
		{"conflicts (edited in the interface, kept)", r.Conflicts}, {"missing in the files (kept)", r.Missing}, {"PROBLEMS", r.Problems}} {
		fmt.Fprintf(w, "%s: %d\n", g.name, len(g.items))
		for _, i := range g.items {
			fmt.Fprintf(w, "  %s\n", i)
		}
	}
	fmt.Fprintf(w, "unchanged: %d\n", r.Unchanged)
	if r.Applied {
		fmt.Fprintln(w, "applied")
	} else {
		fmt.Fprintln(w, "nothing written")
	}
}

var errProblems = errors.New("the templates have problems, nothing was written")

// errDryRun rolls a finished comparison back.
var errDryRun = errors.New("dry run")

// Import brings the dictionary and the templates of the files into the
// database in one transaction. A dry run does the same work, constraints and
// triggers included, and rolls it back, so its report is what Apply would do.
//
// Categories are looked up by slug, never created or changed. A changed template
// becomes a new published version, the previous one is archived.
func Import(ctx context.Context, db *sql.DB, fsys fs.FS, opt Options) (*Report, error) {
	set, problems, err := Parse(fsys)
	if err != nil {
		return nil, err
	}
	rep := &Report{SHA256: set.SHA256, Problems: problems}
	if len(problems) > 0 {
		return rep, errProblems
	}
	err = database.WithTx(ctx, db, func(tx *sql.Tx) error {
		im := &importer{tx: tx, set: set, rep: rep, attrs: map[string]storedAttribute{}}
		if err := im.run(ctx, opt); err != nil {
			return err
		}
		switch {
		case len(rep.Problems) > 0:
			return errProblems
		case !opt.Apply:
			return errDryRun
		case len(rep.Added)+len(rep.Changed) == 0:
			return nil // a repeated import writes nothing, not even to the journal
		}
		return audit.Write(ctx, tx, audit.Event{Action: "catalog.templates_imported", Details: map[string]any{
			"sha256": rep.SHA256, "added": len(rep.Added), "changed": len(rep.Changed), "templates": im.published,
		}})
	})
	if errors.Is(err, errDryRun) {
		return rep, nil
	}
	rep.Applied = err == nil && len(rep.Added)+len(rep.Changed) > 0
	return rep, err
}

type storedAttribute struct {
	Attribute
	id      int64
	managed string
}

type importer struct {
	tx        *sql.Tx
	set       *Set
	rep       *Report
	attrs     map[string]storedAttribute
	published []string // "cement v2"
}

func (im *importer) problem(format string, args ...any) {
	im.rep.Problems = append(im.rep.Problems, fmt.Sprintf(format, args...))
}

func (im *importer) added(format string, args ...any) {
	im.rep.Added = append(im.rep.Added, fmt.Sprintf(format, args...))
}

func (im *importer) changed(format string, args ...any) {
	im.rep.Changed = append(im.rep.Changed, fmt.Sprintf(format, args...))
}

func (im *importer) run(ctx context.Context, opt Options) error {
	// One import at a time.
	if _, err := im.tx.ExecContext(ctx, `SELECT pg_advisory_xact_lock(73400023)`); err != nil {
		return err
	}
	if err := im.loadAttributes(ctx); err != nil {
		return err
	}
	var todo []fileTemplate
	needed := map[string]bool{}
	for _, code := range opt.Only {
		if !slices.ContainsFunc(im.set.templates, func(t fileTemplate) bool { return t.Code == code }) {
			im.problem("template %s is not in the files", code)
		}
	}
	for _, t := range im.set.templates {
		if len(opt.Only) > 0 && !slices.Contains(opt.Only, t.Code) {
			continue
		}
		if t.Status != StatusApproved && !opt.AllowDraft {
			im.rep.Skipped = append(im.rep.Skipped, "template "+t.Code)
			continue
		}
		todo = append(todo, t)
		for _, f := range t.Attributes {
			needed[f.Attribute] = true
		}
	}
	for _, a := range im.set.attributes {
		if !needed[a.Code] {
			continue
		}
		if err := im.attribute(ctx, a); err != nil {
			return fmt.Errorf("attribute %s: %w", a.Code, err)
		}
	}
	if len(im.rep.Problems) > 0 {
		return nil // the templates need the attributes
	}
	for _, t := range todo {
		if err := im.template(ctx, t); err != nil {
			return fmt.Errorf("template %s: %w", t.Code, err)
		}
	}
	return im.missing(ctx)
}

func (im *importer) loadAttributes(ctx context.Context) error {
	options, err := loadOptions(ctx, im.tx, `SELECT id FROM attributes`)
	if err != nil {
		return err
	}
	rows, err := im.tx.QueryContext(ctx, `SELECT a.id, a.managed, `+attributeColumns+` FROM attributes a ORDER BY a.code FOR UPDATE`)
	if err != nil {
		return err
	}
	defer rows.Close()
	for rows.Next() {
		var s storedAttribute
		if err := rows.Scan(append([]any{&s.id, &s.managed}, s.dest()...)...); err != nil {
			return err
		}
		s.Options = options[s.id]
		im.attrs[s.Code] = s
	}
	return rows.Err()
}

func (im *importer) attribute(ctx context.Context, a Attribute) error {
	old, exists := im.attrs[a.Code]
	if !exists {
		var id int64
		if err := im.tx.QueryRowContext(ctx, `
			INSERT INTO attributes (code, value_type, name_kk, name_ru, unit_kk, unit_ru, min_value, max_value, managed, unit_code, max_length)
			VALUES ($1, $2, $3, $4, NULLIF($5, ''), NULLIF($6, ''), NULLIF($7, '')::numeric, NULLIF($8, '')::numeric, 'import', NULLIF($9, ''), NULLIF($10, 0))
			RETURNING id`, a.Code, a.Type, a.NameKK, a.NameRU, a.UnitKK, a.UnitRU, a.Min, a.Max, a.UnitCode, a.MaxLength).Scan(&id); err != nil {
			return err
		}
		im.attrs[a.Code] = storedAttribute{Attribute: a, id: id, managed: "import"}
		im.added("attribute %s", a.Code)
		return im.options(ctx, id, a.Options)
	}
	// Options only in the database are kept and reported, they are not a change.
	kept := old.Attribute
	kept.Options = nil
	for _, o := range old.Options {
		if slices.ContainsFunc(a.Options, func(n Option) bool { return n.Code == o.Code }) {
			kept.Options = append(kept.Options, o)
		} else {
			im.rep.Missing = append(im.rep.Missing, "option "+a.Code+"."+o.Code)
		}
	}
	switch {
	case same(kept, a):
		im.rep.Unchanged++
		return nil
	case old.Type != a.Type || old.UnitRU != a.UnitRU || old.UnitCode != a.UnitCode || old.MaxLength != a.MaxLength:
		im.problem("attribute %s: the type, unit or length limit differs from the database; a different meaning needs a new code", a.Code)
		return nil
	case old.managed != "import":
		im.rep.Conflicts = append(im.rep.Conflicts, "attribute "+a.Code)
		return nil
	}
	if _, err := im.tx.ExecContext(ctx, `
		UPDATE attributes SET name_kk = $2, name_ru = $3, unit_kk = NULLIF($4, ''),
			min_value = NULLIF($5, '')::numeric, max_value = NULLIF($6, '')::numeric WHERE id = $1`,
		old.id, a.NameKK, a.NameRU, a.UnitKK, a.Min, a.Max); err != nil {
		return err
	}
	im.changed("attribute %s", a.Code)
	return im.options(ctx, old.id, a.Options)
}

func (im *importer) options(ctx context.Context, attributeID int64, options []Option) error {
	for i, o := range options {
		if _, err := im.tx.ExecContext(ctx, `
			INSERT INTO attribute_options (attribute_id, code, name_kk, name_ru, position) VALUES ($1, $2, $3, $4, $5)
			ON CONFLICT (attribute_id, code) DO UPDATE SET name_kk = EXCLUDED.name_kk, name_ru = EXCLUDED.name_ru, position = EXCLUDED.position`,
			attributeID, o.Code, o.NameKK, o.NameRU, i+1); err != nil {
			return err
		}
	}
	return nil
}

func (im *importer) template(ctx context.Context, t fileTemplate) error {
	categories := im.categories(ctx, t)
	if categories == nil || !im.basesFit(ctx, t, categories) {
		return nil
	}
	var id int64
	var nameKK, nameRU, managed string
	err := im.tx.QueryRowContext(ctx, `SELECT id, name_kk, name_ru, managed FROM attribute_templates WHERE code = $1 FOR UPDATE`, t.Code).
		Scan(&id, &nameKK, &nameRU, &managed)
	isNew := errors.Is(err, sql.ErrNoRows)
	if err != nil && !isNew {
		return err
	}
	var active, last sql.NullInt64
	if isNew {
		if err := im.tx.QueryRowContext(ctx, `INSERT INTO attribute_templates (code, name_kk, name_ru, managed) VALUES ($1, $2, $3, 'import') RETURNING id`,
			t.Code, t.NameKK, t.NameRU).Scan(&id); err != nil {
			return err
		}
	} else if err := im.tx.QueryRowContext(ctx, `
		SELECT max(id) FILTER (WHERE status = 'active'), max(version) FROM attribute_template_versions WHERE template_id = $1`, id).Scan(&active, &last); err != nil {
		return err
	}
	content := active.Valid
	if active.Valid {
		have, err := Load(ctx, im.tx, active.Int64)
		if err != nil {
			return err
		}
		content = same(contentOf(have), t.content())
	}
	renamed := !isNew && (nameKK != t.NameKK || nameRU != t.NameRU)
	if managed == "manual" {
		if renamed || !content {
			im.rep.Conflicts = append(im.rep.Conflicts, "template "+t.Code)
		} else {
			im.rep.Unchanged++
		}
		return nil // its versions and categories belong to the interface
	}
	if renamed {
		if _, err := im.tx.ExecContext(ctx, `UPDATE attribute_templates SET name_kk = $2, name_ru = $3 WHERE id = $1`, id, t.NameKK, t.NameRU); err != nil {
			return err
		}
		im.changed("template %s: names", t.Code)
	}
	if !content {
		version := int(last.Int64) + 1
		if err := im.publish(ctx, id, version, t); err != nil {
			return err
		}
		im.published = append(im.published, fmt.Sprintf("%s v%d", t.Code, version))
		if isNew {
			im.added("template %s, version %d", t.Code, version)
		} else {
			im.changed("template %s: version %d", t.Code, version)
		}
	} else if !renamed {
		im.rep.Unchanged++
	}
	return im.link(ctx, id, t.Code, categories)
}

type category struct {
	id   int64
	slug string
}

// categories finds the categories of a template; nil and a problem if one is
// unknown, inactive or not a leaf.
func (im *importer) categories(ctx context.Context, t fileTemplate) []category {
	var out []category
	for _, slug := range t.Categories {
		c := category{slug: slug}
		var active, leaf bool
		err := im.tx.QueryRowContext(ctx, `
			SELECT id, is_active, NOT EXISTS (SELECT 1 FROM categories ch WHERE ch.parent_id = c.id)
			FROM categories c WHERE slug = $1 FOR SHARE OF c`, slug).Scan(&c.id, &active, &leaf)
		switch {
		case errors.Is(err, sql.ErrNoRows):
			im.problem("template %s: category %s does not exist", t.Code, slug)
			return nil
		case err != nil:
			im.problem("template %s: category %s: %v", t.Code, slug, err)
			return nil
		case !active || !leaf:
			im.problem("template %s: category %s is inactive or has subcategories", t.Code, slug)
			return nil
		}
		out = append(out, c)
	}
	return out
}

// basesFit: a base set is included only by templates of categories under the
// category of the set.
func (im *importer) basesFit(ctx context.Context, t fileTemplate, categories []category) bool {
	ok := true
	for _, code := range t.Bases {
		for _, c := range categories {
			var under bool
			if err := im.tx.QueryRowContext(ctx, `
				WITH RECURSIVE up AS (
					SELECT parent_id FROM categories WHERE id = $1
					UNION ALL SELECT c.parent_id FROM categories c JOIN up ON c.id = up.parent_id)
				SELECT EXISTS (SELECT 1 FROM up JOIN categories c ON c.id = up.parent_id WHERE c.slug = $2)`,
				c.id, im.set.bases[code].Category).Scan(&under); err != nil || !under {
				im.problem("template %s: category %s is not under %s, the category of base set %s", t.Code, c.slug, im.set.bases[code].Category, code)
				ok = false
			}
		}
	}
	return ok
}

// publish writes a version as a draft, fills it in and swaps it with the active one.
func (im *importer) publish(ctx context.Context, templateID int64, version int, t fileTemplate) error {
	var id int64
	if err := im.tx.QueryRowContext(ctx, `
		INSERT INTO attribute_template_versions (template_id, version, units, packages, gtin_optional) VALUES ($1, $2, $3, $4, $5) RETURNING id`,
		templateID, version, t.Units, append([]string{}, t.Packages...), t.GTINOptional).Scan(&id); err != nil {
		return err
	}
	for i, f := range t.Attributes {
		var showIf sql.NullInt64
		var options []string // nil: NULL
		if f.ShowIf != nil {
			showIf = sql.NullInt64{Int64: im.attrs[f.ShowIf.Attribute].id, Valid: true}
			options = f.ShowIf.In
		}
		if _, err := im.tx.ExecContext(ctx, `
			INSERT INTO template_attributes (version_id, attribute_id, position, required, filter, searchable, variant, show_if_attribute_id, show_if_options)
			VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9)`,
			id, im.attrs[f.Attribute].id, i+1, f.Required, f.Filter, f.Searchable, f.Variant, showIf, options); err != nil {
			return err
		}
	}
	if _, err := im.tx.ExecContext(ctx, `UPDATE attribute_template_versions SET status = 'archived' WHERE template_id = $1 AND status = 'active'`, templateID); err != nil {
		return err
	}
	_, err := im.tx.ExecContext(ctx, `UPDATE attribute_template_versions SET status = 'active', published_at = now() WHERE id = $1`, id)
	return err
}

// link attaches the categories; a category linked to another template is left alone.
func (im *importer) link(ctx context.Context, templateID int64, code string, categories []category) error {
	for _, c := range categories {
		var other string
		var otherID int64
		err := im.tx.QueryRowContext(ctx, `
			SELECT t.id, t.code FROM category_templates ct JOIN attribute_templates t ON t.id = ct.template_id WHERE ct.category_id = $1`, c.id).Scan(&otherID, &other)
		switch {
		case errors.Is(err, sql.ErrNoRows):
			if _, err := im.tx.ExecContext(ctx, `INSERT INTO category_templates (category_id, template_id) VALUES ($1, $2)`, c.id, templateID); err != nil {
				return err
			}
			im.added("category %s → template %s", c.slug, code)
		case err != nil:
			return err
		case otherID != templateID:
			im.rep.Conflicts = append(im.rep.Conflicts, fmt.Sprintf("category %s has template %s, the files give %s", c.slug, other, code))
		}
	}
	return nil
}

// missing lists what an earlier import loaded and the files no longer have.
func (im *importer) missing(ctx context.Context) error {
	rows, err := im.tx.QueryContext(ctx, `
		SELECT 'attribute', code FROM attributes WHERE managed = 'import'
		UNION ALL SELECT 'template', code FROM attribute_templates WHERE managed = 'import' ORDER BY 1, 2`)
	if err != nil {
		return err
	}
	defer rows.Close()
	for rows.Next() {
		var kind, code string
		if err := rows.Scan(&kind, &code); err != nil {
			return err
		}
		_, known := im.set.attribute(code)
		if kind == "template" {
			known = slices.ContainsFunc(im.set.templates, func(t fileTemplate) bool { return t.Code == code })
		}
		if !known {
			im.rep.Missing = append(im.rep.Missing, kind+" "+code)
		}
	}
	return rows.Err()
}

// content is what makes a new version: units, packs, the GTIN rule, attributes,
// their order and use.
type content struct {
	Units        []string
	Packages     []string
	GTINOptional bool
	Fields       []contentField
}

type contentField struct {
	Code string
	Usage
}

func contentOf(t Template) content {
	c := content{Units: t.Units, Packages: append([]string{}, t.Packages...), GTINOptional: t.GTINOptional}
	for _, f := range t.Attributes {
		c.Fields = append(c.Fields, contentField{f.Code, f.Usage})
	}
	return c
}

func (t fileTemplate) content() content {
	c := content{Units: t.Units, Packages: append([]string{}, t.Packages...), GTINOptional: t.GTINOptional}
	for _, f := range t.Attributes {
		c.Fields = append(c.Fields, contentField{f.Attribute, f.Usage})
	}
	return c
}

func same(a, b any) bool {
	x, err1 := json.Marshal(a)
	y, err2 := json.Marshal(b)
	return err1 == nil && err2 == nil && strings.Compare(string(x), string(y)) == 0
}
