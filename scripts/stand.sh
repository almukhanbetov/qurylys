#!/usr/bin/env bash
# A local stand, built the same way every time: database qurylys_visual,
# migrations, seed, visual-stand.sql, the stand users in the order the
# reference snapshots were taken, visual-cabinet.sql, the limits cleaner role;
# then the API and the production build of Next.js. Never against a shared
# database or the VPS. Two stands, apart in everything (docs/development.md):
#
#   STAND=visual (default)  the automatic stand of docs/testing/visual.md for the
#       visual suite, flows and the migration rehearsal (check-all rebuilds it):
#       the PostgreSQL 17 test container (scripts/pg.sh, tmpfs, 127.0.0.1:55417),
#       API :8293, site :3293, files in WORK/stand.
#   STAND=accept  the manual-acceptance stand (scripts/acceptance.sh builds it):
#       its own PostgreSQL 17 container qurylys-accept-pg17 with data on the
#       volume qurylys-accept-pg17-data (127.0.0.1:55517, own password), API
#       :8193 (the stand APK), site :3193 (its own copy of the Next.js server),
#       files in WORK/accept. A rebuild needs ACCEPT_REBUILD=yes and first
#       dumps the database to WORK/accept/backups.
#   STAND=k2a  a second manual-acceptance stand built the same way, for one
#       stage under review while the acceptance stand keeps its data: container
#       qurylys-k2a-pg17 on the volume qurylys-k2a-pg17-data (127.0.0.1:55617),
#       API :8393 (the K2A test app), site :3393, files in WORK/k2a.
#   STAND=admin  the stand of the catalog admin (variant B, stages B1–B6), built
#       like the acceptance stand, with all templates: container
#       qurylys-admin-pg17 on the volume qurylys-admin-pg17-data
#       (127.0.0.1:55717), API :8493, site :3493, files in WORK/admin.
#
#   scripts/stand.sh up [--fresh]   build if needed and start (--fresh: new database)
#   scripts/stand.sh down           stop API and web (the database stays)
#   scripts/stand.sh status
#   scripts/stand.sh env            print `source` line for the stand variables
#
# Random passwords are made at build time and kept only in WORK/<stand>/env
# (mode 600) for the tests: VISUAL_PASSWORD, VISUAL_OUTBOX, VISUAL_DATABASE_URL,
# VISUAL_BASE_URL, VISUAL_API_URL. After scripts/flow.sh the visual stand holds
# extra data and the visual suite is refused until `up --fresh` (WORK/stand/dirty).
source "$(dirname "$0")/lib.sh"

KIND=${STAND:-visual}
case $KIND in
  visual) S=$WORK/stand API_PORT=8293 WEB_PORT=3293 PG_PORT=55417
    LABEL='qurylys-visual-stand: local visual tests only' ;;
  accept) S=$WORK/accept API_PORT=8193 WEB_PORT=3193 PG_PORT=55517
    LABEL='qurylys-acceptance-stand: manual acceptance only'
    ACC_N=qurylys-accept-pg17 ACC_VOL=qurylys-accept-pg17-data ;;
  k2a) S=$WORK/k2a API_PORT=8393 WEB_PORT=3393 PG_PORT=55617
    LABEL='qurylys-k2a-stand: manual acceptance of K2A only'
    ACC_N=qurylys-k2a-pg17 ACC_VOL=qurylys-k2a-pg17-data ;;
  admin) S=$WORK/admin API_PORT=8493 WEB_PORT=3493 PG_PORT=55717
    LABEL='qurylys-admin-stand: catalog admin development only'
    ACC_N=qurylys-admin-pg17 ACC_VOL=qurylys-admin-pg17-data ;;
  *) die "STAND is visual, accept, k2a or admin" ;;
esac
mkdir -p "$S" && chmod 700 "$S"

