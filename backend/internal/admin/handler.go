package admin

import (
	"log/slog"
	"net/http"
	"regexp"
	"slices"
	"strconv"
	"strings"
	"time"
	"unicode/utf8"

	"github.com/gin-gonic/gin"

	"github.com/qurylys/qurylys/backend/internal/auth"
	"github.com/qurylys/qurylys/backend/internal/companies"
	"github.com/qurylys/qurylys/backend/internal/delivery"
	"github.com/qurylys/qurylys/backend/internal/httpx"
	"github.com/qurylys/qurylys/backend/internal/ratelimit"
)

type Handler struct {
	repo   *Repository
	log    *slog.Logger
	info   Info
	manage *Manager
}

// WithManager enables the SA's changes of people and companies.
func (h *Handler) WithManager(m *Manager) *Handler {
	h.manage = m
	return h
}

// Info is what the settings page shows about the running API. It is built
// from the configuration by the router and holds no secrets: no passwords,
// user names of mail accounts, keys or connection strings.
type Info struct {
	Version     string // APP_VERSION: the GHCR image tag set by deploy.sh; empty when not set
	Environment string
	MailMode    string
	MailHost    string
	MailPort    string
	MailTLS     string
	DailyLimit  int
	SMSMode     string // none, local
	Migrations  []string
	Limiter     *ratelimit.Limiter
}

func NewHandler(repo *Repository, log *slog.Logger, info Info) *Handler {
	return &Handler{repo: repo, log: log, info: info}
}

// Register: super administrators only. Grants and user blocking are changed by package auth.
func (h *Handler) Register(rg *gin.RouterGroup, requireUser, requireSA gin.HandlerFunc) {
	g := rg.Group("/admin", httpx.NoStore, requireUser, requireSA)
	g.GET("/dashboard", h.dashboard)
	g.GET("/users", h.users)
	g.GET("/users/:id", h.user)
	g.GET("/companies", h.companies)
	g.GET("/companies/:id", h.company)
	g.GET("/companies/:id/members", h.companyMembers)
	g.GET("/audit", h.audit)
	g.GET("/audit/actions", h.auditActions)
	g.GET("/settings", h.settings)
	g.PUT("/companies/:id/status", h.setCompanyStatus)
	g.POST("/companies/:id/delete", h.deleteCompany)
	g.POST("/companies/:id/restore", h.restoreCompany)
	if h.manage != nil {
		g.POST("/users", h.createUser)
		g.POST("/companies", h.createCompany)
		g.GET("/companies/:id/details", h.companyDetails)
		g.PUT("/companies/:id", h.updateCompany)
		g.POST("/companies/:id/members", h.addMember)
		g.PATCH("/companies/:id/members/:userId", h.setMemberRole)
		g.DELETE("/companies/:id/members/:userId", h.removeMember)
		g.DELETE("/companies/:id/invitations/:invitationId", h.cancelInvitation)
	}
}

func (h *Handler) createUser(c *gin.Context) {
	var b struct {
		Scenario  string             `json:"scenario"`
		FullName  string             `json:"full_name"`
		Email     string             `json:"email"`
		CompanyID int64              `json:"company_id"`
		Role      string             `json:"role"`
		Company   *companies.Details `json:"company"`
	}
	if !httpx.BindJSON(c, &b) {
		return
	}
	v, err := h.manage.CreateUser(c.Request.Context(), auth.Current(c).UserID, b.Scenario,
		Person{FullName: b.FullName, Email: b.Email}, b.CompanyID, b.Role, b.Company)
	h.created(c, v, err)
}

func (h *Handler) createCompany(c *gin.Context) {
	var b struct {
		Company companies.Details `json:"company"`
		Owner   Person            `json:"owner"`
	}
	if !httpx.BindJSON(c, &b) {
		return
	}
	v, err := h.manage.CreateCompany(c.Request.Context(), auth.Current(c).UserID, b.Company, b.Owner)
	h.created(c, v, err)
}

