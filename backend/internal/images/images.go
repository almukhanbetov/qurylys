// Package images stores photos of product cards and of suppliers' requests.
// A photo is uploaded first and linked when the form is saved; a photo of a
// public card is public, any other is seen by its uploader, by members of the
// company whose request has it and by holders of catalog.moderate.
package images

import (
	"context"
	"crypto/sha256"
	"database/sql"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"log/slog"
	"net/http"
	"slices"
	"time"

	"github.com/gin-gonic/gin"

	"github.com/qurylys/qurylys/backend/internal/auth"
	"github.com/qurylys/qurylys/backend/internal/httpx"
	"github.com/qurylys/qurylys/backend/internal/products"
	"github.com/qurylys/qurylys/backend/internal/ratelimit"
)

// Max photos of a card, as in the table constraints.
const Max = 5

var (
	errNotFound  = httpx.NewError(http.StatusNotFound, "not_found", "Not found")
	errForbidden = httpx.NewError(http.StatusForbidden, "forbidden", "Not allowed")
	errType      = httpx.NewError(http.StatusUnprocessableEntity, "image_type", "Only JPEG and PNG photos are accepted")
	errSize      = httpx.NewError(http.StatusRequestEntityTooLarge, "image_too_large", "The photo must be up to 10 MB and 40 megapixels")
	errBody      = httpx.NewError(http.StatusBadRequest, "invalid_body", "Expected one file")
	// ErrRequired: a new card needs at least one photo.
	ErrRequired = httpx.Invalid("images", "at least one photo is required")
)

// IDs are the photos in their order, the main one first. nil in an update: unchanged.
type IDs []int64

func (v *IDs) Scan(src any) error {
	switch s := src.(type) {
	case []byte:
		return json.Unmarshal(s, v)
	case string:
		return json.Unmarshal([]byte(s), v)
	}
	return fmt.Errorf("image ids: %T", src)
}

// Owner is what photos are linked to. Its SQL is built only from the two values below.
type Owner struct{ table, column string }

var (
	OfProduct = Owner{"product_image_links", "product_id"}
	OfRequest = Owner{"catalog_request_images", "request_id"}
	OfDraft   = Owner{"product_draft_images", "draft_id"} // drafts of the catalog admin (00029)
)

// SQL is the JSON list of photos of the row whose id is the expression id.
func (o Owner) SQL(id string) string {
	return `COALESCE((SELECT json_agg(l.image_id ORDER BY l.position) FROM ` + o.table + ` l WHERE l.` + o.column + ` = ` + id + `), '[]')::text`
}

// Set replaces the photos. A photo must be uploaded by the user or already be here.
func (o Owner) Set(ctx context.Context, tx *sql.Tx, userID, id int64, ids IDs) error {
	return o.SetFrom(ctx, tx, userID, id, ids, o, id)
}

// SetFrom is Set that also accepts the photos of another row: a published
// draft gives its card the photos any editor added to it.
func (o Owner) SetFrom(ctx context.Context, tx *sql.Tx, userID, id int64, ids IDs, from Owner, fromID int64) error {
	bad := httpx.Invalid("images", "unknown photo or too many of them")
	sorted := slices.Sorted(slices.Values(ids))
	if len(ids) > Max || len(slices.Compact(sorted)) != len(ids) {
		return bad
	}
	for _, image := range ids {
		var ok bool
		err := tx.QueryRowContext(ctx, `
			SELECT i.uploaded_by = $2 OR EXISTS (SELECT 1 FROM `+o.table+` l WHERE l.image_id = i.id AND l.`+o.column+` = $3)
				OR EXISTS (SELECT 1 FROM `+from.table+` l WHERE l.image_id = i.id AND l.`+from.column+` = $4)
			FROM product_images i WHERE i.id = $1 FOR KEY SHARE`, image, userID, id, fromID).Scan(&ok)
		if errors.Is(err, sql.ErrNoRows) || (err == nil && !ok) {
			return bad
		}
		if err != nil {
			return err
		}
	}
	if _, err := tx.ExecContext(ctx, `DELETE FROM `+o.table+` WHERE `+o.column+` = $1`, id); err != nil {
		return err
	}
	for i, image := range ids {
		if _, err := tx.ExecContext(ctx, `INSERT INTO `+o.table+` (`+o.column+`, image_id, position) VALUES ($1, $2, $3)`, id, image, i+1); err != nil {
			return fmt.Errorf("link photo: %w", err)
		}
	}
	return nil
}