# The database server of the stand and its URLs.
pg_up() {
  if [[ $KIND == visual ]]; then "$SCRIPTS_DIR/pg.sh" up 17; return; fi
  local pwf=$S/pg-password ref
  if docker volume inspect "$ACC_VOL" >/dev/null 2>&1; then
    [[ -s $pwf ]] || die "volume $ACC_VOL exists but $pwf is missing: the database cannot be opened (docs/development.md, stands)"
  else
    ( umask 077; openssl rand -hex 24 >"$pwf" )
  fi
  if ! docker ps --format '{{.Names}}' | grep -qx "$ACC_N"; then
    if docker container inspect "$ACC_N" >/dev/null 2>&1; then
      docker start "$ACC_N" >/dev/null
    else
      ref=$(image_ref postgres17)
      docker image inspect "$ref" >/dev/null 2>&1 || docker pull -q "$ref" >/dev/null
      docker run -d --name "$ACC_N" --label qurylys.purpose=manual-acceptance --restart unless-stopped \
        -p "127.0.0.1:$PG_PORT:5432" -v "$ACC_VOL:/var/lib/postgresql/data" \
        -e POSTGRES_USER=qurylys -e POSTGRES_PASSWORD="$(cat "$pwf")" -e POSTGRES_DB=postgres \
        -e POSTGRES_INITDB_ARGS='--encoding=UTF8 --locale-provider=builtin --builtin-locale=C.UTF-8' "$ref" >/dev/null
    fi
  fi
  for _ in $(seq 60); do
    docker exec "$ACC_N" psql -qAt -U qurylys -d postgres -h 127.0.0.1 -c 'SELECT 1' >/dev/null 2>&1 && return 0
    sleep 1
  done
  die "acceptance PostgreSQL did not start; docker logs $ACC_N"
}
pg_url() {
  if [[ $KIND == visual ]]; then "$SCRIPTS_DIR/pg.sh" url 17 "$1"; return; fi
  echo "postgres://qurylys:$(cat "$S/pg-password")@127.0.0.1:$PG_PORT/$1?sslmode=disable"
}
db_exists() {
  psql -qAt "$(pg_url postgres)" -c "SELECT 1 FROM pg_database WHERE datname = 'qurylys_visual'" | grep -q 1
}

# Before the acceptance stand is rebuilt: an explicit yes and a dump of it.
guard_rebuild() {
  [[ $KIND != visual ]] && db_exists || return 0
  [[ ${ACCEPT_REBUILD:-} == yes ]] || die "the acceptance stand exists: rebuild only with ACCEPT_REBUILD=yes (scripts/acceptance.sh rebuild)"
  mkdir -p "$S/backups" && chmod 700 "$S/backups"
  local f; f=$S/backups/qurylys_visual-$(date +%Y%m%d-%H%M%S-%N).dump
  ( umask 077; docker exec "$ACC_N" pg_dump -U qurylys -Fc qurylys_visual >"$f" )
  log "acceptance stand saved before the rebuild: $f"
}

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
  db=$(pg_url qurylys_visual)
  admin=$(pg_url postgres)
  ( umask 077
    cat >"$S/env" <<EOF
export DATABASE_URL='$db'
export VISUAL_PASSWORD='$(openssl rand -hex 12)'
export CLEANER_PASSWORD='$(openssl rand -hex 24)'
export VISUAL_OUTBOX='$S/outbox/outbox.jsonl'
export PLAYWRIGHT_CHROMIUM_PATH='$(chromium)'
export VISUAL_BASE_URL='http://localhost:$WEB_PORT'
export VISUAL_API_URL='http://localhost:$API_PORT/api/v1'
EOF
    echo "export VISUAL_DATABASE_URL=\"postgres://qurylys_visual_cleaner:\$CLEANER_PASSWORD@127.0.0.1:$PG_PORT/qurylys_visual?sslmode=disable\"" >>"$S/env" )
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
  psql -q -v ON_ERROR_STOP=1 -v pw="$CLEANER_PASSWORD" -v label="$LABEL" "$DATABASE_URL" <<'SQL'
