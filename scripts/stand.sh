#!/usr/bin/env bash
# The local visual-test stand of docs/testing/visual.md, built the same way
# every time: database qurylys_visual in the PostgreSQL 17 test container
# (scripts/pg.sh), migrations, seed, visual-stand.sql, the stand users in the
# order the reference snapshots were taken, visual-cabinet.sql, the limits
# cleaner role; then the API (:8193) and the production build of Next.js
# (:3193). Never against a shared database or the VPS.
#
#   scripts/stand.sh up [--fresh]   build if needed and start (--fresh: new database)
#   scripts/stand.sh down           stop API and web (the database stays until pg.sh down)
#   scripts/stand.sh status
#   scripts/stand.sh env            print `source` line for the stand variables
#
# Random passwords are made at build time and kept only in WORK/stand/env
# (mode 600) for the tests: VISUAL_PASSWORD, VISUAL_OUTBOX, VISUAL_DATABASE_URL.
# After scripts/flow.sh the stand holds extra data and the visual suite is
# refused until `up --fresh` (WORK/stand/dirty).
source "$(dirname "$0")/lib.sh"

S=$WORK/stand
API_PORT=8193 WEB_PORT=3193
mkdir -p "$S" && chmod 700 "$S"

alive() { [[ -f $S/$1.pid ]] && kill -0 "$(cat "$S/$1.pid")" 2>/dev/null; }
healthy() {
  curl -sf -o /dev/null "http://127.0.0.1:$API_PORT/api/v1/health" && curl -sf -o /dev/null "http://localhost:$WEB_PORT/"
}

chromium() {
  # The snapshots were taken with the headless shell of Playwright build 1234 (visual.md).
  local c
  for c in "${PLAYWRIGHT_CHROMIUM_PATH:-}" "$HOME"/.cache/ms-playwright/chromium_headless_shell-1234/chrome-headless-shell-linux64/chrome-headless-shell; do
    [[ -n $c && -x $c ]] && { echo "$c"; return; }
  done
}

build_db() {
  local db admin
  db=$("$SCRIPTS_DIR/pg.sh" url 17 qurylys_visual)
  admin=$("$SCRIPTS_DIR/pg.sh" url 17 postgres)
  ( umask 077
    cat >"$S/env" <<EOF
export DATABASE_URL='$db'
export VISUAL_PASSWORD='$(openssl rand -hex 12)'
export CLEANER_PASSWORD='$(openssl rand -hex 24)'
export VISUAL_OUTBOX='$S/outbox/outbox.jsonl'
export PLAYWRIGHT_CHROMIUM_PATH='$(chromium)'
EOF
    echo "export VISUAL_DATABASE_URL=\"postgres://qurylys_visual_cleaner:\$CLEANER_PASSWORD@127.0.0.1:55417/qurylys_visual?sslmode=disable\"" >>"$S/env" )
  # shellcheck disable=SC1091
  source "$S/env"
  rm -rf "$S/outbox" "$S/dirty"; mkdir -p "$S/outbox"
  psql -q "$admin" -c 'DROP DATABASE IF EXISTS qurylys_visual WITH (FORCE)' -c 'DROP ROLE IF EXISTS qurylys_visual_cleaner' -c 'CREATE DATABASE qurylys_visual'
  ( cd "$ROOT/backend" && go build -o "$S/bin/" ./cmd/migrate ./cmd/seed ./cmd/admin )
  local fx=$ROOT/frontend/e2e/fixtures
  "$S/bin/migrate" up >/dev/null
  "$S/bin/seed" >/dev/null
  psql -q -v ON_ERROR_STOP=1 "$DATABASE_URL" -f "$fx/visual-stand.sql" >/dev/null
  user() { printf '%s' "$VISUAL_PASSWORD" | "$S/bin/admin" create "$@" >/dev/null; }
  user -plain -contact cabinet-owner@visual.test -name "ТЕСТ Владелец"
  user -plain -contact cabinet-employee@visual.test -name "ТЕСТ Сотрудник"
  user -contact sa-test@visual.test -name "ТЕСТ Суперадмин"
  user -plain -contact sa-target@visual.test -name "ТЕСТ Пользователь"
  psql -q -v ON_ERROR_STOP=1 "$DATABASE_URL" -f "$fx/visual-cabinet.sql" >/dev/null
  psql -q -v ON_ERROR_STOP=1 -v pw="$CLEANER_PASSWORD" "$DATABASE_URL" <<'SQL'
CREATE ROLE qurylys_visual_cleaner LOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOINHERIT PASSWORD :'pw';
REVOKE ALL ON DATABASE qurylys_visual FROM PUBLIC;
GRANT CONNECT ON DATABASE qurylys_visual TO qurylys_visual_cleaner;
GRANT USAGE ON SCHEMA public TO qurylys_visual_cleaner;
GRANT SELECT, DELETE ON rate_limits TO qurylys_visual_cleaner;
COMMENT ON DATABASE qurylys_visual IS 'qurylys-visual-stand: local visual tests only';
SQL
  git -C "$ROOT" rev-parse HEAD >"$S/db.rev"
}