// CopyToProduct gives the approved card the photos of its request.
func CopyToProduct(ctx context.Context, tx *sql.Tx, requestID, productID int64) error {
	_, err := tx.ExecContext(ctx, `
		INSERT INTO product_image_links (product_id, image_id, position)
		SELECT $2, image_id, position FROM catalog_request_images WHERE request_id = $1`, requestID, productID)
	return err
}

// ReplaceFromRequest makes the photos of an approved change request the
// photos of its card (K2A.3).
func ReplaceFromRequest(ctx context.Context, tx *sql.Tx, requestID, productID int64) error {
	if _, err := tx.ExecContext(ctx, `DELETE FROM product_image_links WHERE product_id = $1`, productID); err != nil {
		return err
	}
	return CopyToProduct(ctx, tx, requestID, productID)
}

// CopyToRequest starts a change request with the photos of its card; the
// supplier may then keep, reorder or replace them.
func CopyToRequest(ctx context.Context, tx *sql.Tx, productID, requestID int64) error {
	_, err := tx.ExecContext(ctx, `
		INSERT INTO catalog_request_images (request_id, image_id, position)
		SELECT $2, image_id, position FROM product_image_links WHERE product_id = $1`, productID, requestID)
	return err
}

type Handler struct {
	db    *sql.DB
	limit *ratelimit.Limiter
	log   *slog.Logger
	// slot: one photo is decoded at a time, a large one takes up to 160 MB.
	slot chan struct{}
}

func NewHandler(db *sql.DB, limit *ratelimit.Limiter, log *slog.Logger) *Handler {
	return &Handler{db: db, limit: limit, log: log, slot: make(chan struct{}, 1)}
}

func (h *Handler) Register(rg *gin.RouterGroup, requireUser, optionalUser gin.HandlerFunc) {
	rg.POST("/product-images", httpx.NoStore, requireUser, h.upload)
	rg.GET("/product-images/:id", optionalUser, h.get)
}

func readFile(c *gin.Context) ([]byte, error) {
	c.Request.Body = http.MaxBytesReader(c.Writer, c.Request.Body, MaxFileSize+64<<10)
	mr, err := c.Request.MultipartReader()
	if err != nil {
		return nil, errBody
	}
	part, err := mr.NextPart()
	if err != nil || part.FormName() != "file" {
		return nil, errBody
	}
	data, err := io.ReadAll(io.LimitReader(part, MaxFileSize+1))
	var tooLarge *http.MaxBytesError
	switch {
	case errors.As(err, &tooLarge) || len(data) > MaxFileSize:
		return nil, errSize
	case err != nil || len(data) == 0:
		return nil, errBody
	}
	return data, nil
}

func (h *Handler) upload(c *gin.Context) {
	id, p, err := h.store(c)
	if err != nil {
		httpx.Fail(c, h.log, err)
		return
	}
	c.JSON(http.StatusCreated, gin.H{"data": gin.H{"id": id, "width": p.width, "height": p.height}})
}

