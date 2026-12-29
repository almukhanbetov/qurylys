package catalogadmin

import (
	"log/slog"
	"net/http"
	"strconv"
	"strings"
	"unicode/utf8"

	"github.com/gin-gonic/gin"

	"github.com/qurylys/qurylys/backend/internal/gtin"
	"github.com/qurylys/qurylys/backend/internal/httpx"
)

// errStage: a screen of the admin whose API comes in a later stage (B2–B5).
var errStage = httpx.NewError(http.StatusNotFound, "catalog_admin_stage", "This section is connected in a later stage")

type Handler struct {
	repo *Repository
	log  *slog.Logger
}

func NewHandler(repo *Repository, log *slog.Logger) *Handler { return &Handler{repo: repo, log: log} }

// Register: /catalog-admin/*, read-only, for the holders of any catalogue
// permission (requireReader). Every answer is personal: no-store.
func (h *Handler) Register(rg *gin.RouterGroup, requireUser, requireReader gin.HandlerFunc) {
	g := rg.Group("/catalog-admin", httpx.NoStore, requireUser, requireReader)
	g.GET("/overview", h.overview)
	g.GET("/categories", h.categories)
	g.GET("/categories/:id", h.category)
	g.GET("/categories/:id/children", h.children)
	g.GET("/categories/:id/stats", h.stats)
	g.GET("/categories/:id/attributes", h.categoryAttributes)
	g.GET("/attributes", h.attributes)
	g.GET("/attributes/:id", h.attribute)
	g.GET("/attributes/:id/categories", h.bindings)
	g.GET("/units", h.units)
	g.GET("/units/convert", h.convert)
	g.GET("/brands", h.brands)
	g.GET("/countries", func(c *gin.Context) { c.JSON(http.StatusOK, gin.H{"data": Countries(lang(c))}) })
	g.GET("/admin/products", h.products)
	g.GET("/admin/products/:id", h.product)
	// QURYLYS has none of these yet: empty lists keep the ready screens working.
	empty := func(c *gin.Context) { c.JSON(http.StatusOK, gin.H{"data": Page[struct{}]{Items: []struct{}{}}}) }
	g.GET("/attribute-groups", empty)
	g.GET("/manufacturers", h.manufacturers)
	g.GET("/gtin-check", h.gtinCheck)
	g.GET("/data-sources", empty)
	g.GET("/sellers", empty)
	// Screens of later stages: a clear answer instead of a missing route.
	stage := func(c *gin.Context) { httpx.Fail(c, h.log, errStage) }
	for _, p := range []string{"/admin/import-jobs", "/admin/import-jobs/:id", "/admin/mappings", "/admin/attribute-mappings",
		"/admin/product-reviews", "/admin/products/:id/source-records"} {
		g.GET(p, stage)
	}
}

func (h *Handler) respond(c *gin.Context, data any, err error) {
	if err != nil {
		httpx.Fail(c, h.log, err)
		return
	}
	c.JSON(http.StatusOK, gin.H{"data": data})
}

// lang: kk (default) or ru.
func lang(c *gin.Context) string {
	if c.Query("lang") == "ru" {
		return "ru"
	}
	return "kk"
}

// text: a search string, short and printable, or a 400.
func text(c *gin.Context, key string) (string, bool) {
	q := strings.TrimSpace(c.Query(key))
	if utf8.RuneCountInString(q) > 100 || strings.ContainsRune(q, 0) || !utf8.ValidString(q) {
		httpx.BadRequest(c, "invalid_"+key, key+": invalid")
		return "", false
	}
	return q, true
}

// number: a non-negative integer parameter within max, def when absent.
func number(c *gin.Context, key string, def, max int) (int, bool) {
	s := c.Query(key)
	if s == "" {
		return def, true
	}
	n, err := strconv.Atoi(s)
	if err != nil || n < 0 || n > max {
		httpx.BadRequest(c, "invalid_"+key, key+": invalid")
		return 0, false
	}
	return n, true
}

func id(c *gin.Context, key string) (int64, bool) {
	s := c.Query(key)
	if s == "" {
		return 0, true
	}
	n, err := strconv.ParseInt(s, 10, 64)
	if err != nil || n <= 0 {
		httpx.BadRequest(c, "invalid_"+key, key+": invalid")
		return 0, false
	}
	return n, true
}

// all: active=false asks for inactive categories too.
func all(c *gin.Context) bool { return c.Query("active") == "false" }

func (h *Handler) overview(c *gin.Context) {
	v, err := h.repo.Overview(c.Request.Context())
	h.respond(c, v, err)
}

func (h *Handler) categories(c *gin.Context) {
	q, ok := text(c, "q")
	if !ok {
		return
	}
	limit, ok := number(c, "limit", 500, 500)
	if !ok {
		return
	}
	v, err := h.repo.Categories(c.Request.Context(), lang(c), q, all(c), limit)
	h.respond(c, v, err)
}

