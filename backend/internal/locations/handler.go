package locations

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

// Register serves the public lists of the location fields:
//
//	GET /locations                      regions and cities of republican significance
//	GET /locations?parent=<code>        units directly below
//	GET /locations?settlements=<code>   settlements below a district, through its okrugs
func (h *Handler) Register(rg *gin.RouterGroup) {
	rg.GET("/locations", h.list)
}

func (h *Handler) list(c *gin.Context) {
	parent, under := c.Query("parent"), c.Query("settlements")
	if (parent != "" && !codeRe.MatchString(parent)) || (under != "" && !codeRe.MatchString(under)) || (parent != "" && under != "") {
		httpx.Fail(c, h.log, httpx.Invalid("location", "a 9-digit КАТО code"))
		return
	}
	var (
		units []Unit
		err   error
	)
	if under != "" {
		units, err = h.repo.Settlements(c.Request.Context(), under)
	} else {
		units, err = h.repo.Children(c.Request.Context(), parent)
	}
	if err != nil {
		httpx.Fail(c, h.log, err)
		return
	}
	// The classifier changes only when it is reloaded.
	c.Header("Cache-Control", "public, max-age=3600")
	c.JSON(http.StatusOK, gin.H{"data": units})
}
