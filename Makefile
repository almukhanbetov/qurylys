# Short commands for local development. Run `make help` for the list.
# Backend targets load backend/.env; docker targets use the root .env.

SHELL := /bin/bash
COMPOSE     := docker compose
COMPOSE_DEV := docker compose -f compose.yml -f compose.dev.yml
LOAD_ENV    := set -a && source backend/.env && set +a
GO          := GOTOOLCHAIN=local go

.PHONY: help
help: ## Show available commands
	@grep -E '^[a-zA-Z0-9_-]+:.*?## ' $(MAKEFILE_LIST) | awk 'BEGIN {FS = ":.*?## "}; {printf "  \033[36m%-16s\033[0m %s\n", $$1, $$2}'

# --- Full stack in Docker -------------------------------------------------------
.PHONY: up down logs ps seed-docker
up: ## Build and start the whole stack behind Nginx (migrations run automatically)
	$(COMPOSE) up -d --build

down: ## Stop the stack (data volume is kept)
	$(COMPOSE) down

logs: ## Follow logs of all services
	$(COMPOSE) logs -f --tail=100

ps: ## Show service status
	$(COMPOSE) ps

seed-docker: ## Load demo data into the Docker database (manual step)
	$(COMPOSE) run --rm seed

# --- Host development -----------------------------------------------------------
.PHONY: outbox admin-create
outbox: ## Show the latest local test codes (API on the host)
	@$(LOAD_ENV) && tail -n 5 "$${CONTACT_LOCAL_DIR:-$${TMPDIR:-/tmp}/qurylys-outbox}/outbox.jsonl"

admin-create: ## Create an administrator: make admin-create CONTACT=... NAME="..." (password is asked)
	@$(LOAD_ENV) && read -rsp 'Password: ' P && echo && cd backend && printf '%s' "$$P" | $(GO) run ./cmd/admin create -contact "$(CONTACT)" -name "$(NAME)"

.PHONY: db-up db-down migrate-up migrate-down migrate-status seed api web
db-up: ## Start only PostgreSQL, published on 127.0.0.1:$POSTGRES_DEV_PORT
	$(COMPOSE_DEV) up -d --wait postgres

db-down: ## Stop PostgreSQL
	$(COMPOSE_DEV) stop postgres

migrate-up: ## Apply migrations to DATABASE_URL from backend/.env
	$(LOAD_ENV) && cd backend && $(GO) run ./cmd/migrate up

migrate-down: ## Roll back the last migration
	$(LOAD_ENV) && cd backend && $(GO) run ./cmd/migrate down

migrate-status: ## Show migration status
	$(LOAD_ENV) && cd backend && $(GO) run ./cmd/migrate status

seed: ## Load demo data into DATABASE_URL (idempotent)
	$(LOAD_ENV) && cd backend && $(GO) run ./cmd/seed

api: ## Run the API on the host (http://localhost:8081)
	$(LOAD_ENV) && cd backend && $(GO) run ./cmd/api

web: ## Run the Next.js dev server (http://localhost:3100)
	cd frontend && npm run dev

# --- Checks ---------------------------------------------------------------------
.PHONY: test-db test test-unit check-backend check-frontend check
test-db: ## (Re)create the empty test database qurylys_test
	$(COMPOSE_DEV) exec -T postgres sh -c 'dropdb -U "$$POSTGRES_USER" --if-exists qurylys_test && createdb -U "$$POSTGRES_USER" qurylys_test'

test-unit: ## Go unit tests (no database)
	cd backend && $(GO) test ./...

test: test-db ## Go unit + integration tests against TEST_DATABASE_URL
	$(LOAD_ENV) && cd backend && $(GO) test -count=1 ./...

check-backend: ## gofmt, vet, build
	cd backend && test -z "$$(gofmt -l .)" && $(GO) vet ./... && $(GO) build ./...

check-frontend: ## Lint, typecheck and production build of the frontend
	cd frontend && npm run lint && npm run typecheck && npm run build