CREATE ROLE qurylys_visual_cleaner LOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOINHERIT PASSWORD :'pw';
REVOKE ALL ON DATABASE qurylys_visual FROM PUBLIC;
GRANT CONNECT ON DATABASE qurylys_visual TO qurylys_visual_cleaner;
GRANT USAGE ON SCHEMA public TO qurylys_visual_cleaner;
GRANT SELECT, DELETE ON rate_limits TO qurylys_visual_cleaner;
COMMENT ON DATABASE qurylys_visual IS :'label';
SQL
  git -C "$ROOT" rev-parse HEAD >"$S/db.rev"
}

# The web build is reused while the frontend sources and the API address are
# the same (the marker lives in .next, which any other build replaces).
web_build() {
  local want
  # New files not yet added to git count too (git ls-files -o).
  want=$( { echo "api=http://localhost:$API_PORT/api/v1"; cd "$ROOT" && git ls-files -s frontend; git diff HEAD -- frontend
    git ls-files -o --exclude-standard -z -- frontend | sort -z | xargs -0 -r sha256sum; } | sha256sum | cut -c1-16)
  if [[ -f $ROOT/frontend/.next/qurylys-stand && $(cat "$ROOT/frontend/.next/qurylys-stand") == "$want" ]]; then
    log "web build is current"; return 0
  fi
  STEP_ARTIFACTS=frontend/.next step frontend-build none bash -c \
    "cd frontend && NEXT_PUBLIC_API_BASE_URL=http://localhost:$API_PORT/api/v1 npm run -s build"
  echo "$want" >"$ROOT/frontend/.next/qurylys-stand"
}

# The acceptance stand serves its own copy of the standalone server, so a later
# build for the visual stand (another API address) does not change it.
web_copy() {
  local want; want=$(cat "$ROOT/frontend/.next/qurylys-stand")
  [[ -f $S/web/.next/qurylys-stand && $(cat "$S/web/.next/qurylys-stand") == "$want" ]] && return 0
  rm -rf "$S/web.new" && mkdir -p "$S/web.new"
  cp -a "$ROOT/frontend/.next/standalone/." "$S/web.new/"
  cp -a "$ROOT/frontend/.next/static" "$S/web.new/.next/static"
  cp -a "$ROOT/frontend/public" "$S/web.new/public"
  echo "$want" >"$S/web.new/.next/qurylys-stand"
  if alive web; then kill -- -"$(cat "$S/web.pid")" 2>/dev/null || true; rm -f "$S/web.pid"; fi
  rm -rf "$S/web" && mv "$S/web.new" "$S/web"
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
    if [[ $KIND != visual ]]; then
      API_INTERNAL_URL=http://127.0.0.1:$API_PORT/api/v1 PORT=$WEB_PORT HOSTNAME=127.0.0.1 \
        setsid nohup bash -c "cd '$S/web' && exec node server.js" >"$S/web.log" 2>&1 </dev/null &
    else
      API_INTERNAL_URL=http://127.0.0.1:$API_PORT/api/v1 \
        setsid nohup bash -c "cd '$ROOT/frontend' && exec npx next start -p $WEB_PORT" >"$S/web.log" 2>&1 </dev/null &
    fi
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
    pg_up
    fresh=0; [[ ${2:-} == --fresh ]] && fresh=1
    [[ -f $S/env ]] && db_exists || fresh=1
    if [[ $fresh == 1 ]]; then
      guard_rebuild
      stop
      log "building the stand database"
      t=$(date +%s); ( build_db ); log "database ready ($(($(date +%s) - t)) s)"
    elif [[ $(cat "$S/db.rev" 2>/dev/null) != $(git -C "$ROOT" rev-parse HEAD) ]]; then
      log "note: the database was built at another commit; use --fresh after migration or fixture changes"
    fi
    web_build
    if [[ $KIND != visual ]]; then web_copy; fi
    start ;;
  down) stop; log "stand stopped" ;;
  status)
    for p in api web; do alive "$p" && echo "$p: running (pid $(cat "$S/$p.pid"))" || echo "$p: stopped"; done
    [[ -f $S/dirty ]] && echo "data: changed by the functional flow; visual suite needs up --fresh" || echo "data: as built" ;;
  env) echo "source '$S/env'" ;;
  *) sed -n '2,27p' "$0"; exit 2 ;;
esac
