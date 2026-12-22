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

check: check-backend check-frontend test ## Everything above

# --- Scripted checks and the test stand (scripts/, docs/development.md) --------
# Three levels: check-fast after a small change, test-* for the affected module,
# check-all once on the final commit. Results, logs, screenshots and reports go
# to .work/ (not in git); `make report` summarises them.
.PHONY: check-fast check-all test-backend test-frontend test-flutter test-sa test-visual visual-compare \
	test-flow test-migrations stand-up stand-down stand-status pg-up pg-down shots report clean-work \
	acceptance-up acceptance-templates stand-apk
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

acceptance-up: ## Acceptance stand: visual stand from scratch plus accounts, references and templates (marks it dirty)
	scripts/acceptance.sh up

acceptance-templates: ## Acceptance stand: load the current template JSON (draft included) and the new categories again
	scripts/acceptance.sh refresh-templates

stand-apk: ## Android test app "QURYLYS Стенд" for the stand (PORT=8193) into flutter/release/stand/
	scripts/stand-apk.sh $(or $(PORT),8193)

stand-up: ## Start the visual stand (FRESH=1: rebuild its database)
	scripts/stand.sh up $(if $(FRESH),--fresh)

stand-down: ## Stop the stand's API and web
	scripts/stand.sh down

stand-status: ## Stand state
	scripts/stand.sh status

pg-up: ## Throwaway PostgreSQL 16 and 17 from GHCR (127.0.0.1:55416, :55417)
	scripts/pg.sh up both

pg-down: ## Remove them
	scripts/pg.sh down both

shots: ## Screenshots ru/kk x desktop/phone: make shots PAGES='/,/catalog' [AS=sa]
	scripts/shots.sh --as $(or $(AS),guest) '$(PAGES)'

report: ## Report from the recorded results (.work/reports)
	scripts/report.sh

clean-work: ## Stop the stand and test containers, remove secrets (ALL=1: all of .work)
	scripts/clean.sh $(if $(ALL),--all)