.PHONY: check-templates templates-functional templates-review templates-import templates-plan templates-scaffold templates-accept templates-approve
TEMPLATES := python3 docs/plans/product-templates/tools
check-templates: ## Characteristics templates: format, conditions, match with the PDF drafts and categories, content audit (Catalog 2.0 stage 8)
	cd backend && $(GO) test ./internal/templates
	$(TEMPLATES)/check-templates.py
	$(TEMPLATES)/prepare-templates.py plan
	$(CATALOG_V2)/audit.py

# Every template through the API (TestEveryTemplateFlow) in TEST_DATABASE_URL
# (taken from backend/.env when not set), then the browser and the Flutter
# hints against the same cases (Flutter when installed); the table of results
# goes to REPORT_DIR.
templates-functional: ## Every template through the API in the test database; report in REPORT_DIR
	$(TEMPLATES)/check-templates.py
	@d="$${REPORT_DIR:-$${TMPDIR:-/tmp}/qurylys-templates}"; mkdir -p "$$d"; : >"$$d/cases.json"; : >"$$d/report.md"; \
	if [ -z "$$TEST_DATABASE_URL" ]; then $(LOAD_ENV); fi; \
	(cd backend && TEMPLATE_REPORT="$$d/report.md" TEMPLATE_CASES="$$d/cases.json" $(GO) test -count=1 -run '^TestEveryTemplateFlow$$' ./internal/router); code=$$?; \
	if [ -s "$$d/cases.json" ]; then (cd frontend && TEMPLATE_CASES="$$d/cases.json" node --test --experimental-strip-types src/lib/characteristics-templates.test.ts) || code=1; fi; \
	fl="$${FLUTTER_BIN:-$$(test -x $$HOME/snap/flutter/common/flutter/bin/flutter && echo $$HOME/snap/flutter/common/flutter/bin/flutter || command -v flutter)}"; \
	if [ -s "$$d/cases.json" ] && [ -n "$$fl" ]; then (cd flutter && TEMPLATE_CASES="$$d/cases.json" "$$fl" test test/core/template_cases_test.dart) || code=1; \
	elif [ -s "$$d/cases.json" ]; then echo "Flutter hints: skipped, no flutter (FLUTTER_BIN)"; fi; \
	echo "report: $$d/report.md"; exit $$code

# Catalog 2.0: the templates of schema 1 (CATALOG_V1_REF, the last commit before
# the conversion) against the files of schema 2. Only approved changes may differ
# (docs/plans/catalog-2.0/README.md, sections 2 and 9).
.PHONY: catalog-v2-v1 catalog-v2-convert catalog-v2-compare
CATALOG_V1_REF ?= 1ba263f
CATALOG_V2 := python3 -I docs/plans/catalog-2.0/tools
catalog-v2-v1:
	@rm -rf .work/catalog-v1 && mkdir -p .work/catalog-v1 && git archive $(CATALOG_V1_REF) backend/internal/templates/data | tar -x -C .work/catalog-v1
catalog-v2-convert: catalog-v2-v1 ## Rebuild data/ of schema 2 from the schema-1 files of CATALOG_V1_REF (overwrites data/)
	$(CATALOG_V2)/convert.py .work/catalog-v1/backend/internal/templates/data .work/catalog-v2-data
	rm -rf backend/internal/templates/data && cp -r .work/catalog-v2-data backend/internal/templates/data
catalog-v2-compare: catalog-v2-v1 ## Templates of schema 1 and 2 field by field; report docs/plans/catalog-2.0/compare.md
	$(CATALOG_V2)/compare.py .work/catalog-v1/backend/internal/templates/data backend/internal/templates/data docs/plans/catalog-2.0/compare.md

templates-review: ## Rewrite the list of templates and the review pages (review/) for the customer's approval
	$(TEMPLATES)/check-templates.py --write
	$(TEMPLATES)/prepare-templates.py plan --write
	$(TEMPLATES)/review-pages.py
	$(CATALOG_V2)/audit.py --write

templates-plan: ## Rewrite the plan of the remaining PDF templates
	$(TEMPLATES)/prepare-templates.py plan --write

templates-scaffold: ## Start templates from the PDF drafts: NO="2 3"
	$(TEMPLATES)/prepare-templates.py scaffold $(NO)