func (h *Handler) created(c *gin.Context, v Created, err error) {
	if err != nil {
		httpx.Fail(c, h.log, err)
		return
	}
	c.JSON(http.StatusCreated, gin.H{"data": v})
}

func (h *Handler) companyDetails(c *gin.Context) {
	if id, ok := httpx.PathID(c, "id"); ok {
		v, err := companies.ReadForSA(c.Request.Context(), h.repo.db, id)
		if companies.IsNotFound(err) {
			err = errNotFound
		}
		h.respond(c, v, err)
	}
}

func (h *Handler) updateCompany(c *gin.Context) {
	id, ok := httpx.PathID(c, "id")
	var d companies.Details
	if !ok || !httpx.BindJSON(c, &d) {
		return
	}
	h.done(c, h.manage.UpdateCompany(c.Request.Context(), auth.Current(c).UserID, id, d))
}

func (h *Handler) addMember(c *gin.Context) {
	id, ok := httpx.PathID(c, "id")
	var b struct {
		Person
		Role string `json:"role"`
	}
	if !ok || !httpx.BindJSON(c, &b) {
		return
	}
	v, err := h.manage.AddMember(c.Request.Context(), auth.Current(c).UserID, id, b.Person, b.Role)
	h.created(c, v, err)
}

func (h *Handler) setMemberRole(c *gin.Context) {
	id, ok := httpx.PathID(c, "id")
	if !ok {
		return
	}
	userID, ok := httpx.PathID(c, "userId")
	var b struct {
		Role string `json:"role"`
	}
	if !ok || !httpx.BindJSON(c, &b) {
		return
	}
	h.done(c, h.manage.SetMemberRole(c.Request.Context(), auth.Current(c).UserID, id, userID, b.Role))
}

func (h *Handler) removeMember(c *gin.Context) {
	id, ok := httpx.PathID(c, "id")
	if !ok {
		return
	}
	if userID, ok := httpx.PathID(c, "userId"); ok {
		h.done(c, h.manage.RemoveMember(c.Request.Context(), auth.Current(c).UserID, id, userID))
	}
}

func (h *Handler) cancelInvitation(c *gin.Context) {
	id, ok := httpx.PathID(c, "id")
	if !ok {
		return
	}
	if inv, ok := httpx.PathID(c, "invitationId"); ok {
		h.done(c, h.manage.CancelInvitation(c.Request.Context(), auth.Current(c).UserID, id, inv))
	}
}

// done answers 204 or the error.
func (h *Handler) done(c *gin.Context, err error) {
	if err != nil {
		httpx.Fail(c, h.log, err)
		return
	}
	c.Status(http.StatusNoContent)
}

// deleteCompany: logical deletion with a required reason (migration 00021).
func (h *Handler) deleteCompany(c *gin.Context) {
	id, ok := httpx.PathID(c, "id")
	var b struct {
		Reason string `json:"reason"`
	}
	if !ok || !httpx.BindJSON(c, &b) {
		return
	}
	if err := h.repo.deleteCompany(c.Request.Context(), auth.Current(c).UserID, id, b.Reason); err != nil {
		httpx.Fail(c, h.log, err)
		return
	}
	c.Status(http.StatusNoContent)
}

func (h *Handler) restoreCompany(c *gin.Context) {
	id, ok := httpx.PathID(c, "id")
	if !ok {
		return
	}
	if err := h.repo.restoreCompany(c.Request.Context(), auth.Current(c).UserID, id); err != nil {
		httpx.Fail(c, h.log, err)
		return
	}
	c.Status(http.StatusNoContent)
}

func (h *Handler) setCompanyStatus(c *gin.Context) {
	id, ok := httpx.PathID(c, "id")
	var b struct {
		Suspended bool `json:"suspended"`
	}
	if !ok || !httpx.BindJSON(c, &b) {
		return
	}
	if err := h.repo.setCompanyStatus(c.Request.Context(), auth.Current(c).UserID, id, b.Suspended); err != nil {
		httpx.Fail(c, h.log, err)
		return
	}
	c.Status(http.StatusNoContent)
}

