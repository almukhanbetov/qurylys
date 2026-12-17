package suppliers

import (
	"log/slog"
	"net/http"
	"regexp"
	"strconv"
	"strings"
	"unicode/utf8"

	"github.com/gin-gonic/gin"

	"github.com/qurylys/qurylys/backend/internal/httpx"
)

type Handler struct {
	repo *Repository
	log  *slog.Logger
}

func NewHandler(repo *Repository, log *slog.Logger) *Handler { return &Handler{repo: repo, log: log} }

// Register: public. no-store, so a supplier that lost its verification or
// direction is not served from any cache.
func (h *Handler) Register(rg *gin.RouterGroup) {
	g := rg.Group("/suppliers", httpx.NoStore)
	g.GET("", h.list)
	g.GET("/filters", h.filters)
	g.GET("/:id", h.get)
}

func (h *Handler) respond(c *gin.Context, data any, err error) {
	if err != nil {
		httpx.Fail(c, h.log, err)
		return
	}
	c.JSON(http.StatusOK, gin.H{"data": data})
}

func validText(v string) bool {
	return utf8.RuneCountInString(v) <= 100 && !strings.Contains(v, "\x00") && utf8.ValidString(v)
}

// values reads a repeated parameter (?city=a&city=b) without empty values.
func values(c *gin.Context, name string, valid func(string) bool) ([]string, bool) {
	out := []string{}
	for _, v := range c.QueryArray(name) {
		if v = strings.TrimSpace(v); v == "" {
			continue
		}
		if !valid(v) || len(out) == maxValues {
			httpx.BadRequest(c, "invalid_"+name, name+": invalid")
			return nil, false
		}
		out = append(out, v)
	}
	return out, true
}

// maxValues limits the number of values of one filter.
const maxValues = 50

var (
	regionRe = regexp.MustCompile(`^[0-9]{9}$`)
	slugRe   = regexp.MustCompile(`^[a-z0-9]+(-[a-z0-9]+)*$`)
)

func (h *Handler) list(c *gin.Context) {
	f := Filter{Q: strings.TrimSpace(c.Query("q")), Sort: c.DefaultQuery("sort", sortName)}
	if !validText(f.Q) {
		httpx.BadRequest(c, "invalid_q", "q: invalid")
		return
	}
	var ok bool
	if f.Cities, ok = values(c, "city", validText); !ok {
		return
	}
	if f.Regions, ok = values(c, "region", regionRe.MatchString); !ok {
		return
	}
	if f.Categories, ok = values(c, "category", func(v string) bool { return len(v) <= 100 && slugRe.MatchString(v) }); !ok {
		return
	}
	if raw := c.Query("brand"); raw != "" {
		id, err := strconv.ParseInt(raw, 10, 64)
		if err != nil || id < 1 {
			httpx.BadRequest(c, "invalid_brand", "brand: must be a brand id")
			return
		}
		f.BrandID = id
	}
	switch c.Query("new") {
	case "", "false":
	case "true":
		f.New = true
	default:
		httpx.BadRequest(c, "invalid_new", "new: must be true or false")
		return
	}
	if _, ok := sortClauses[f.Sort]; !ok {
		httpx.BadRequest(c, "invalid_sort", "sort: must be name, newest or products")
		return
	}
	page, err := strconv.Atoi(c.DefaultQuery("page", "1"))
	if err != nil || page < 1 || page > 10000 {
		httpx.BadRequest(c, "invalid_page", "page: must be 1..10000")
		return
	}
	f.Page = page
	v, err := h.repo.list(c.Request.Context(), f)
	h.respond(c, v, err)
}

func (h *Handler) filters(c *gin.Context) {
	v, err := h.repo.filters(c.Request.Context())
	h.respond(c, v, err)
}

func (h *Handler) get(c *gin.Context) {
	if id, ok := httpx.PathID(c, "id"); ok {
		v, err := h.repo.get(c.Request.Context(), id)
		h.respond(c, v, err)
	}
}
