package cards

// Drafts of new cards (migration 00029, docs/decisions/catalog-admin.md, CA10):
// a catalogue editor saves an unfinished card and any editor finishes it later.
// A draft is checked only for what it holds (lengths, known references); the
// rules of a card apply when it is published, in the transaction that creates
// the card and removes the draft.

import (
	"context"
	"database/sql"
	"encoding/json"
	"errors"
	"net/http"
	"slices"
	"time"

	"github.com/qurylys/qurylys/backend/internal/audit"
	"github.com/qurylys/qurylys/backend/internal/auth"
	"github.com/qurylys/qurylys/backend/internal/database"
	"github.com/qurylys/qurylys/backend/internal/details"
	"github.com/qurylys/qurylys/backend/internal/gtin"
	"github.com/qurylys/qurylys/backend/internal/httpx"
	"github.com/qurylys/qurylys/backend/internal/images"
	"github.com/qurylys/qurylys/backend/internal/products"
	"github.com/qurylys/qurylys/backend/internal/templates"
)

var errDraftStale = httpx.NewError(http.StatusConflict, "draft_conflict", "The draft has changed, reload it")

// maxDraftValues bounds the characteristics of a draft; a template has far fewer.
const maxDraftValues = 300

// DraftData is the form of a new card as the editor left it; any field may be empty.
type DraftData struct {
	CategoryID      int64            `json:"category_id"`
	NameKK          string           `json:"name_kk"`
	NameRU          string           `json:"name_ru"`
	DescriptionKK   string           `json:"description_kk"`
	DescriptionRU   string           `json:"description_ru"`
	BrandID         *int64           `json:"brand_id"`
	Unit            string           `json:"unit"`
	Characteristics templates.Values `json:"characteristics"`
	Details         details.Details  `json:"details"`
	GTIN            GTIN             `json:"gtin"`
	NoGTINReason    string           `json:"no_gtin_reason"`
}

type DraftItem struct {
	ID         int64     `json:"id"`
	Version    int       `json:"version"`
	Name       string    `json:"name"`
	CategoryID *int64    `json:"category_id"`
	CategoryKK *string   `json:"category_kk"`
	CategoryRU *string   `json:"category_ru"`
	Photos     int       `json:"photo_count"`
	UpdatedBy  string    `json:"updated_by"`
	UpdatedAt  time.Time `json:"updated_at"`
}

type Draft struct {
	DraftItem
	Data      DraftData  `json:"data"`
	ImageIDs  images.IDs `json:"image_ids"`
	CreatedBy string     `json:"created_by"`
	CreatedAt time.Time  `json:"created_at"`
}

// clean checks what a draft holds; required fields may still be empty.
func (d DraftData) clean() (DraftData, error) {
	var err error
	if d.CategoryID < 0 {
		return d, errCategory
	}
	if d.BrandID != nil && *d.BrandID < 1 {
		return d, errBrand
	}
	for _, x := range []struct {
		field string
		v     *string
		max   int
		multi bool
	}{
		{"name_kk", &d.NameKK, 200, false}, {"name_ru", &d.NameRU, 200, false},
		{"description_kk", &d.DescriptionKK, 2000, true}, {"description_ru", &d.DescriptionRU, 2000, true},
		{"no_gtin_reason", &d.NoGTINReason, 500, false}, {"gtin_source", &d.GTIN.Source, 500, false},
	} {
		if *x.v, err = text(x.field, *x.v, x.max, x.multi, false); err != nil {
			return d, err
		}
	}
	if d.Unit != "" && !slices.Contains(products.Units, d.Unit) {
		return d, httpx.Invalid("unit", "unknown unit")
	}
	if d.GTIN.GTIN, err = text("gtin", d.GTIN.GTIN, 32, false, false); err != nil {
		return d, err
	}
	if d.GTIN.SourceKind != "" && !slices.Contains(gtin.SourceKinds, d.GTIN.SourceKind) {
		return d, httpx.Invalid("gtin_source", "unknown source")
	}
	if len(d.Characteristics) > maxDraftValues {
		return d, httpx.Invalid("characteristics", "too many values")
	}
	if d.Characteristics, err = d.Characteristics.Trim(); err != nil {
		return d, err
	}
	if d.Details, err = d.Details.Clean(); err != nil {
		return d, err
	}
	return d, nil
}