func (h *Handler) respond(c *gin.Context, data any, err error) {
	if err != nil {
		httpx.Fail(c, h.log, err)
		return
	}
	c.JSON(http.StatusOK, gin.H{"data": data})
}

func query(c *gin.Context) (string, bool) {
	q := strings.TrimSpace(c.Query("q"))
	if utf8.RuneCountInString(q) > 100 || strings.Contains(q, "\x00") || !utf8.ValidString(q) {
		httpx.BadRequest(c, "invalid_q", "q: invalid")
		return "", false
	}
	return q, true
}

func page(c *gin.Context) (int, bool) {
	raw := c.DefaultQuery("page", "1")
	n, err := strconv.Atoi(raw)
	if err != nil || n < 1 || n > 10000 {
		httpx.BadRequest(c, "invalid_page", "page: must be 1..10000")
		return 0, false
	}
	return n, true
}

func oneOf(c *gin.Context, name string, allowed ...string) (string, bool) {
	v := c.Query(name)
	if v == "" || slices.Contains(allowed, v) {
		return v, true
	}
	httpx.BadRequest(c, "invalid_"+name, name+": unknown value")
	return "", false
}

func (h *Handler) users(c *gin.Context) {
	var f UserFilter
	var ok bool
	if f.Q, ok = query(c); !ok {
		return
	}
	if f.Page, ok = page(c); !ok {
		return
	}
	access := append([]string{"staff", "none", auth.RoleSA, auth.RoleMRX}, auth.GrantablePermissions...)
	if f.Access, ok = oneOf(c, "access", access...); !ok {
		return
	}
	if f.Membership, ok = oneOf(c, "membership", "with", "without"); !ok {
		return
	}
	if f.Status, ok = oneOf(c, "status", "active", "blocked", "deleted"); !ok {
		return
	}
	v, err := h.repo.users(c.Request.Context(), f)
	h.respond(c, v, err)
}

func (h *Handler) user(c *gin.Context) {
	if id, ok := httpx.PathID(c, "id"); ok {
		v, err := h.repo.user(c.Request.Context(), id)
		h.respond(c, v, err)
	}
}

func (h *Handler) companies(c *gin.Context) {
	var f CompanyFilter
	var ok bool
	if f.Q, ok = query(c); !ok {
		return
	}
	if f.Page, ok = page(c); !ok {
		return
	}
	if f.Type, ok = oneOf(c, "type", "buyer", "supplier"); !ok {
		return
	}
	if f.Status, ok = oneOf(c, "status", "active", "suspended", "deleted"); !ok {
		return
	}
	if f.Verification, ok = oneOf(c, "verification", "none", "draft", "in_review", "needs_changes", "rejected", "approved", "reverification"); !ok {
		return
	}
	if f.Demo, ok = oneOf(c, "demo", "real", "demo"); !ok {
		return
	}
	v, err := h.repo.companies(c.Request.Context(), f)
	h.respond(c, v, err)
}

func (h *Handler) company(c *gin.Context) {
	if id, ok := httpx.PathID(c, "id"); ok {
		v, err := h.repo.company(c.Request.Context(), id)
		h.respond(c, v, err)
	}
}

func (h *Handler) companyMembers(c *gin.Context) {
	if id, ok := httpx.PathID(c, "id"); ok {
		v, err := h.repo.companyMembers(c.Request.Context(), id)
		h.respond(c, v, err)
	}
}

func (h *Handler) dashboard(c *gin.Context) {
	d, err := h.repo.dashboard(c.Request.Context())
	h.respond(c, d, err)
}