templates-accept: ## Move finished templates to the backend as drafts: NO="2 3"
	$(TEMPLATES)/prepare-templates.py accept $(NO)

templates-approve: ## Mark templates approved, after the customer has agreed: CODES="cement bricks"
	$(TEMPLATES)/prepare-templates.py approve $(CODES)

templates-import: ## Load templates into the local DATABASE_URL: dry run, APPLY=1 writes, CODES="cement bricks" for some
	$(LOAD_ENV) && cd backend && $(GO) run ./cmd/admin import-templates -allow-draft $(if $(CODES),-only "$(CODES)") $(if $(APPLY),-apply)

check: check-backend check-frontend test ## Everything above

# --- Scripted checks and the test stand (scripts/, docs/development.md) --------
# Three levels: check-fast after a small change, test-* for the affected module,
# check-all once on the final commit. Results, logs, screenshots and reports go
# to .work/ (not in git); `make report` summarises them.
.PHONY: check-fast check-all test-backend test-frontend test-flutter test-flutter-integration test-sa test-visual visual-compare \
	test-flow test-migrations stand-up stand-down stand-status pg-up pg-down shots report clean-work \
	acceptance-up acceptance-down acceptance-status acceptance-backup acceptance-templates stand-apk stand-phone k2a-up k2a-down k2a-status k2a-apk k2a-phone admin-up admin-down admin-status admin-walk perf-load perf-bench perf-ab perf-down prod-diagnose prod-rehearsal prod-rehearsal-selftest prod-rollback-check
PG ?= 17
check-fast: ## Fast level: only what changed against origin/main (Go, frontend, Flutter)
	scripts/check-fast.sh

check-all: ## Full acceptance of the final commit: PG16+PG17, frontend, Flutter*, visual x2, SA flow, migrations*, report
	scripts/check-all.sh

test-backend: ## Backend tests: make test-backend PG=16|17|both PKG=./internal/router RUN=TestSA
	scripts/test-backend.sh --pg $(PG) $(if $(PKG),--pkg $(PKG)) $(if $(RUN),--run '$(RUN)')

test-frontend: ## Frontend lint, typecheck, unit tests (BUILD=1: also next build)
	scripts/test-frontend.sh $(if $(BUILD),--build)

test-flutter: ## Flutter as in CI: format, l10n, analyze, unit and widget tests
	scripts/test-flutter.sh

test-flutter-integration: ## Flutter integration tests against a real backend, as CI flutter-integration (PostgreSQL 16 test container, API :8381)
	scripts/test-flutter-integration.sh

test-sa: ## SA module: its integration tests on PostgreSQL $(PG) and the SA functional flow
	scripts/test-backend.sh --pg $(PG) --pkg ./internal/router --run 'TestSA|TestSuperAdmin|TestAdmin|TestAuthLinks'
	scripts/flow.sh

test-visual: ## Visual suite on the stand (TIMES=2 for two runs in a row)
	scripts/visual.sh run --times $(or $(TIMES),1)

visual-compare: ## Fresh snapshots vs references: before/after/diff in .work/visual/compare (references untouched)
	scripts/visual.sh compare

test-flow: ## SA functional flow on the stand (changes the stand data)
	scripts/flow.sh

test-migrations: ## New migrations on copies of the stand DB: up, down to origin/main, up; data compared
	scripts/migrations.sh

acceptance-up: ## Persistent manual-acceptance stand (:3193, API :8193): built once, then only started; rebuild: scripts/acceptance.sh rebuild
	scripts/acceptance.sh up

acceptance-down: ## Stop its API and site (the database keeps running)
	scripts/acceptance.sh down

acceptance-status: ## Its container, processes and latest backups
	scripts/acceptance.sh status

prod-diagnose: ## Read-only state of production (versions, containers, counts, backups, template categories)
	scripts/prod-diagnose.sh

prod-rehearsal-selftest: ## Guards and tools of the rehearsal on a copy of the acceptance stand backup (the stand is not touched)
	scripts/prod-rehearsal.sh selftest

