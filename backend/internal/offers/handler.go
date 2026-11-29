package offers

import (
	"log/slog"
	"net/http"
	"strconv"

	"github.com/gin-gonic/gin"

	"github.com/qurylys/qurylys/backend/internal/auth"
	"github.com/qurylys/qurylys/backend/internal/httpx"
)

type Handler struct {
	svc *Service
	log *slog.Logger
}

func NewHandler(svc *Service, log *slog.Logger) *Handler { return &Handler{svc: svc, log: log} }

// Register: public offers. The answer is the same for every visitor and has no
// closed prices; no-store, so hiding an offer takes effect at once (C8).
func (h *Handler) Register(rg *gin.RouterGroup) {
	rg.GET("/products/:id/offers", httpx.NoStore, h.listForProduct)
}

// RegisterPrices: closed prices of the selected verified buyer company (N1).
func (h *Handler) RegisterPrices(rg *gin.RouterGroup, requireUser gin.HandlerFunc) {
	rg.GET("/companies/:id/prices", httpx.NoStore, requireUser, h.prices)
}

func (h *Handler) listForProduct(c *gin.Context) {
	id, ok := httpx.PathID(c, "id")
	if !ok {
		return
	}
	list, err := h.svc.ForProduct(c.Request.Context(), id)
	if err != nil {
		httpx.Fail(c, h.log, err)
		return
	}
	c.JSON(http.StatusOK, gin.H{"data": list})
}

func (h *Handler) prices(c *gin.Context) {
	companyID, ok := httpx.PathID(c, "id")
	if !ok {
		return
	}
	productID, err := strconv.ParseInt(c.Query("product_id"), 10, 64)
	if err != nil || productID < 1 {
		httpx.Fail(c, h.log, errProductRequired)
		return
	}
	out, err := h.svc.Prices(c.Request.Context(), auth.Current(c), companyID, productID)
	if err != nil {
		httpx.Fail(c, h.log, err)
		return
	}
	c.JSON(http.StatusOK, gin.H{"data": out})
}
