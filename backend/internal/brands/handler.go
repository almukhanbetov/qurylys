package brands

import (
	"encoding/json"
	"errors"
	"io"
	"log/slog"
	"net/http"
	"strconv"
	"strings"
	"unicode/utf8"

	"github.com/gin-gonic/gin"

	"github.com/qurylys/qurylys/backend/internal/auth"
	"github.com/qurylys/qurylys/backend/internal/httpx"
)

type Handler struct {
	svc *Service
	log *slog.Logger
}

func NewHandler(svc *Service, log *slog.Logger) *Handler { return &Handler{svc: svc, log: log} }

// RegisterPublic: anyone; only brands with publicly shown cards.
func (h *Handler) RegisterPublic(rg *gin.RouterGroup) {
	rg.GET("/brands", h.publicList)
	rg.GET("/brands/:id", h.publicGet)
	rg.GET("/brands/:id/logo", h.publicLogo)
	// no-store: a brand hidden by an administrator leaves the catalogue at once.
	rg.GET("/catalog/brands", httpx.NoStore, h.catalogList)
}

// catalogList: all published brands for the brand block of the catalogue (A10).
func (h *Handler) catalogList(c *gin.Context) {
	v, err := h.svc.repo.catalogList(c.Request.Context())
	h.respond(c, http.StatusOK, v, err)
}

// publicLogo: the logo of a published brand (A10). The page adds ?v=<hash>, so
// a replaced logo has a new address; the short lifetime limits a hidden one.
func (h *Handler) publicLogo(c *gin.Context) {
	id, ok := httpx.PathID(c, "id")
	if !ok {
		return
	}
	f, err := h.svc.repo.publicLogo(c.Request.Context(), id)
	if err != nil {
		httpx.Fail(c, h.log, err)
		return
	}
	c.Header("Cache-Control", "public, max-age=3600")
	serveLogo(c, f)
}

func (h *Handler) publicList(c *gin.Context) {
	q, ok := query(c)
	if !ok {
		return
	}
	page, err := strconv.Atoi(c.DefaultQuery("page", "1"))
	if err != nil || page < 1 || page > 10000 {
		httpx.BadRequest(c, "invalid_page", "page: must be 1..10000")
		return
	}
	v, err := h.svc.repo.publicList(c.Request.Context(), q, page)
	h.respond(c, http.StatusOK, v, err)
}

func (h *Handler) publicGet(c *gin.Context) {
	if id, ok := httpx.PathID(c, "id"); ok {
		v, err := h.svc.repo.publicGet(c.Request.Context(), id)
		h.respond(c, http.StatusOK, v, err)
	}
}

// Register: holders of catalog.brands manage the directory. Card editors
// (catalog.moderate) may also read it to choose a brand for a card.
func (h *Handler) Register(rg *gin.RouterGroup, requireUser, requireManager, requireReader gin.HandlerFunc) {
	rg.GET("/admin/brands", httpx.NoStore, requireUser, requireReader, h.list)
	rg.GET("/admin/brands/:id", httpx.NoStore, requireUser, requireReader, h.get)
	rg.GET("/admin/brands/:id/logo", httpx.NoStore, requireUser, requireReader, h.logo)
	g := rg.Group("/admin/brands", httpx.NoStore, requireUser, requireManager)
	g.GET("/unlinked", h.legacy)
	g.POST("", h.create)
	g.PUT("/:id", h.update)
	g.DELETE("/:id", h.remove)
	g.POST("/:id/link", h.link)
	g.POST("/:id/logo", h.uploadLogo)
	g.DELETE("/:id/logo", h.deleteLogo)
}

func (h *Handler) respond(c *gin.Context, status int, data any, err error) {
	switch {
	case err != nil:
		httpx.Fail(c, h.log, err)
	case data == nil:
		c.Status(http.StatusNoContent)
	default:
		c.JSON(status, gin.H{"data": data})
	}
}

func query(c *gin.Context) (string, bool) {
	q := strings.TrimSpace(c.Query("q"))
	if utf8.RuneCountInString(q) > 100 || strings.Contains(q, "\x00") || !utf8.ValidString(q) {
		httpx.BadRequest(c, "invalid_q", "q: invalid")
		return "", false
	}
	return q, true
}

func (h *Handler) list(c *gin.Context) {
	q, ok := query(c)
	if !ok {
		return
	}
	page, err := strconv.Atoi(c.DefaultQuery("page", "1"))
	if err != nil || page < 1 || page > 10000 {
		httpx.BadRequest(c, "invalid_page", "page: must be 1..10000")
		return
	}
	v, err := h.svc.repo.list(c.Request.Context(), q, page)
	h.respond(c, http.StatusOK, v, err)
}

func (h *Handler) legacy(c *gin.Context) {
	if q, ok := query(c); ok {
		v, err := h.svc.repo.legacy(c.Request.Context(), q)
		h.respond(c, http.StatusOK, v, err)
	}
}

func (h *Handler) get(c *gin.Context) {
	if id, ok := httpx.PathID(c, "id"); ok {
		v, err := h.svc.repo.get(c.Request.Context(), id)
		h.respond(c, http.StatusOK, v, err)
	}
}

type detailsBody struct {
	CategoryID   json.RawMessage `json:"category_id"`
	Country      *string         `json:"country"`
	Distributor  *string         `json:"official_distributor"`
	Aliases      *[]string       `json:"aliases"`
	Certificates *[]string       `json:"certificates"`
	Published    *bool           `json:"is_published"`
}