# The web build is reused while the frontend sources and the API address are
# the same (the marker lives in .next, which any other build replaces).
web_build() {
  local want
  want=$( { echo "api=http://localhost:$API_PORT/api/v1"; cd "$ROOT" && git ls-files -s frontend; git diff HEAD -- frontend; } | sha256sum | cut -c1-16)
  if [[ -f $ROOT/frontend/.next/qurylys-stand && $(cat "$ROOT/frontend/.next/qurylys-stand") == "$want" ]]; then
    log "web build is current"; return 0
  fi
  STEP_ARTIFACTS=frontend/.next step frontend-build none bash -c \
    "cd frontend && NEXT_PUBLIC_API_BASE_URL=http://localhost:$API_PORT/api/v1 npm run -s build"
  echo "$want" >"$ROOT/frontend/.next/qurylys-stand"
}

start() {
  # shellcheck disable=SC1091
  source "$S/env"
  if ! alive api; then
    ( cd "$ROOT/backend" && go build -o "$S/api" ./cmd/api )
    APP_ENV=development HTTP_ADDR=127.0.0.1:$API_PORT CORS_ALLOWED_ORIGINS=http://localhost:$WEB_PORT \
      PUBLIC_SITE_URL=http://localhost:$WEB_PORT CONTACT_DELIVERY=local CONTACT_LOCAL_DIR="$S/outbox" \
      setsid nohup "$S/api" >"$S/api.log" 2>&1 </dev/null & echo $! >"$S/api.pid"
  fi
  if ! alive web; then
    API_INTERNAL_URL=http://127.0.0.1:$API_PORT/api/v1 \
      setsid nohup bash -c "cd '$ROOT/frontend' && exec npx next start -p $WEB_PORT" >"$S/web.log" 2>&1 </dev/null &
    echo $! >"$S/web.pid"
  fi
  for _ in $(seq 60); do healthy && { log "stand ready: http://localhost:$WEB_PORT"; return 0; }; sleep 1; done
  die "stand did not start: $S/api.log, $S/web.log"
}

stop() {
  local p
  for p in web api; do
    if alive "$p"; then kill -- -"$(cat "$S/$p.pid")" 2>/dev/null || kill "$(cat "$S/$p.pid")" 2>/dev/null || true; fi
    rm -f "$S/$p.pid"
  done
  # A server left from an earlier run would keep the ports.
  for port in $API_PORT $WEB_PORT; do fuser -k "$port/tcp" >/dev/null 2>&1 || true; done
}

case ${1:-} in
  up)
    "$SCRIPTS_DIR/pg.sh" up 17
    fresh=0; [[ ${2:-} == --fresh ]] && fresh=1
    [[ -f $S/env ]] && psql -qAt "$("$SCRIPTS_DIR/pg.sh" url 17 postgres)" -c "SELECT 1 FROM pg_database WHERE datname = 'qurylys_visual'" | grep -q 1 || fresh=1
    if [[ $fresh == 1 ]]; then
      stop
      log "building the stand database"
      t=$(date +%s); ( build_db ); log "database ready ($(($(date +%s) - t)) s)"
    elif [[ $(cat "$S/db.rev" 2>/dev/null) != $(git -C "$ROOT" rev-parse HEAD) ]]; then
      log "note: the database was built at another commit; use --fresh after migration or fixture changes"
    fi
    web_build
    start ;;
  down) stop; log "stand stopped" ;;
  status)
    for p in api web; do alive "$p" && echo "$p: running (pid $(cat "$S/$p.pid"))" || echo "$p: stopped"; done
    [[ -f $S/dirty ]] && echo "data: changed by the functional flow; visual suite needs up --fresh" || echo "data: as built" ;;
  env) echo "source '$S/env'" ;;
  *) sed -n '2,18p' "$0"; exit 2 ;;
esac