// card is the draft as the fields of a new card, for the checks of newCard.
func (d DraftData) card(ids images.IDs) (Fields, GTIN, string) {
	det := d.Details
	return Fields{CategoryID: d.CategoryID, NameKK: d.NameKK, NameRU: d.NameRU, DescriptionKK: d.DescriptionKK,
		DescriptionRU: d.DescriptionRU, BrandID: d.BrandID, Unit: d.Unit, Characteristics: d.Characteristics,
		Details: &det, ImageIDs: ids}, d.GTIN, d.NoGTINReason
}

// name of the draft in lists: the Russian name, else the Kazakh one.
func (d DraftData) name() string {
	if d.NameRU != "" {
		return d.NameRU
	}
	return d.NameKK
}

func (s *Service) Drafts(ctx context.Context) ([]DraftItem, error) { return s.repo.drafts(ctx) }

func (s *Service) Draft(ctx context.Context, id int64) (*Draft, error) { return s.repo.draft(ctx, id) }

// SaveDraft creates a draft (id 0) or replaces the one of this version.
func (s *Service) SaveDraft(ctx context.Context, p auth.Principal, id int64, version int, d DraftData, ids images.IDs) (int64, int, error) {
	d, err := d.clean()
	if err != nil {
		return 0, 0, err
	}
	if err := s.hit(ctx, p); err != nil {
		return 0, 0, err
	}
	return s.repo.saveDraft(ctx, p, id, version, d, ids)
}

func (s *Service) DeleteDraft(ctx context.Context, p auth.Principal, id int64, version int) error {
	if err := s.hit(ctx, p); err != nil {
		return err
	}
	return s.repo.deleteDraft(ctx, p, id, version)
}

// PublishDraft creates the card with every check of a new card and removes the draft.
func (s *Service) PublishDraft(ctx context.Context, p auth.Principal, id int64, version int) (int64, error) {
	d, err := s.repo.draft(ctx, id)
	if err != nil {
		return 0, err
	}
	if d.Version != version {
		return 0, errDraftStale
	}
	n, err := newCard(d.Data.card(d.ImageIDs))
	if err != nil {
		return 0, err
	}
	if err := s.hit(ctx, p); err != nil {
		return 0, err
	}
	return s.repo.publishDraft(ctx, p, id, version, n)
}

const (
	draftColumns = `SELECT d.id, d.version, d.name, d.category_id, c.name_kk, c.name_ru,
		(SELECT count(*) FROM product_draft_images i WHERE i.draft_id = d.id), u.full_name, d.updated_at`
	draftFrom = ` FROM product_drafts d LEFT JOIN categories c ON c.id = d.category_id JOIN users u ON u.id = d.updated_by`
)

func scanDraftItem(row interface{ Scan(...any) error }, it *DraftItem, extra ...any) error {
	return row.Scan(append([]any{&it.ID, &it.Version, &it.Name, &it.CategoryID, &it.CategoryKK, &it.CategoryRU,
		&it.Photos, &it.UpdatedBy, &it.UpdatedAt}, extra...)...)
}

func (r *Repository) drafts(ctx context.Context) ([]DraftItem, error) {
	rows, err := r.db.QueryContext(ctx, draftColumns+draftFrom+` ORDER BY d.updated_at DESC, d.id DESC LIMIT 200`)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	out := []DraftItem{}
	for rows.Next() {
		var it DraftItem
		if err := scanDraftItem(rows, &it); err != nil {
			return nil, err
		}
		out = append(out, it)
	}
	return out, rows.Err()
}

func (r *Repository) draft(ctx context.Context, id int64) (*Draft, error) {
	var d Draft
	var data, ids string
	err := scanDraftItem(r.db.QueryRowContext(ctx, draftColumns+`, d.data::text, `+images.OfDraft.SQL("d.id")+`, cu.full_name, d.created_at`+
		draftFrom+` JOIN users cu ON cu.id = d.created_by WHERE d.id = $1`, id), &d.DraftItem, &data, &ids, &d.CreatedBy, &d.CreatedAt)
	if errors.Is(err, sql.ErrNoRows) {
		return nil, errNotFound
	}
	if err != nil {
		return nil, err
	}
	if err := json.Unmarshal([]byte(data), &d.Data); err != nil {
		return nil, err
	}
	if err := json.Unmarshal([]byte(ids), &d.ImageIDs); err != nil {
		return nil, err
	}
	return &d, nil
}