// category reads category_id: absent, null or a positive id.
func (b detailsBody) category() (set bool, id *int64, err error) {
	if len(b.CategoryID) == 0 {
		return false, nil, nil
	}
	if err := json.Unmarshal(b.CategoryID, &id); err != nil {
		return true, nil, httpx.Invalid("category_id", "must be a category id or null")
	}
	return true, id, nil
}

func (h *Handler) create(c *gin.Context) {
	var b struct {
		Name string `json:"name"`
		detailsBody
	}
	if !httpx.BindJSON(c, &b) {
		return
	}
	_, cat, err := b.category()
	if err != nil {
		h.respond(c, 0, nil, err)
		return
	}
	d := Details{CategoryID: cat, Published: true}
	if b.Country != nil {
		d.Country = *b.Country
	}
	if b.Distributor != nil {
		d.Distributor = *b.Distributor
	}
	if b.Aliases != nil {
		d.Aliases = *b.Aliases
	}
	if b.Certificates != nil {
		d.Certificates = *b.Certificates
	}
	if b.Published != nil {
		d.Published = *b.Published
	}
	id, err := h.svc.Create(c.Request.Context(), auth.Current(c), b.Name, d)
	h.respond(c, http.StatusCreated, gin.H{"id": id}, err)
}

func (h *Handler) update(c *gin.Context) {
	id, ok := httpx.PathID(c, "id")
	var b struct {
		Version int     `json:"version"`
		Name    *string `json:"name"`
		detailsBody
	}
	if !ok || !httpx.BindJSON(c, &b) {
		return
	}
	set, cat, err := b.category()
	var v int
	if err == nil {
		v, err = h.svc.Update(c.Request.Context(), auth.Current(c), id, b.Version, Update{Name: b.Name, CategorySet: set, CategoryID: cat,
			Country: b.Country, Distributor: b.Distributor, Aliases: b.Aliases, Certificates: b.Certificates, Published: b.Published})
	}
	h.respond(c, http.StatusOK, gin.H{"version": v}, err)
}

// uploadLogo takes one multipart part "file" and ?version=; the type is
// checked by content in the service.
func (h *Handler) uploadLogo(c *gin.Context) {
	id, ok := httpx.PathID(c, "id")
	if !ok {
		return
	}
	version, err := strconv.Atoi(c.Query("version"))
	if err != nil || version < 1 {
		httpx.BadRequest(c, "invalid_version", "version: required")
		return
	}
	data, err := readLogo(c)
	if err == nil {
		var v int
		v, err = h.svc.UploadLogo(c.Request.Context(), auth.Current(c), id, version, data)
		if err == nil {
			h.respond(c, http.StatusOK, gin.H{"version": v}, nil)
			return
		}
	}
	h.respond(c, 0, nil, err)
}

func readLogo(c *gin.Context) ([]byte, error) {
	bad := httpx.NewError(http.StatusBadRequest, "invalid_body", "Expected one file")
	c.Request.Body = http.MaxBytesReader(c.Writer, c.Request.Body, MaxLogoSize+64<<10)
	mr, err := c.Request.MultipartReader()
	if err != nil {
		return nil, bad
	}
	part, err := mr.NextPart()
	if err != nil || part.FormName() != "file" {
		return nil, bad
	}
	data, err := io.ReadAll(io.LimitReader(part, MaxLogoSize+1))
	var tooLarge *http.MaxBytesError
	switch {
	case errors.As(err, &tooLarge) || len(data) > MaxLogoSize:
		return nil, errLogoSize
	case err != nil || len(data) == 0:
		return nil, bad
	}
	return data, nil
}

func (h *Handler) deleteLogo(c *gin.Context) {
	id, ok := httpx.PathID(c, "id")
	var b struct {
		Version int `json:"version"`
	}
	if !ok || !httpx.BindJSON(c, &b) {
		return
	}
	v, err := h.svc.DeleteLogo(c.Request.Context(), auth.Current(c), id, b.Version)
	h.respond(c, http.StatusOK, gin.H{"version": v}, err)
}

// logo serves the stored image for the administration pages. The type was
// checked on upload; the response still cannot run anything on this origin.
func (h *Handler) logo(c *gin.Context) {
	id, ok := httpx.PathID(c, "id")
	if !ok {
		return
	}
	f, err := h.svc.repo.logo(c.Request.Context(), id)
	if err != nil {
		httpx.Fail(c, h.log, err)
		return
	}
	serveLogo(c, f)
}

func serveLogo(c *gin.Context, f *logoFile) {
	c.Header("Content-Disposition", "inline")
	c.Header("X-Content-Type-Options", "nosniff")
	c.Header("Content-Security-Policy", "default-src 'none'; sandbox")
	c.Header("ETag", `"`+f.SHA256+`"`)
	c.Data(http.StatusOK, f.ContentType, f.Data)
}

func (h *Handler) remove(c *gin.Context) {
	id, ok := httpx.PathID(c, "id")
	var b struct {
		Version int `json:"version"`
	}
	if !ok || !httpx.BindJSON(c, &b) {
		return
	}
	h.respond(c, 0, nil, h.svc.Delete(c.Request.Context(), auth.Current(c), id, b.Version))
}

func (h *Handler) link(c *gin.Context) {
	id, ok := httpx.PathID(c, "id")
	var b struct {
		Text string `json:"text"`
	}
	if !ok || !httpx.BindJSON(c, &b) {
		return
	}
	n, err := h.svc.Link(c.Request.Context(), auth.Current(c), id, b.Text)
	h.respond(c, http.StatusOK, gin.H{"linked": n}, err)
}
