// Package router wires HTTP routes to module handlers.
package router

import (
	"database/sql"
	"io/fs"
	"log/slog"
	"net/http"

	"github.com/gin-gonic/gin"

	"github.com/qurylys/qurylys/backend/internal/admin"
	"github.com/qurylys/qurylys/backend/internal/auth"
	"github.com/qurylys/qurylys/backend/internal/brands"
	"github.com/qurylys/qurylys/backend/internal/cards"
	"github.com/qurylys/qurylys/backend/internal/catalog"
	"github.com/qurylys/qurylys/backend/internal/catalogadmin"
	"github.com/qurylys/qurylys/backend/internal/categories"
	"github.com/qurylys/qurylys/backend/internal/companies"
	"github.com/qurylys/qurylys/backend/internal/config"
	"github.com/qurylys/qurylys/backend/internal/delivery"
	productdetails "github.com/qurylys/qurylys/backend/internal/details"
	"github.com/qurylys/qurylys/backend/internal/health"
	"github.com/qurylys/qurylys/backend/internal/httpx"
	"github.com/qurylys/qurylys/backend/internal/images"
	"github.com/qurylys/qurylys/backend/internal/locations"
	"github.com/qurylys/qurylys/backend/internal/middleware"
	"github.com/qurylys/qurylys/backend/internal/offers"
	"github.com/qurylys/qurylys/backend/internal/products"
	"github.com/qurylys/qurylys/backend/internal/ratelimit"
	"github.com/qurylys/qurylys/backend/internal/roles"
	"github.com/qurylys/qurylys/backend/internal/selleroffers"
	"github.com/qurylys/qurylys/backend/internal/suppliers"
	"github.com/qurylys/qurylys/backend/internal/templates"
	"github.com/qurylys/qurylys/backend/internal/verification"
	"github.com/qurylys/qurylys/backend/migrations"
)

func New(cfg config.Config, db *sql.DB, log *slog.Logger, sender delivery.Sender) *gin.Engine {
	if cfg.IsProduction() {
		gin.SetMode(gin.ReleaseMode)
	}

	r := gin.New()
	// Nginx is the only proxy in front of the API (private Docker network).
	_ = r.SetTrustedProxies([]string{"127.0.0.1", "10.0.0.0/8", "172.16.0.0/12", "192.168.0.0/16"})
	r.Use(middleware.Recovery(log), middleware.RequestLogger(log), middleware.CORS(cfg.CORSAllowedOrigins))

	r.NoRoute(func(c *gin.Context) {
		httpx.Error(c, http.StatusNotFound, "route_not_found", "Route not found")
	})

	v1 := r.Group("/api/v1", middleware.CSRF(cfg.CORSAllowedOrigins))
	health.NewHandler(db, log).Register(v1)
	categoriesHandler := categories.NewHandler(categories.NewService(categories.NewRepository(db)), log)
	categoriesHandler.Register(v1)
	products.NewHandler(products.NewService(products.NewRepository(db)), log).Register(v1)
	offersHandler := offers.NewHandler(offers.NewService(offers.NewRepository(db)), log)
	offersHandler.Register(v1)
	suppliers.NewHandler(suppliers.NewRepository(db), log).Register(v1)
	locations.NewHandler(locations.NewRepository(db), log).Register(v1)

	limiter := ratelimit.New(db)
	// Links in mail (activation, password reset, email change) are built on
	// PUBLIC_SITE_URL; without it the SA cannot invite people (links_unavailable).
	authService := auth.NewService(auth.NewRepository(db), sender, limiter, log, cfg.EmailDailyLimit).WithSite(cfg.PublicSiteURL)
	authHandler := auth.NewHandler(authService, log, cfg.IsProduction())
	authHandler.Register(v1)
	companies.NewHandler(companies.NewService(companies.NewRepository(db), limiter), log).Register(v1, authHandler.RequireUser)
	verificationHandler := verification.NewHandler(verification.NewService(verification.NewRepository(db), limiter, sender, log), log)
	verificationHandler.Register(v1, authHandler.RequireUser, authHandler.RequireRole(auth.RoleMRX))
	// SA: the same requests, read-only; decisions stay with MRX.
	verificationHandler.RegisterSA(v1, authHandler.RequireUser, authHandler.RequireRole(auth.RoleSA))

	productdetails.Register(v1)
	images.NewHandler(db, limiter, log).Register(v1, authHandler.RequireUser, authHandler.OptionalUser)
	catalog.NewHandler(catalog.NewService(catalog.NewRepository(db), limiter), log).
		Register(v1, authHandler.RequireUser, authHandler.RequirePermission(auth.PermCatalogModerate))

	// Closed (wholesale) prices: only for the selected verified buyer company (N1).
	offersHandler.RegisterPrices(v1, authHandler.RequireUser)

	selleroffers.NewHandler(selleroffers.NewService(selleroffers.NewRepository(db), limiter), log).
		Register(v1, authHandler.RequireUser)

	// Administration: each section has its own permission; none follows from a role.
	admin.NewHandler(admin.NewRepository(db), log, adminInfo(cfg, limiter)).
		WithManager(admin.NewManager(db, authService, limiter)).
		Register(v1, authHandler.RequireUser, authHandler.RequireRole(auth.RoleSA))
	templates.NewHandler(templates.NewRepository(db), log).Register(v1, authHandler.RequireUser)
	categoriesHandler.RegisterAdmin(v1, authHandler.RequireUser, authHandler.RequirePermission(auth.PermCatalogCategories))
	brandsHandler := brands.NewHandler(brands.NewService(brands.NewRepository(db), limiter), log)
	brandsHandler.RegisterPublic(v1)
	brandsHandler.Register(v1, authHandler.RequireUser,
		authHandler.RequirePermission(auth.PermCatalogBrands),
		authHandler.RequireAnyPermission(auth.PermCatalogBrands, auth.PermCatalogModerate))
	roles.NewHandler(roles.NewRepository(db), log).Register(v1, authHandler.RequireUser, authHandler.RequireRole(auth.RoleSA))
	cards.NewHandler(cards.NewService(cards.NewRepository(db), limiter), log).
		Register(v1, authHandler.RequireUser, authHandler.RequirePermission(auth.PermCatalogModerate))
	// Catalog admin taken from KASPIGOODS (variant B): read-only in stage B1, for
	// the holders of any catalogue permission, as brands already allow.
	catalogadmin.NewHandler(catalogadmin.NewRepository(db), log).Register(v1, authHandler.RequireUser,
		authHandler.RequireAnyPermission(auth.PermCatalogModerate, auth.PermCatalogCategories, auth.PermCatalogBrands))

	return r
}

// adminInfo is the part of the configuration the SA settings page shows:
// never the SMTP user name or password, nor any connection string.
func adminInfo(cfg config.Config, limiter *ratelimit.Limiter) admin.Info {
	info := admin.Info{Version: cfg.AppVersion, Environment: cfg.AppEnv, MailMode: cfg.ContactDelivery,
		DailyLimit: cfg.EmailDailyLimit, SMSMode: "none", Limiter: limiter}
	if cfg.ContactDelivery == delivery.ModeSMTP {
		info.MailHost, info.MailPort, info.MailTLS = cfg.SMTP.Host, cfg.SMTP.Port, cfg.SMTP.TLS
	}
	if cfg.ContactDelivery == delivery.ModeLocal {
		info.SMSMode = "local"
	}
	if entries, err := fs.ReadDir(migrations.FS, "."); err == nil {
		for _, e := range entries {
			info.Migrations = append(info.Migrations, e.Name())
		}
	}
	return info
}