// optionalID reads a positive id from the query; empty means none.
func optionalID(c *gin.Context, name string) (int64, bool) {
	raw := c.Query(name)
	if raw == "" {
		return 0, true
	}
	n, err := strconv.ParseInt(raw, 10, 64)
	if err != nil || n < 1 {
		httpx.BadRequest(c, "invalid_"+name, name+": must be a positive id")
		return 0, false
	}
	return n, true
}

// day reads YYYY-MM-DD as the start of that day in Almaty (the platform's
// time zone); end=true gives the start of the next day, so "to" is inclusive.
func day(c *gin.Context, name string, end bool) (*time.Time, bool) {
	raw := c.Query(name)
	if raw == "" {
		return nil, true
	}
	t, err := time.ParseInLocation("2006-01-02", raw, almaty)
	if err != nil || t.Year() < 2000 || t.Year() > 2100 {
		httpx.BadRequest(c, "invalid_"+name, name+": expected YYYY-MM-DD")
		return nil, false
	}
	if end {
		t = t.AddDate(0, 0, 1)
	}
	return &t, true
}

// Asia/Almaty has been UTC+5 all year since 2024; a fixed zone needs no tzdata in the image.
var almaty = time.FixedZone("Asia/Almaty", 5*60*60)

var auditActionPattern = regexp.MustCompile(`^[a-z_]+(\.[a-z_]+)+$`)

func (h *Handler) audit(c *gin.Context) {
	var f AuditFilter
	var ok bool
	if f.Page, ok = page(c); !ok {
		return
	}
	if f.Source, ok = oneOf(c, "source", SourceSecurity, SourceVerification, SourceCatalog, SourceOffers); !ok {
		return
	}
	f.Action = c.Query("action")
	if f.Action != "" && (len(f.Action) > 64 || !auditActionPattern.MatchString(f.Action)) {
		httpx.BadRequest(c, "invalid_action", "action: unknown format")
		return
	}
	if f.UserID, ok = optionalID(c, "user"); !ok {
		return
	}
	if f.Company, ok = optionalID(c, "company"); !ok {
		return
	}
	if f.From, ok = day(c, "from", false); !ok {
		return
	}
	if f.To, ok = day(c, "to", true); !ok {
		return
	}
	if f.From != nil && f.To != nil && !f.From.Before(*f.To) {
		httpx.BadRequest(c, "invalid_period", "from must not be after to")
		return
	}
	ctx := c.Request.Context()
	v, err := h.repo.audit(ctx, f)
	if err == nil {
		// Reading the journal is itself written, once per identical view a minute.
		filters := map[string]any{}
		for _, k := range []string{"source", "action", "user", "company", "from", "to"} {
			if q := c.Query(k); q != "" {
				filters[k] = q
			}
		}
		err = h.repo.logView(ctx, auth.Current(c).UserID, filters, f.Page)
	}
	h.respond(c, v, err)
}

func (h *Handler) auditActions(c *gin.Context) {
	v, err := h.repo.auditActions(c.Request.Context())
	h.respond(c, v, err)
}

func (h *Handler) settings(c *gin.Context) {
	ctx := c.Request.Context()
	var s Settings
	s.BackendVersion, s.Environment = h.info.Version, h.info.Environment
	s.Mail.Mode, s.Mail.Host, s.Mail.Port, s.Mail.TLS, s.Mail.DailyLimit =
		h.info.MailMode, h.info.MailHost, h.info.MailPort, h.info.MailTLS, h.info.DailyLimit
	s.SMS.Mode = h.info.SMSMode
	var err error
	if s.Migrations.Applied, s.Migrations.Expected, err = h.repo.migrationState(ctx, h.info.Migrations); err == nil {
		if h.info.Limiter != nil && s.Mail.Mode == delivery.ModeSMTP {
			s.Mail.SentToday, err = h.info.Limiter.Used(ctx, auth.EmailDailyKey)
		}
	}
	if err == nil {
		s.SASessions, err = h.repo.saSessions(ctx, auth.Current(c).SessionID)
	}
	h.respond(c, s, err)
}