prod-rollback-check: ## Rollback after the template import with the running release, on a copy of the acceptance stand backup (the copy is removed after)
	scripts/prod-rehearsal.sh rollback; code=$$?; scripts/prod-rehearsal.sh clean; exit $$code

prod-rehearsal: ## Release rehearsal on a local copy of production (PROD_DUMP_ALLOWED=yes only with permission; the copy is removed after)
	scripts/prod-rehearsal.sh fetch
	scripts/prod-rehearsal.sh run; code=$$?; scripts/prod-rehearsal.sh clean; exit $$code

acceptance-backup: ## Dump its database to .work/accept/backups
	scripts/acceptance.sh backup

acceptance-templates: ## Acceptance stand: load the current template JSON (draft included) and the new categories again
	scripts/acceptance.sh refresh-templates

stand-apk: ## Android test app "QURYLYS Стенд" for the acceptance stand (PORT=8193) into flutter/release/stand/
	scripts/stand-apk.sh $(or $(PORT),8193)

stand-phone: ## Install the stand app on the phone connected by USB and connect it to the acceptance stand (APK=…: another build)
	scripts/stand-phone.sh $(APK)

k2a-up: ## Second acceptance stand for K2A (:3393, API :8393, own database :55617); the acceptance stand is not touched
	STAND=k2a scripts/acceptance.sh up

k2a-down: ## Stop its API and site (the database keeps running)
	STAND=k2a scripts/acceptance.sh down

k2a-status: ## Its container and processes
	STAND=k2a scripts/acceptance.sh status

k2a-apk: ## Android test app "QURYLYS K2A" (…stand.k2a) for it, beside the regular and the stand app
	STAND_NAME=k2a scripts/stand-apk.sh 8393

k2a-phone: ## Install "QURYLYS K2A" on the phone by USB and connect it to the K2A stand
	STAND_NAME=k2a scripts/stand-phone.sh $(APK)

admin-up: ## Catalog admin stand (variant B): site :3493/account/catalog-admin, API :8493, own database :55717, all templates
	STAND=admin scripts/acceptance.sh up

admin-down: ## Stop its API and site (the database keeps running)
	STAND=admin scripts/acceptance.sh down

admin-status: ## Its container and processes
	STAND=admin scripts/acceptance.sh status

admin-walk: ## Catalog admin editor in a browser, by real keys and clicks (frontend/e2e-admin); the stand DB is saved first
	STAND=admin scripts/acceptance.sh walk $(GREP)

stand-up: ## Start the automatic visual stand :3293 (FRESH=1: rebuild its database)
	scripts/stand.sh up $(if $(FRESH),--fresh)

stand-down: ## Stop the stand's API and web
	scripts/stand.sh down

stand-status: ## Stand state
	scripts/stand.sh status

pg-up: ## Throwaway PostgreSQL 16 and 17 from GHCR (127.0.0.1:55416, :55417)
	scripts/pg.sh up both

pg-down: ## Remove them
	scripts/pg.sh down both

perf-load: ## Load check database (own PostgreSQL 16 on a volume): N=100000 synthetic cards
	scripts/perf.sh load $(or $(N),100000)

perf-bench: ## Timing, facet counts, 8 clients, EXPLAIN (ANALYZE, BUFFERS) and regressions on it: .work/perf/
	scripts/perf.sh bench && scripts/perf.sh explain >/dev/null && scripts/perf.sh regress

perf-ab: ## Interleaved A/B timing of API binaries on the loaded data: make perf-ab BINS='before=.work/perf/bin/api-before after=.work/perf/bin/api'
	scripts/perf.sh ab $(BINS)

perf-down: ## Remove the load check database and its volume
	scripts/perf.sh down

shots: ## Screenshots ru/kk x desktop/phone: make shots PAGES='/,/catalog' [AS=sa]
	scripts/shots.sh --as $(or $(AS),guest) '$(PAGES)'

report: ## Report from the recorded results (.work/reports)
	scripts/report.sh

clean-work: ## Stop the visual stand and test containers, remove its secrets (ALL=1: all of .work but .work/accept)
	scripts/clean.sh $(if $(ALL),--all)
