package brands

import (
	"context"
	"crypto/sha256"
	"database/sql"
	"encoding/hex"
	"encoding/json"
	"errors"
	"slices"
	"strconv"
	"strings"

	"github.com/qurylys/qurylys/backend/internal/audit"
	"github.com/qurylys/qurylys/backend/internal/auth"
	"github.com/qurylys/qurylys/backend/internal/database"
	"github.com/qurylys/qurylys/backend/internal/httpx"
	"github.com/qurylys/qurylys/backend/internal/products"
)

type Repository struct{ db *sql.DB }

func NewRepository(db *sql.DB) *Repository { return &Repository{db: db} }

func like(q string) string {
	return "%" + strings.NewReplacer(`\`, `\\`, `%`, `\%`, `_`, `\_`).Replace(q) + "%"
}

// NormalizeSQL is the SQL form of Normalize (trim, single spaces) for a text $n.
func normalizeSQL(ph string) string { return `regexp_replace(btrim(` + ph + `), '\s+', ' ', 'g')` }

// manager re-checks the permission inside the transaction.
func manager(ctx context.Context, tx *sql.Tx, p auth.Principal) error {
	ok, err := auth.HasPermission(ctx, tx, p.UserID, auth.PermCatalogBrands)
	if err != nil {
		return err
	}
	if !ok {
		return errForbidden
	}
	return nil
}

// brandColumns are read by list and get; scanBrand matches them.
const brandColumns = `b.id, b.name, (SELECT count(*) FROM products p WHERE p.brand_id = b.id), b.version,
	b.category_id, COALESCE(c.name_kk, ''), COALESCE(c.name_ru, ''), b.country, b.official_distributor,
	to_jsonb(b.aliases), to_jsonb(b.certificates), b.is_published, l.content_type, l.size, l.sha256`

const brandFrom = ` FROM brands b LEFT JOIN categories c ON c.id = b.category_id LEFT JOIN brand_logos l ON l.brand_id = b.id`

type scanner interface{ Scan(...any) error }

func scanBrand(row scanner) (Brand, error) {
	var b Brand
	var ct, sha sql.NullString
	var size sql.NullInt64
	var aliases, certs []byte
	err := row.Scan(&b.ID, &b.Name, &b.Products, &b.Version, &b.CategoryID, &b.CategoryKK, &b.CategoryRU,
		&b.Country, &b.Distributor, &aliases, &certs, &b.Published, &ct, &size, &sha)
	if err != nil {
		return b, err
	}
	if err := json.Unmarshal(aliases, &b.Aliases); err != nil {
		return b, err
	}
	if err := json.Unmarshal(certs, &b.Certificates); err != nil {
		return b, err
	}
	if ct.Valid {
		b.Logo = &Logo{ContentType: ct.String, Size: int(size.Int64), SHA256: sha.String}
	}
	return b, err
}

func (r *Repository) list(ctx context.Context, q string, page int) (Page, error) {
	out := Page{Items: []Brand{}, Page: page}
	where := ` WHERE ($1 = '' OR b.name ILIKE $2 OR EXISTS (SELECT 1 FROM unnest(b.aliases) a WHERE a ILIKE $2))`
	if err := r.db.QueryRowContext(ctx, `SELECT count(*) FROM brands b`+where, q, like(q)).Scan(&out.Total); err != nil {
		return out, err
	}
	out.TotalPages = (out.Total + pageSize - 1) / pageSize
	rows, err := r.db.QueryContext(ctx, `SELECT `+brandColumns+brandFrom+where+`
		ORDER BY lower(b.name), b.id LIMIT `+strconv.Itoa(pageSize)+` OFFSET $3`, q, like(q), (page-1)*pageSize)
	if err != nil {
		return out, err
	}
	defer rows.Close()
	for rows.Next() {
		b, err := scanBrand(rows)
		if err != nil {
			return out, err
		}
		out.Items = append(out.Items, b)
	}
	return out, rows.Err()
}

func (r *Repository) get(ctx context.Context, id int64) (*Brand, error) {
	b, err := scanBrand(r.db.QueryRowContext(ctx, `SELECT `+brandColumns+brandFrom+` WHERE b.id = $1`, id))
	if errors.Is(err, sql.ErrNoRows) {
		return nil, errNotFound
	}
	return &b, err
}

// categoryExists keeps a deleted or unknown category out of the brand.
func categoryExists(ctx context.Context, tx *sql.Tx, id *int64) error {
	if id == nil {
		return nil
	}
	var ok bool
	if err := tx.QueryRowContext(ctx, `SELECT EXISTS (SELECT 1 FROM categories WHERE id = $1)`, *id).Scan(&ok); err != nil {
		return err
	}
	if !ok {
		return httpx.Invalid("category_id", "unknown category")
	}
	return nil
}

func (r *Repository) create(ctx context.Context, p auth.Principal, name string, d Details) (id int64, err error) {
	err = database.WithTx(ctx, r.db, func(tx *sql.Tx) error {
		if err := manager(ctx, tx, p); err != nil {
			return err
		}
		if err := categoryExists(ctx, tx, d.CategoryID); err != nil {
			return err
		}
		err := tx.QueryRowContext(ctx, `
			INSERT INTO brands (name, category_id, country, official_distributor, aliases, certificates, is_published)
			VALUES ($1, $2, $3, $4, `+textArray("$5")+`, `+textArray("$6")+`, $7) RETURNING id`,
			name, d.CategoryID, d.Country, d.Distributor, jsonList(d.Aliases), jsonList(d.Certificates), d.Published).Scan(&id)
		if database.UniqueViolation(err) == "brands_name_key" {
			return errExists
		}
		if err != nil {
			return err
		}
		return audit.Write(ctx, tx, audit.Event{ActorID: p.UserID, Action: "catalog.brand_created",
			Details: map[string]any{"brand_id": id, "name": name, "is_published": d.Published}})
	})
	return id, err
}

func lockBrand(ctx context.Context, tx *sql.Tx, id int64, version int) (name string, err error) {
	var v int
	err = tx.QueryRowContext(ctx, `SELECT name, version FROM brands WHERE id = $1 FOR UPDATE`, id).Scan(&name, &v)
	if errors.Is(err, sql.ErrNoRows) {
		return "", errNotFound
	}
	if err == nil && v != version {
		err = errStale
	}
	return name, err
}

// update applies the edit dialog. Renaming is cosmetic for linked cards
// (N3): the trigger copies the new name to them. Changed fields go to the
// audit log with old and new values; the logo bytes never do.
func (r *Repository) update(ctx context.Context, p auth.Principal, id int64, version int, u Update) (newVersion int, err error) {
	newVersion = version
	err = database.WithTx(ctx, r.db, func(tx *sql.Tx) error {
		if err := manager(ctx, tx, p); err != nil {
			return err
		}
		if _, err := lockBrand(ctx, tx, id, version); err != nil {
			return err
		}
		cur, err := scanBrand(tx.QueryRowContext(ctx, `SELECT `+brandColumns+brandFrom+` WHERE b.id = $1`, id))
		if err != nil {
			return err
		}
		next := cur
		if u.Name != nil {
			next.Name = *u.Name
		}
		if u.CategorySet {
			next.CategoryID = u.CategoryID
		}
		if u.Country != nil {
			next.Country = *u.Country
		}
		if u.Distributor != nil {
			next.Distributor = *u.Distributor
		}
		if u.Aliases != nil {
			next.Aliases = *u.Aliases
		}
		if u.Certificates != nil {
			next.Certificates = *u.Certificates
		}
		if u.Published != nil {
			next.Published = *u.Published
		}
		d, err := details(Details{CategoryID: next.CategoryID, Country: next.Country, Distributor: next.Distributor,
			Aliases: next.Aliases, Certificates: next.Certificates, Published: next.Published}, next.Name)
		if err != nil {
			return err
		}
		changes := map[string]any{}
		diff := func(field string, old, new any, same bool) {
			if !same {
				changes[field] = map[string]any{"old": old, "new": new}
			}
		}
		diff("name", cur.Name, next.Name, cur.Name == next.Name)
		diff("category_id", cur.CategoryID, d.CategoryID, equalID(cur.CategoryID, d.CategoryID))
		diff("country", cur.Country, d.Country, cur.Country == d.Country)
		diff("official_distributor", cur.Distributor, d.Distributor, cur.Distributor == d.Distributor)
		diff("aliases", cur.Aliases, d.Aliases, slices.Equal(cur.Aliases, d.Aliases))
		diff("certificates", cur.Certificates, d.Certificates, slices.Equal(cur.Certificates, d.Certificates))
		diff("is_published", cur.Published, d.Published, cur.Published == d.Published)
		if len(changes) == 0 {
			return nil // nothing changed: the version stays
		}
		if err := categoryExists(ctx, tx, d.CategoryID); err != nil {
			return err
		}
		err = tx.QueryRowContext(ctx, `
			UPDATE brands SET name = $2, category_id = $3, country = $4, official_distributor = $5,
				aliases = `+textArray("$6")+`, certificates = `+textArray("$7")+`, is_published = $8
			WHERE id = $1 RETURNING version`, id, next.Name, d.CategoryID, d.Country, d.Distributor, jsonList(d.Aliases), jsonList(d.Certificates), d.Published).Scan(&newVersion)
		if database.UniqueViolation(err) == "brands_name_key" {
			return errExists
		}
		if err != nil {
			return err
		}
		action := "catalog.brand_updated"
		if _, renamed := changes["name"]; renamed && len(changes) == 1 {
			action = "catalog.brand_renamed"
		}
		return audit.Write(ctx, tx, audit.Event{ActorID: p.UserID, Action: action,
			Details: map[string]any{"brand_id": id, "changes": changes}})
	})
	return newVersion, err
}

// Lists travel as JSON text: the driver needs no array support.
// The order of the items is kept explicitly.
func textArray(ph string) string {
	return `ARRAY(SELECT t.v FROM jsonb_array_elements_text(` + ph + `::jsonb) WITH ORDINALITY AS t(v, n) ORDER BY t.n)`
}

func jsonList(v []string) string {
	if v == nil {
		v = []string{}
	}
	b, _ := json.Marshal(v)
	return string(b)
}

func equalID(a, b *int64) bool { return (a == nil) == (b == nil) && (a == nil || *a == *b) }

// setLogo stores, replaces (data != nil) or removes (data == nil) the logo. The
// brand row records the new SHA-256, so its version changes like any edit and
// an import rollback sees the brand as changed after import.
func (r *Repository) setLogo(ctx context.Context, p auth.Principal, id int64, version int, contentType string, data []byte) (newVersion int, err error) {
	err = database.WithTx(ctx, r.db, func(tx *sql.Tx) error {
		if err := manager(ctx, tx, p); err != nil {
			return err
		}
		if _, err := lockBrand(ctx, tx, id, version); err != nil {
			return err
		}
		var old sql.NullString
		if err := tx.QueryRowContext(ctx, `SELECT logo_sha256 FROM brands WHERE id = $1`, id).Scan(&old); err != nil {
			return err
		}
		details := map[string]any{"brand_id": id, "old_sha256": old.String}
		action := "catalog.brand_logo_removed"
		var sha any
		if data == nil {
			if !old.Valid {
				return errNoLogo
			}
			if _, err := tx.ExecContext(ctx, `DELETE FROM brand_logos WHERE brand_id = $1`, id); err != nil {
				return err
			}
		} else {
			sum := sha256.Sum256(data)
			sha = hex.EncodeToString(sum[:])
			action = "catalog.brand_logo_set"
			details["sha256"], details["content_type"], details["size"] = sha, contentType, len(data)
			if _, err := tx.ExecContext(ctx, `
				INSERT INTO brand_logos (brand_id, content_type, size, sha256, data, uploaded_by)
				VALUES ($1, $2, $3, $4, $5, $6)
				ON CONFLICT (brand_id) DO UPDATE SET content_type = EXCLUDED.content_type, size = EXCLUDED.size,
					sha256 = EXCLUDED.sha256, data = EXCLUDED.data, uploaded_by = EXCLUDED.uploaded_by, uploaded_at = now()`,
				id, contentType, len(data), sha, data, p.UserID); err != nil {
				return err
			}
		}
		if err := tx.QueryRowContext(ctx, `UPDATE brands SET logo_sha256 = $2 WHERE id = $1 RETURNING version`, id, sha).
			Scan(&newVersion); err != nil {
			return err
		}
		return audit.Write(ctx, tx, audit.Event{ActorID: p.UserID, Action: action, Details: details})
	})
	return newVersion, err
}

type logoFile struct {
	ContentType string
	SHA256      string
	Data        []byte
}

func (r *Repository) logo(ctx context.Context, id int64) (*logoFile, error) {
	var f logoFile
	err := r.db.QueryRowContext(ctx, `SELECT content_type, sha256, data FROM brand_logos WHERE brand_id = $1`, id).
		Scan(&f.ContentType, &f.SHA256, &f.Data)
	if errors.Is(err, sql.ErrNoRows) {
		return nil, errNoLogo
	}
	return &f, err
}

func (r *Repository) remove(ctx context.Context, p auth.Principal, id int64, version int) error {
	return database.WithTx(ctx, r.db, func(tx *sql.Tx) error {
		if err := manager(ctx, tx, p); err != nil {
			return err
		}
		name, err := lockBrand(ctx, tx, id, version)
		if err != nil {
			return err
		}
		var used bool
		// Cards, card requests and company permissions refer to the brand.
		if err := tx.QueryRowContext(ctx, `SELECT EXISTS (SELECT 1 FROM products WHERE brand_id = $1)
			OR EXISTS (SELECT 1 FROM catalog_requests WHERE brand_id = $1)
			OR EXISTS (SELECT 1 FROM company_brands WHERE brand_id = $1)`, id).Scan(&used); err != nil {
			return err
		}
		if used {
			return errInUse
		}
		if _, err := tx.ExecContext(ctx, `DELETE FROM brands WHERE id = $1`, id); err != nil {
			return err
		}
		return audit.Write(ctx, tx, audit.Event{ActorID: p.UserID, Action: "catalog.brand_deleted",
			Details: map[string]any{"brand_id": id, "name": name}})
	})
}

// legacy lists brand texts of real cards without a brand. Demo cards are
// maintained by the seed and never linked.
func (r *Repository) legacy(ctx context.Context, q string) ([]LegacyText, error) {
	rows, err := r.db.QueryContext(ctx, `
		SELECT t.brand, t.n, b.id, b.name, (SELECT count(*) FROM products p WHERE p.brand_id = b.id), b.version
		FROM (
			SELECT brand, count(*) AS n FROM products
			WHERE brand_id IS NULL AND NOT is_demo AND btrim(COALESCE(brand, '')) <> '' AND ($1 = '' OR brand ILIKE $2)
			GROUP BY brand
		) t
		LEFT JOIN brands b ON lower(b.name) = lower(`+normalizeSQL("t.brand")+`)
		ORDER BY lower(t.brand), t.brand LIMIT 200`, q, like(q))
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	out := []LegacyText{}
	for rows.Next() {
		var t LegacyText
		var id, n, v sql.NullInt64
		var name sql.NullString
		if err := rows.Scan(&t.Text, &t.Products, &id, &name, &n, &v); err != nil {
			return nil, err
		}
		if id.Valid {
			t.Match = &BrandRef{ID: id.Int64, Name: name.String, Products: int(n.Int64), Version: int(v.Int64)}
		}
		out = append(out, t)
	}
	return out, rows.Err()
}

// link attaches every unlinked real card whose brand text is exactly text.
// The old text is kept in the catalogue journal of each card.
func (r *Repository) link(ctx context.Context, p auth.Principal, id int64, text string) (n int64, err error) {
	err = database.WithTx(ctx, r.db, func(tx *sql.Tx) error {
		if err := manager(ctx, tx, p); err != nil {
			return err
		}
		var name string
		err := tx.QueryRowContext(ctx, `SELECT name FROM brands WHERE id = $1 FOR SHARE`, id).Scan(&name)
		if errors.Is(err, sql.ErrNoRows) {
			return errNotFound
		}
		if err != nil {
			return err
		}
		res, err := tx.ExecContext(ctx, `
			WITH linked AS (
				UPDATE products SET brand_id = $1
				WHERE brand_id IS NULL AND NOT is_demo AND brand = $2
				RETURNING id
			)
			INSERT INTO catalog_events (product_id, actor_user_id, actor_name, action, comment, details)
			SELECT l.id, u.id, u.full_name, 'card_edited', '',
				jsonb_build_object('kind', 'brand_link', 'old', jsonb_build_object('brand', $2::text),
					'new', jsonb_build_object('brand', $4::text, 'brand_id', $1::bigint))
			FROM linked l, users u WHERE u.id = $3`, id, text, p.UserID, name)
		if err != nil {
			return err
		}
		if n, _ = res.RowsAffected(); n == 0 {
			return errNoCards
		}
		return audit.Write(ctx, tx, audit.Event{ActorID: p.UserID, Action: "catalog.brand_linked",
			Details: map[string]any{"brand_id": id, "text": text, "cards": n}})
	})
	return n, err
}

// publicFrom keeps only published brands (A9) with at least one publicly
// shown card (A8) and counts only such cards (products.PublicCardSQL).
const publicFrom = ` FROM brands b JOIN products p ON p.brand_id = b.id JOIN categories cat ON cat.id = p.category_id
	WHERE b.is_published AND ` + products.PublicCardSQL + ` `

const publicPageSize = 24

func (r *Repository) publicList(ctx context.Context, q string, page int) (PublicPage, error) {
	out := PublicPage{Items: []PublicBrand{}, Page: page, PageSize: publicPageSize}
	filter := `AND ($1 = '' OR b.name ILIKE $2)`
	if err := r.db.QueryRowContext(ctx, `SELECT count(DISTINCT b.id)`+publicFrom+filter, q, like(q)).Scan(&out.Total); err != nil {
		return out, err
	}
	out.TotalPages = (out.Total + publicPageSize - 1) / publicPageSize
	rows, err := r.db.QueryContext(ctx, `SELECT b.id, b.name, count(*)`+publicFrom+filter+`
		GROUP BY b.id ORDER BY lower(b.name), b.id LIMIT `+strconv.Itoa(publicPageSize)+` OFFSET $3`, q, like(q), (page-1)*publicPageSize)
	if err != nil {
		return out, err
	}
	defer rows.Close()
	for rows.Next() {
		var b PublicBrand
		if err := rows.Scan(&b.ID, &b.Name, &b.Products); err != nil {
			return out, err
		}
		out.Items = append(out.Items, b)
	}
	return out, rows.Err()
}

func (r *Repository) publicGet(ctx context.Context, id int64) (*PublicBrand, error) {
	var b PublicBrand
	err := r.db.QueryRowContext(ctx, `SELECT b.id, b.name, count(*)`+publicFrom+`AND b.id = $1 GROUP BY b.id`, id).Scan(&b.ID, &b.Name, &b.Products)
	if errors.Is(err, sql.ErrNoRows) {
		return nil, errPublicNotFound
	}
	return &b, err
}

// catalogList returns every published brand: with a logo first, then by name.
func (r *Repository) catalogList(ctx context.Context) ([]CatalogBrand, error) {
	rows, err := r.db.QueryContext(ctx, `
		SELECT b.id, b.name, left(b.logo_sha256, 16),
			(SELECT count(*) FROM products p JOIN categories cat ON cat.id = p.category_id
			 WHERE p.brand_id = b.id AND `+products.PublicCardSQL+`)
		FROM brands b WHERE b.is_published
		ORDER BY b.logo_sha256 IS NULL, lower(b.name), b.id`)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	out := []CatalogBrand{}
	for rows.Next() {
		var b CatalogBrand
		if err := rows.Scan(&b.ID, &b.Name, &b.Logo, &b.Products); err != nil {
			return nil, err
		}
		out = append(out, b)
	}
	return out, rows.Err()
}

// publicLogo is the logo of a published brand; a hidden brand has none.
func (r *Repository) publicLogo(ctx context.Context, id int64) (*logoFile, error) {
	var ok bool
	if err := r.db.QueryRowContext(ctx, `SELECT EXISTS (SELECT 1 FROM brands WHERE id = $1 AND is_published)`, id).Scan(&ok); err != nil {
		return nil, err
	}
	if !ok {
		return nil, errNoLogo
	}
	return r.logo(ctx, id)
}

// Company brand permissions (migration 00018). Callers check who may read or
// grant them: the reviewer (verification) or a member of the company (catalog).

// Search finds directory brands by name or alternative name for a reviewer.
func Search(ctx context.Context, q database.Querier, text string, limit int) ([]Option, error) {
	rows, err := q.QueryContext(ctx, `
		SELECT b.id, b.name, b.is_published FROM brands b
		WHERE $1 = '' OR b.name ILIKE $2 OR EXISTS (SELECT 1 FROM unnest(b.aliases) a WHERE a ILIKE $2)
		ORDER BY lower(b.name), b.id LIMIT $3`, text, like(text), limit)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	out := []Option{}
	for rows.Next() {
		var o Option
		if err := rows.Scan(&o.ID, &o.Name, &o.Published); err != nil {
			return nil, err
		}
		out = append(out, o)
	}
	return out, rows.Err()
}

// AllowedList returns the brands the company may choose, by name.
func AllowedList(ctx context.Context, q database.Querier, companyID int64) ([]Allowed, error) {
	rows, err := q.QueryContext(ctx, `
		SELECT b.id, b.name, b.is_published, cb.granted_at
		FROM company_brands cb JOIN brands b ON b.id = cb.brand_id
		WHERE cb.company_id = $1 ORDER BY lower(b.name), b.id`, companyID)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	out := []Allowed{}
	for rows.Next() {
		var a Allowed
		if err := rows.Scan(&a.ID, &a.Name, &a.Published, &a.GrantedAt); err != nil {
			return nil, err
		}
		out = append(out, a)
	}
	return out, rows.Err()
}

// AllowedByID returns the name of a brand the company may choose; ErrNotAllowed otherwise.
func AllowedByID(ctx context.Context, q database.Querier, companyID, brandID int64) (string, error) {
	var name string
	err := q.QueryRowContext(ctx, `
		SELECT b.name FROM company_brands cb JOIN brands b ON b.id = cb.brand_id
		WHERE cb.company_id = $1 AND cb.brand_id = $2`, companyID, brandID).Scan(&name)
	if errors.Is(err, sql.ErrNoRows) {
		return "", ErrNotAllowed
	}
	return name, err
}

// AllowedByName finds a permitted brand by its name, ignoring letter case and
// extra spaces: clients that send only the text (older apps) are checked too.
func AllowedByName(ctx context.Context, q database.Querier, companyID int64, text string) (id int64, name string, err error) {
	err = q.QueryRowContext(ctx, `
		SELECT b.id, b.name FROM company_brands cb JOIN brands b ON b.id = cb.brand_id
		WHERE cb.company_id = $1 AND lower(b.name) = lower(`+normalizeSQL("$2")+`)`, companyID, text).Scan(&id, &name)
	if errors.Is(err, sql.ErrNoRows) {
		return 0, "", ErrNotAllowed
	}
	return id, name, err
}

// Allow adds permissions for the brands and returns those that were added;
// brands already permitted stay as they are. Every id must be in the
// directory (ErrUnknown). The caller checks the actor and writes the audit
// event in the same transaction.
func Allow(ctx context.Context, tx *sql.Tx, companyID, actorID int64, ids []int64) ([]Option, error) {
	var known int
	if err := tx.QueryRowContext(ctx, `SELECT count(*) FROM brands WHERE id = ANY($1::bigint[])`, ids).Scan(&known); err != nil {
		return nil, err
	}
	if known != len(ids) {
		return nil, ErrUnknown
	}
	rows, err := tx.QueryContext(ctx, `
		WITH added AS (
			INSERT INTO company_brands (company_id, brand_id, granted_by)
			SELECT $1, unnest($2::bigint[]), $3
			ON CONFLICT (company_id, brand_id) DO NOTHING
			RETURNING brand_id)
		SELECT b.id, b.name, b.is_published FROM added JOIN brands b ON b.id = added.brand_id
		ORDER BY lower(b.name), b.id`, companyID, ids, actorID)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	out := []Option{}
	for rows.Next() {
		var o Option
		if err := rows.Scan(&o.ID, &o.Name, &o.Published); err != nil {
			return nil, err
		}
		out = append(out, o)
	}
	return out, rows.Err()
}
