// Command admin manages super administrators (SA) and checks mail settings.
// It grants SA to the first account; afterwards an SA can also grant it in the
// cabinet. The last active SA can be neither revoked nor blocked.
//
//	admin create -contact <email|phone> -name "<full name>" [-plain]   # password on stdin; -plain: no SA (test stands)
//	admin grant  -contact <email|phone>                       # grant SA
//	admin revoke -contact <email|phone>                       # revoke SA
//	admin catalog-report                                      # read-only: what stage 3 will affect
//	admin test-email -contact <email>                         # sends one test message over SMTP
//	admin import-brands -file <brands.jsonl> [-apply] [-include-inactive]   # DIDAR brands, dry run by default
//	admin import-rollback -batch <id> [-apply]                # undo an applied import through its journal
//	admin import-report -batch <id>                           # counts and every row that was not added
//	admin load-references -list oked|tax-regimes|kato -file <list.csv> [-apply] [-deactivate-missing] [-allow-test]
//	                                                          # official ОКЭД, tax regime and КАТО lists, dry run by default
//	admin import-templates [-apply] [-allow-draft] [-only a,b] # characteristics templates built into this binary, dry run by default
//
// Applying or rolling back an import needs LEGACY_IMPORT_ENABLED=true
// (docs/migration/didar.md).
//
// The password is read from standard input and never from arguments, the
// environment or the repository.
package main

import (
	"context"
	"errors"
	"flag"
	"fmt"
	"io"
	"os"
	"strings"
	"time"

	"github.com/qurylys/qurylys/backend/internal/auth"
	"github.com/qurylys/qurylys/backend/internal/catalog"
	"github.com/qurylys/qurylys/backend/internal/config"
	"github.com/qurylys/qurylys/backend/internal/database"
	"github.com/qurylys/qurylys/backend/internal/delivery"
	"github.com/qurylys/qurylys/backend/internal/legacyimport"
	"github.com/qurylys/qurylys/backend/internal/references"
	"github.com/qurylys/qurylys/backend/internal/templates"
	"github.com/qurylys/qurylys/backend/internal/validate"
)

func main() {
	if err := run(os.Args[1:]); err != nil {
		fmt.Fprintln(os.Stderr, "admin:", err)
		os.Exit(1)
	}
}

func run(args []string) error {
	if len(args) == 0 {
		return errors.New("usage: admin create|grant|revoke|test-email -contact <email|phone> [-name <full name>] | catalog-report")
	}
	if args[0] == "catalog-report" {
		return catalogReport()
	}
	if args[0] == "import-templates" {
		return importTemplates(args[1:])
	}
	if strings.HasPrefix(args[0], "import-") {
		return legacyImport(args)
	}
	if args[0] == "load-references" {
		return loadReferences(args[1:])
	}
	fs := flag.NewFlagSet(args[0], flag.ContinueOnError)
	contact := fs.String("contact", "", "email or phone")
	name := fs.String("name", "", "full name (create)")
	plain := fs.Bool("plain", false, "create an account without SA (create)")
	if err := fs.Parse(args[1:]); err != nil {
		return err
	}
	kind, value, err := validate.Contact(*contact)
	if err != nil {
		return fmt.Errorf("-contact: %w", err)
	}
	if args[0] == "test-email" {
		return testEmail(kind, value)
	}
	dsn := os.Getenv("DATABASE_URL")
	if dsn == "" {
		return errors.New("DATABASE_URL is required")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 5*time.Minute)
	defer cancel()
	db, err := database.Open(ctx, dsn, database.PoolConfig{MaxOpenConns: 2})
	if err != nil {
		return err
	}
	defer db.Close()
	repo := auth.NewRepository(db)

	switch args[0] {
	case "create":
		full, err := validate.Text("full_name", *name, 120)
		if err != nil {
			return fmt.Errorf("-name: %w", err)
		}
		raw, err := io.ReadAll(io.LimitReader(os.Stdin, 4096))
		if err != nil {
			return err
		}
		password := strings.TrimRight(string(raw), "\r\n")
		if err := auth.CheckPassword(password, value); err != nil {
			return errors.New("password on stdin must be 10-128 characters and not a common one")
		}
		if *plain {
			id, err := repo.CreateUser(ctx, full, kind, value, auth.HashPassword(password))
			if err != nil {
				return err
			}
			fmt.Printf("admin: created account without platform roles, user id %d\n", id)
			return nil
		}
		id, err := repo.CreateSA(ctx, full, kind, value, auth.HashPassword(password))
		if err != nil {
			return err
		}
		fmt.Printf("admin: created super administrator, user id %d\n", id)
	case "grant", "revoke":
		if err := repo.SetSA(ctx, kind, value, args[0] == "grant"); err != nil {
			return err
		}
		fmt.Println("admin: done")
	default:
		return fmt.Errorf("unknown command %q", args[0])
	}
	return nil
}

func testEmail(kind, to string) error {
	if kind != validate.Email {
		return errors.New("-contact must be an email address")
	}
	cfg, err := config.Load()
	if err != nil {
		return err
	}
	if cfg.ContactDelivery != delivery.ModeSMTP {
		return fmt.Errorf("CONTACT_DELIVERY is %q, expected smtp", cfg.ContactDelivery)
	}
	m := delivery.Message{Channel: kind, To: to, Kind: delivery.KindTest, Locale: "ru"}
	if err := delivery.SendSMTP(context.Background(), cfg.SMTP, m); err != nil {
		return fmt.Errorf("not sent: %s", delivery.SafeReason(err))
	}
	fmt.Println("admin: the mail server accepted the message; check the inbox and spam")
	return nil
}