func draftEvent(ctx context.Context, tx *sql.Tx, p auth.Principal, action string, id int64) error {
	return audit.Write(ctx, tx, audit.Event{ActorID: p.UserID, Action: "catalog." + action, Details: map[string]any{"draft_id": id}})
}

func (r *Repository) saveDraft(ctx context.Context, p auth.Principal, id int64, version int, d DraftData, ids images.IDs) (int64, int, error) {
	data, err := json.Marshal(d)
	if err != nil {
		return 0, 0, err
	}
	if len(data) > 60000 { // below product_drafts_data_object, whose text form is longer
		return 0, 0, httpx.Invalid("draft", "too large")
	}
	var category *int64
	if d.CategoryID > 0 {
		category = &d.CategoryID
	}
	err = database.WithTx(ctx, r.db, func(tx *sql.Tx) error {
		if err := editor(ctx, tx, p); err != nil {
			return err
		}
		var okCategory, okBrand bool
		if err := tx.QueryRowContext(ctx, `
			SELECT $1::bigint IS NULL OR EXISTS (SELECT 1 FROM categories WHERE id = $1 AND is_active),
				$2::bigint IS NULL OR EXISTS (SELECT 1 FROM brands WHERE id = $2)`, category, d.BrandID).Scan(&okCategory, &okBrand); err != nil {
			return err
		}
		if !okCategory {
			return errCategory
		}
		if !okBrand {
			return errBrand
		}
		action := "draft_saved"
		if id == 0 {
			action = "draft_created"
			err = tx.QueryRowContext(ctx, `
				INSERT INTO product_drafts (data, category_id, name, created_by, updated_by) VALUES ($1::jsonb, $2, $3, $4, $4)
				RETURNING id, version`, string(data), category, d.name(), p.UserID).Scan(&id, &version)
		} else {
			err = tx.QueryRowContext(ctx, `
				UPDATE product_drafts SET data = $3::jsonb, category_id = $4, name = $5, updated_by = $6,
					updated_at = now(), version = version + 1
				WHERE id = $1 AND version = $2 RETURNING version`, id, version, string(data), category, d.name(), p.UserID).Scan(&version)
			if errors.Is(err, sql.ErrNoRows) {
				err = r.draftMissing(ctx, tx, id)
			}
		}
		if err != nil {
			return err
		}
		if err := images.OfDraft.Set(ctx, tx, p.UserID, id, ids); err != nil {
			return err
		}
		return draftEvent(ctx, tx, p, action, id)
	})
	return id, version, err
}

// draftMissing says why a draft of a version was not found: gone or changed.
func (r *Repository) draftMissing(ctx context.Context, tx *sql.Tx, id int64) error {
	var exists bool
	if err := tx.QueryRowContext(ctx, `SELECT EXISTS (SELECT 1 FROM product_drafts WHERE id = $1)`, id).Scan(&exists); err != nil {
		return err
	}
	if exists {
		return errDraftStale
	}
	return errNotFound
}

func (r *Repository) deleteDraft(ctx context.Context, p auth.Principal, id int64, version int) error {
	return database.WithTx(ctx, r.db, func(tx *sql.Tx) error {
		if err := editor(ctx, tx, p); err != nil {
			return err
		}
		res, err := tx.ExecContext(ctx, `DELETE FROM product_drafts WHERE id = $1 AND version = $2`, id, version)
		if err != nil {
			return err
		}
		if n, _ := res.RowsAffected(); n == 0 {
			return r.draftMissing(ctx, tx, id)
		}
		return draftEvent(ctx, tx, p, "draft_deleted", id)
	})
}

func (r *Repository) publishDraft(ctx context.Context, p auth.Principal, id int64, version int, n card) (product int64, err error) {
	err = database.WithTx(ctx, r.db, func(tx *sql.Tx) error {
		if err := editor(ctx, tx, p); err != nil {
			return err
		}
		var locked int
		err := tx.QueryRowContext(ctx, `SELECT version FROM product_drafts WHERE id = $1 FOR UPDATE`, id).Scan(&locked)
		if errors.Is(err, sql.ErrNoRows) {
			return errNotFound
		}
		if err != nil {
			return err
		}
		if locked != version {
			return errDraftStale
		}
		if product, err = insert(ctx, tx, p, n, id); err != nil {
			return err
		}
		// The links of the draft go with it; its photos now belong to the card.
		_, err = tx.ExecContext(ctx, `DELETE FROM product_drafts WHERE id = $1`, id)
		return err
	})
	return product, err
}
