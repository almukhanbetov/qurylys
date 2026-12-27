package templates

import (
	"log/slog"
	"net/http"

	"github.com/gin-gonic/gin"

	"github.com/qurylys/qurylys/backend/internal/httpx"
)

type Handler struct {
	repo *Repository
	log  *slog.Logger
}

func NewHandler(repo *Repository, log *slog.Logger) *Handler { return &Handler{repo: repo, log: log} }

// Register: the template describes the product form, so any signed-in user may read it.
func (h *Handler) Register(rg *gin.RouterGroup, requireUser gin.HandlerFunc) {
	rg.GET("/categories/:id/template", httpx.NoStore, requireUser, h.forCategory)
}

// forCategory answers {"data": null} for a category without a template: its
// form works without characteristics.
func (h *Handler) forCategory(c *gin.Context) {
	id, ok := httpx.PathID(c, "id")
	if !ok {
		return
	}
	t, found, err := h.repo.ForCategory(c.Request.Context(), id)
	if err != nil {
		httpx.Internal(c, h.log, err)
		return
	}
	if !found {
		httpx.Error(c, http.StatusNotFound, "category_not_found", "Category not found")
		return
	}
	// An app that does not know a type would show the field wrong (Catalog 2.0, README 7.3).
	if need := t.Missing(c.Request.UserAgent(), c.GetHeader(FeaturesHeader)); need != "" {
		h.log.Info("template refused to an old app", "category_id", id, "feature", need)
		httpx.Error(c, http.StatusConflict, "client_update_required", "Update the app to fill in products of this category")
		return
	}
	c.JSON(http.StatusOK, gin.H{"data": t})
}