func catalogReport() error {
	dsn := os.Getenv("DATABASE_URL")
	if dsn == "" {
		return errors.New("DATABASE_URL is required")
	}
	ctx, cancel := context.WithTimeout(context.Background(), time.Minute)
	defer cancel()
	db, err := database.Open(ctx, dsn, database.PoolConfig{MaxOpenConns: 1})
	if err != nil {
		return err
	}
	defer db.Close()
	return catalog.Report(ctx, db, os.Stdout)
}

// legacyImport runs the DIDAR import commands. Without -apply nothing changes
// except the journal of the dry run.
func legacyImport(args []string) error {
	fs := flag.NewFlagSet(args[0], flag.ContinueOnError)
	file := fs.String("file", "", "JSON Lines input (import-brands)")
	batch := fs.Int64("batch", 0, "batch id (import-rollback, import-report)")
	apply := fs.Bool("apply", false, "write the changes; without it the run is a dry run")
	inactive := fs.Bool("include-inactive", false, "also import brands that are inactive in the source")
	if err := fs.Parse(args[1:]); err != nil {
		return err
	}
	dsn := os.Getenv("DATABASE_URL")
	if dsn == "" {
		return errors.New("DATABASE_URL is required")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 10*time.Minute)
	defer cancel()
	db, err := database.Open(ctx, dsn, database.PoolConfig{MaxOpenConns: 2})
	if err != nil {
		return err
	}
	defer db.Close()
	opt := legacyimport.Options{Apply: *apply, Enabled: os.Getenv("LEGACY_IMPORT_ENABLED") == "true", IncludeInactive: *inactive}

	var b *legacyimport.Batch
	switch args[0] {
	case "import-brands":
		if *file == "" {
			return errors.New("-file is required")
		}
		f, err := os.Open(*file)
		if err != nil {
			return err
		}
		defer f.Close()
		if b, err = legacyimport.ImportBrands(ctx, db, f, opt); err != nil {
			return err
		}
	case "import-rollback":
		if *batch < 1 {
			return errors.New("-batch is required")
		}
		if b, err = legacyimport.RollbackBrands(ctx, db, *batch, opt); err != nil {
			return err
		}
	case "import-report":
		if *batch < 1 {
			return errors.New("-batch is required")
		}
		return legacyimport.Report(ctx, db, *batch, os.Stdout)
	default:
		return fmt.Errorf("unknown command %q", args[0])
	}
	return legacyimport.Report(ctx, db, b.ID, os.Stdout)
}

// loadReferences loads a customer-provided list (docs/registration/company-registration.md).
func loadReferences(args []string) error {
	fs := flag.NewFlagSet("load-references", flag.ContinueOnError)
	list := fs.String("list", "", "oked, tax-regimes or kato")
	file := fs.String("file", "", "UTF-8 CSV with a header: code, name_kk, name_ru[, sort_order][, is_active]")
	apply := fs.Bool("apply", false, "write the changes (default: dry run)")
	deactivate := fs.Bool("deactivate-missing", false, "deactivate active codes that are not in the file")
	allowTest := fs.Bool("allow-test", false, "accept test rows (local stands only)")
	if err := fs.Parse(args); err != nil {
		return err
	}
	kind, err := references.ParseKind(*list)
	if err != nil {
		return err
	}
	if *file == "" {
		return errors.New("-file is required")
	}
	if *allowTest && os.Getenv("APP_ENV") == "production" {
		return errors.New("-allow-test is refused when APP_ENV=production")
	}
	dsn := os.Getenv("DATABASE_URL")
	if dsn == "" {
		return errors.New("DATABASE_URL is required")
	}
	f, err := os.Open(*file)
	if err != nil {
		return err
	}
	defer f.Close()
	ctx, cancel := context.WithTimeout(context.Background(), 10*time.Minute)
	defer cancel()
	db, err := database.Open(ctx, dsn, database.PoolConfig{MaxOpenConns: 2})
	if err != nil {
		return err
	}
	defer db.Close()
	rep, err := references.Load(ctx, db, kind, f, references.Options{Apply: *apply, DeactivateMissing: *deactivate, AllowTest: *allowTest})
	if rep != nil {
		rep.Write(os.Stdout)
	}
	if err == nil && len(rep.Problems) > 0 {
		err = errors.New("the file has problems")
	}
	return err
}

// importTemplates loads the characteristics templates embedded in the binary
// (docs/catalog.md, "Шаблоны характеристик").
func importTemplates(args []string) error {
	fs := flag.NewFlagSet("import-templates", flag.ContinueOnError)
	apply := fs.Bool("apply", false, "write the changes (default: dry run, everything is rolled back)")
	allowDraft := fs.Bool("allow-draft", false, "also load templates not approved by the customer (local stands only)")
	only := fs.String("only", "", "template codes separated by commas (default: all)")
	if err := fs.Parse(args); err != nil {
		return err
	}
	if *allowDraft && os.Getenv("APP_ENV") == "production" {
		return errors.New("-allow-draft is refused when APP_ENV=production")
	}
	dsn := os.Getenv("DATABASE_URL")
	if dsn == "" {
		return errors.New("DATABASE_URL is required")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 5*time.Minute)
	defer cancel()
	db, err := database.Open(ctx, dsn, database.PoolConfig{MaxOpenConns: 2})
	if err != nil {
		return err
	}
	defer db.Close()
	rep, err := templates.Import(ctx, db, templates.Files(), templates.Options{Apply: *apply, AllowDraft: *allowDraft,
		Only: strings.FieldsFunc(*only, func(r rune) bool { return r == ',' || r == ' ' })})
	if rep != nil {
		rep.Write(os.Stdout)
	}
	return err
}
