package products

import (
	"errors"
	"log/slog"
	"net/http"

	"github.com/gin-gonic/gin"

	"github.com/qurylys/qurylys/backend/internal/httpx"
)

type Handler struct {
	svc *Service
	log *slog.Logger
}

func NewHandler(svc *Service, log *slog.Logger) *Handler { return &Handler{svc: svc, log: log} }

func (h *Handler) Register(rg *gin.RouterGroup) {
	// no-store: a hidden offer or a blocked card leaves the catalogue at once (C8, R6).
	rg.GET("/products", httpx.NoStore, h.list)
	rg.GET("/products/:id", httpx.NoStore, h.get)
	// The segment is the category slug, as ?category= of /products; gin needs
	// the name :id of /categories/:id/template at this place.
	rg.GET("/categories/:id/facets", httpx.NoStore, h.facets)
}

func (h *Handler) list(c *gin.Context) {
	f, err := h.params(c, c.Query("category"))
	if h.handleError(c, err) {
		return
	}
	page, err := h.svc.List(c.Request.Context(), f)
	if h.handleError(c, err) {
		return
	}
	c.JSON(http.StatusOK, gin.H{"data": page})
}

// facets: the characteristic filters of a category with counts for the same
// query as GET /products (docs/catalog.md).
func (h *Handler) facets(c *gin.Context) {
	f, err := h.params(c, c.Param("id"))
	if h.handleError(c, err) {
		return
	}
	out, err := h.svc.Facets(c.Request.Context(), f)
	if h.handleError(c, err) {
		return
	}
	c.JSON(http.StatusOK, gin.H{"data": out})
}

func (h *Handler) params(c *gin.Context, category string) (ListFilter, error) {
	return ParseListParams(RawListParams{
		Q:        c.Query("q"),
		Category: category,
		Brand:    c.Query("brand"),
		Supplier: c.Query("supplier"),
		GTIN:     c.Query("gtin"),
		PriceMin: c.Query("price_min"),
		PriceMax: c.Query("price_max"),
		InStock:  c.Query("in_stock"),
		Sort:     c.Query("sort"),
		Page:     c.Query("page"),
		PageSize: c.Query("page_size"),
		Query:    c.Request.URL.Query(),
	})
}

func (h *Handler) get(c *gin.Context) {
	id, err := ParseID(c.Param("id"))
	if h.handleError(c, err) {
		return
	}
	d, err := h.svc.Get(c.Request.Context(), id)
	if h.handleError(c, err) {
		return
	}
	c.JSON(http.StatusOK, gin.H{"data": d})
}

// handleError writes an error response and reports whether one was written.
func (h *Handler) handleError(c *gin.Context, err error) bool {
	if err == nil {
		return false
	}
	var ve *ValidationError
	switch {
	case errors.As(err, &ve):
		httpx.BadRequest(c, "invalid_"+ve.Field, ve.Error())
	case errors.Is(err, ErrNotFound):
		httpx.NotFound(c, "product_not_found", "Product not found")
	case errors.Is(err, ErrCategoryNotFound):
		httpx.NotFound(c, "category_not_found", "Category not found")
	case errors.Is(err, ErrSupplierNotFound):
		httpx.NotFound(c, "supplier_not_found", "Supplier not found")
	default:
		httpx.Internal(c, h.log, err)
	}
	return true
}