func (h *Handler) category(c *gin.Context) {
	if cid, ok := httpx.PathID(c, "id"); ok {
		v, err := h.repo.Category(c.Request.Context(), lang(c), cid)
		h.respond(c, v, err)
	}
}

func (h *Handler) children(c *gin.Context) {
	cid, ok := httpx.PathID(c, "id")
	if !ok {
		return
	}
	limit, ok := number(c, "limit", 500, 500)
	if !ok {
		return
	}
	v, err := h.repo.Children(c.Request.Context(), lang(c), cid, all(c), limit)
	h.respond(c, v, err)
}

func (h *Handler) stats(c *gin.Context) {
	if cid, ok := httpx.PathID(c, "id"); ok {
		v, err := h.repo.Stats(c.Request.Context(), cid)
		h.respond(c, v, err)
	}
}

func (h *Handler) categoryAttributes(c *gin.Context) {
	if cid, ok := httpx.PathID(c, "id"); ok {
		v, err := h.repo.CategoryAttributes(c.Request.Context(), lang(c), cid)
		h.respond(c, v, err)
	}
}

func (h *Handler) attributes(c *gin.Context) {
	q, ok := text(c, "q")
	if !ok {
		return
	}
	typ, ok := text(c, "type")
	if !ok {
		return
	}
	limit, ok := number(c, "limit", 50, 500)
	if !ok {
		return
	}
	offset, ok := number(c, "offset", 0, 1_000_000)
	if !ok {
		return
	}
	v, err := h.repo.Attributes(c.Request.Context(), lang(c), q, typ, limit, offset)
	h.respond(c, v, err)
}

func (h *Handler) attribute(c *gin.Context) {
	if aid, ok := httpx.PathID(c, "id"); ok {
		v, err := h.repo.Attribute(c.Request.Context(), lang(c), aid)
		h.respond(c, v, err)
	}
}

func (h *Handler) bindings(c *gin.Context) {
	if aid, ok := httpx.PathID(c, "id"); ok {
		v, err := h.repo.Bindings(c.Request.Context(), lang(c), aid)
		h.respond(c, v, err)
	}
}

func (h *Handler) units(c *gin.Context) {
	v, err := h.repo.Units(c.Request.Context())
	h.respond(c, v, err)
}

func (h *Handler) convert(c *gin.Context) {
	v, err := h.repo.Convert(c.Request.Context(), c.Query("value"), c.Query("from"), c.Query("to"))
	h.respond(c, v, err)
}

func (h *Handler) brands(c *gin.Context) {
	q, ok := text(c, "q")
	if !ok {
		return
	}
	limit, ok := number(c, "limit", 50, 500)
	if !ok {
		return
	}
	offset, ok := number(c, "offset", 0, 1_000_000)
	if !ok {
		return
	}
	v, err := h.repo.Brands(c.Request.Context(), q, limit, offset)
	h.respond(c, v, err)
}

func (h *Handler) products(c *gin.Context) {
	var f ProductFilter
	var ok bool
	if f.Q, ok = text(c, "q"); !ok {
		return
	}
	if f.Limit, ok = number(c, "limit", 25, 200); !ok {
		return
	}
	if f.Offset, ok = number(c, "offset", 0, 1_000_000); !ok {
		return
	}
	if f.BrandID, ok = id(c, "brand_id"); !ok {
		return
	}
	if f.Category, ok = id(c, "category"); !ok {
		return
	}
	switch f.Status = c.Query("status"); f.Status {
	case "", "published", "archived", "blocked":
	default:
		f.Status = "none" // a KASPIGOODS status QURYLYS cards never have
	}
	switch c.Query("demo") {
	case "true", "1", "demo":
		f.Demo = "true"
	case "false", "0", "real":
		f.Demo = "false"
	}
	f.Sort = c.Query("sort")
	v, err := h.repo.Products(c.Request.Context(), lang(c), f)
	h.respond(c, v, err)
}

func (h *Handler) product(c *gin.Context) {
	if pid, ok := httpx.PathID(c, "id"); ok {
		v, err := h.repo.Product(c.Request.Context(), lang(c), pid)
		h.respond(c, v, err)
	}
}

// manufacturers: the names already typed in cards, as hints for the editor
// (QURYLYS keeps the manufacturer as text, CA11).
func (h *Handler) manufacturers(c *gin.Context) {
	q, ok := text(c, "q")
	if !ok {
		return
	}
	v, err := h.repo.Manufacturers(c.Request.Context(), q)
	h.respond(c, Page[Manufacturer]{Items: v, Total: len(v)}, err)
}

// gtinCheck: the card that already has this GTIN, before the editor saves.
func (h *Handler) gtinCheck(c *gin.Context) {
	g, ok := gtin.Normalize(c.Query("gtin"))
	if !ok {
		httpx.BadRequest(c, "invalid_gtin", "gtin: invalid")
		return
	}
	v, err := h.repo.GTINCard(c.Request.Context(), lang(c), g)
	h.respond(c, gin.H{"gtin": g, "card": v}, err)
}