func (h *Handler) store(c *gin.Context) (id int64, pic *picture, err error) {
	ctx, p := c.Request.Context(), auth.Current(c)
	if !p.Can(auth.PermCatalogModerate) {
		var ok bool
		if err := h.db.QueryRowContext(ctx, `
			SELECT EXISTS (SELECT 1 FROM company_members m JOIN companies c ON c.id = m.company_id
				WHERE m.user_id = $1 AND m.role = 'owner' AND c.is_supplier AND c.status = 'active')`, p.UserID).Scan(&ok); err != nil {
			return 0, nil, err
		}
		if !ok {
			return 0, nil, errForbidden
		}
	}
	if err := h.limit.Hit(ctx, ratelimit.Rule{Key: fmt.Sprintf("product-images:%d", p.UserID), Max: 200, Window: time.Hour}); err != nil {
		return 0, nil, err
	}
	data, err := readFile(c)
	if err != nil {
		return 0, nil, err
	}
	select {
	case h.slot <- struct{}{}:
		pic, err = process(data)
		<-h.slot
	case <-ctx.Done():
		return 0, nil, ctx.Err()
	}
	if err != nil {
		return 0, nil, err
	}
	h.purge(ctx)
	sum := sha256.Sum256(pic.data)
	err = h.db.QueryRowContext(ctx, `
		INSERT INTO product_images (uploaded_by, sha256, width, height, data, thumb) VALUES ($1, $2, $3, $4, $5, $6) RETURNING id`,
		p.UserID, hex.EncodeToString(sum[:]), pic.width, pic.height, pic.data, pic.thumb).Scan(&id)
	return id, pic, err
}

// purge removes photos of forms that were never saved. A failure only leaves
// them until the next upload.
func (h *Handler) purge(ctx context.Context) {
	if _, err := h.db.ExecContext(ctx, `
		DELETE FROM product_images WHERE id IN (
			SELECT i.id FROM product_images i WHERE i.created_at < now() - interval '24 hours'
				AND NOT EXISTS (SELECT 1 FROM product_image_links l WHERE l.image_id = i.id)
				AND NOT EXISTS (SELECT 1 FROM catalog_request_images l WHERE l.image_id = i.id)
				AND NOT EXISTS (SELECT 1 FROM product_draft_images l WHERE l.image_id = i.id)
			ORDER BY i.id LIMIT 50 FOR UPDATE SKIP LOCKED)`); err != nil {
		h.log.Warn("purge product images", "error", err)
	}
}

func (h *Handler) get(c *gin.Context) {
	id, ok := httpx.PathID(c, "id")
	if !ok {
		return
	}
	column := "i.data"
	if c.Query("size") == "thumb" {
		column = "i.thumb"
	}
	p := auth.Current(c)
	var data []byte
	var public bool
	err := h.db.QueryRowContext(c.Request.Context(), `
		SELECT `+column+`, v.public FROM product_images i CROSS JOIN LATERAL (
			SELECT EXISTS (SELECT 1 FROM product_image_links l JOIN products p ON p.id = l.product_id JOIN categories cat ON cat.id = p.category_id
				WHERE l.image_id = i.id AND `+products.PublicCardSQL+`) AS public) v
		WHERE i.id = $1 AND (v.public OR $3 OR i.uploaded_by = $2 OR EXISTS (
			SELECT 1 FROM catalog_request_images l JOIN catalog_requests r ON r.id = l.request_id
				JOIN company_members m ON m.company_id = r.company_id
			WHERE l.image_id = i.id AND m.user_id = $2))`, id, p.UserID, p.Can(auth.PermCatalogModerate)).Scan(&data, &public)
	if errors.Is(err, sql.ErrNoRows) {
		err = errNotFound
	}
	if err != nil {
		c.Header("Cache-Control", "no-store")
		httpx.Fail(c, h.log, err)
		return
	}
	cache := "private, no-store"
	if public {
		cache = "public, max-age=3600"
	}
	c.Header("Cache-Control", cache)
	c.Header("X-Content-Type-Options", "nosniff")
	c.Header("Content-Security-Policy", "default-src 'none'; sandbox")
	c.Data(http.StatusOK, "image/jpeg", data)
}
