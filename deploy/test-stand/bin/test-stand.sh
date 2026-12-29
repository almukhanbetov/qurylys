#!/usr/bin/env bash
# The closed test stand on the VPS. Installed as /opt/qurylys-test/bin/test-stand.sh
# (root-owned, like production's bin). docs/test-stand.md.
#
#   test-stand.sh deploy <backend-ref> <frontend-ref>   pull, verify, back up, migrate, start
#   test-stand.sh rollback                              the images of the previous deploy
#   test-stand.sh status                                containers, images, memory
#   test-stand.sh start | stop                          stop keeps every container and the data
#   test-stand.sh memory [--watch]                      memory now; --watch: log it, and stop
#                                                       the stand if the host runs short (cron)
#   test-stand.sh backup                                pg_dump of the test database
#   test-stand.sh load-data                             first time: categories (SQL on stdin),
#                                                       310 templates, demo cards
#   test-stand.sh create-account <contact> <name>       an account without platform roles;
#                                                       the password is asked, never shown
#   test-stand.sh grant <contact> mrx|<permission>...   role mrx and catalog permissions
#   test-stand.sh logs [api|web|postgres]
#
# A ref is the full reference made by the test-stand workflow:
#   ghcr.io/almukhanbetov/qurylys-test-backend:<40-hex sha>@sha256:<64-hex digest>
# Only the test packages are accepted, only the Compose project qurylys-test is
# touched. Production (/opt/qurylys, project qurylys), KASPIGOODS and the system
# PostgreSQL are never touched: no `down -v`, no prune, no other project.

set -Eeuo pipefail
umask 077

readonly ROOT=/opt/qurylys-test
readonly PROJECT=qurylys-test
readonly COMPOSE_FILE=$ROOT/compose.test.yml
readonly STATE=$ROOT/state
readonly BACKUPS=$ROOT/backups
readonly LOCK_FILE=$STATE/deploy.lock
readonly HISTORY=$STATE/history.log
readonly MEMORY_LOG=$STATE/memory.log
readonly DB=qurylys_test

readonly BACKEND_REPO=ghcr.io/almukhanbetov/qurylys-test-backend
readonly FRONTEND_REPO=ghcr.io/almukhanbetov/qurylys-test-frontend

readonly API_READY_URL=http://127.0.0.1:18200/api/v1/ready
readonly WEB_URL=http://127.0.0.1:13200/icon.svg
readonly KEEP_BACKUPS=14
# Below this the stand stops itself so production keeps its memory (memory --watch).
readonly MIN_AVAILABLE_MB=250

log() { printf '%s %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$*" >&2; }
die() { log "ERROR: $*"; exit 1; }
trap 'log "ERROR: command failed at line $LINENO: $BASH_COMMAND"' ERR

# `compose exec -T` and `run -T` read stdin: every call gets /dev/null, except
# compose_in, used only where the input is meant for the container.
compose_in() {
  local env_file=$STATE/current.env
  [[ -f $env_file ]] || env_file=/dev/null
  docker compose --ansi never --progress plain -p "$PROJECT" --project-directory "$ROOT" -f "$COMPOSE_FILE" --env-file "$env_file" "$@"
}
compose() { compose_in "$@" </dev/null; }

acquire_lock() {
  mkdir -p "$STATE" "$BACKUPS"
  exec 9>"$LOCK_FILE"
  flock -w 300 9 || die "another test-stand command holds $LOCK_FILE"
}

record() { printf '%s %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$*" >> "$HISTORY"; }

# The env files are the stand's own: mode 600 and pointing at its own database.
check_env() {
  local f
  for f in "$ROOT/env/api.env" "$ROOT/env/postgres.env"; do
    [[ -f $f ]] || die "$f is missing (see docs/test-stand.md)"
    [[ $(stat -c %a "$f") == 600 ]] || die "$f must be mode 600"
  done
  grep -qE '^DATABASE_URL=postgres://[^@]+@postgres:5432/qurylys_test\?sslmode=disable$' "$ROOT/env/api.env" \
    || die "env/api.env: DATABASE_URL must point at the stand's own database postgres:5432/qurylys_test"
  grep -qE '^PUBLIC_SITE_URL=https://test\.qurylys-b2b\.kz$' "$ROOT/env/api.env" \
    || die "env/api.env: PUBLIC_SITE_URL must be https://test.qurylys-b2b.kz"
  ! grep -qE '^(CONTACT_DELIVERY|SMTP_[A-Z_]*)=' "$ROOT/env/api.env" \
    || die "env/api.env must not set CONTACT_DELIVERY or SMTP_*: the stand sends no mail"
}

# validate_ref <ref> <repo> -> the commit sha of the tag
validate_ref() {
  local ref=$1 repo=$2 re
  re="^${repo//./\\.}:([0-9a-f]{40})@sha256:[0-9a-f]{64}$"
  [[ $ref =~ $re ]] || die "image reference not allowed: '$ref' (expected $repo:<sha>@sha256:<digest>)"
  printf '%s\n' "${BASH_REMATCH[1]}"
}

pull_and_verify() {
  local ref=$1 sha=$2 rev
  timeout 600 docker pull -q "$ref" >/dev/null || die "pull failed: $ref"
  rev=$(docker image inspect --format '{{ index .Config.Labels "org.opencontainers.image.revision" }}' "$ref")
  [[ $rev == "$sha" ]] || die "$ref has revision label '$rev', expected $sha"
}

pg() { compose_in exec -T postgres sh -c 'exec psql -X -q -v ON_ERROR_STOP=1 -U "$POSTGRES_USER" -d '"$DB"' "$@"' psql "$@"; }

# Every data command first proves it talks to the stand's own database.
check_db() {
  [[ $(pg -At -c 'SELECT current_database()' </dev/null) == "$DB" ]] || die "not the test stand database"
}

backup() {
  local f=$BACKUPS/$DB-$(date -u +%Y%m%dT%H%M%SZ).dump
  compose ps --status running -q postgres | grep -q . || { log "postgres is not running: no backup"; return 0; }
  check_db
  compose exec -T postgres sh -c 'exec pg_dump -U "$POSTGRES_USER" -Fc '"$DB" > "$f.tmp"
  compose_in exec -T postgres pg_restore --list < "$f.tmp" > /dev/null || die "backup $f.tmp does not read back"
  mv "$f.tmp" "$f"; sha256sum "$f" > "$f.sha256"
  ls -1t "$BACKUPS"/*.dump | tail -n +$((KEEP_BACKUPS + 1)) | while read -r old; do rm -f "$old" "$old.sha256"; done
  log "backup: $f"
}

wait_http() {
  local url=$1 i
  for i in $(seq 36); do
    curl -fsS -o /dev/null -m 5 "$url" && return 0
    sleep 5
  done
  return 1
}

cmd_deploy() {
  [[ $# -eq 2 ]] || die "usage: deploy <backend-ref> <frontend-ref>"
  local backend=$1 frontend=$2 sha sha2
  sha=$(validate_ref "$backend" "$BACKEND_REPO")
  sha2=$(validate_ref "$frontend" "$FRONTEND_REPO")
  [[ $sha == "$sha2" ]] || die "backend and frontend are from different commits"
  acquire_lock
  check_env
  pull_and_verify "$backend" "$sha"
  pull_and_verify "$frontend" "$sha"
  printf 'BACKEND_IMAGE=%s\nFRONTEND_IMAGE=%s\nAPP_VERSION=%s\n' "$backend" "$frontend" "$sha" > "$STATE/next.env"
  [[ -f $STATE/current.env ]] && cp "$STATE/current.env" "$STATE/previous.env"
  mv "$STATE/next.env" "$STATE/current.env"
  compose up -d --wait postgres
  backup
  compose run --rm -T tool migrate up
  compose up -d --remove-orphans api web
  wait_http "$API_READY_URL" || die "API is not ready: $(compose ps api)"
  wait_http "$WEB_URL" || die "web is not answering: $(compose ps web)"
  record "deploy $sha"
  log "deployed $sha"
}

# The images of the previous deploy again. Migrations are not reversed: the
# test database keeps its schema (an older API must accept it, as on production).
cmd_rollback() {
  [[ -f $STATE/previous.env ]] || die "no previous deploy"
  local b f
  b=$(sed -n 's/^BACKEND_IMAGE=//p' "$STATE/previous.env"); f=$(sed -n 's/^FRONTEND_IMAGE=//p' "$STATE/previous.env")
  validate_ref "$b" "$BACKEND_REPO" >/dev/null; validate_ref "$f" "$FRONTEND_REPO" >/dev/null
  acquire_lock
  cp "$STATE/previous.env" "$STATE/current.env"
  compose up -d --remove-orphans api web
  wait_http "$API_READY_URL" && wait_http "$WEB_URL" || die "the previous release does not start: $(compose ps)"
  record "rollback $(sed -n 's/^APP_VERSION=//p' "$STATE/current.env")"
}

cmd_status() {
  compose ps --format 'table {{.Service}}\t{{.State}}\t{{.Status}}'
  [[ -f $STATE/current.env ]] && grep '^APP_VERSION=' "$STATE/current.env"
  cmd_memory
}

cmd_memory() {
  local avail ids
  avail=$(awk '/MemAvailable/{print int($2/1024)}' /proc/meminfo)
  ids=$(compose ps -q 2>/dev/null || true)
  if [[ $* == *--watch* ]]; then
    mkdir -p "$STATE"
    {
      printf '%s available=%sMiB' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$avail"
      [[ -n $ids ]] && docker stats --no-stream --format '{{.Name}}={{.MemUsage}}' $ids | tr -d ' ' | sed 's/^/ /' | tr -d '\n'
      [[ -n $ids ]] && docker inspect --format '{{.Name}}:oom={{.State.OOMKilled}},restarts={{.RestartCount}}' $ids | sed 's#^/# #' | tr -d '\n'
      echo
    } >> "$MEMORY_LOG"
    tail -n 20000 "$MEMORY_LOG" > "$MEMORY_LOG.tmp" && mv "$MEMORY_LOG.tmp" "$MEMORY_LOG"
    if (( avail < MIN_AVAILABLE_MB )) && [[ -n $ids ]]; then
      compose stop
      record "stopped: host memory available ${avail} MiB < ${MIN_AVAILABLE_MB} MiB"
      log "stopped the test stand: host memory available ${avail} MiB"
    fi
    return 0
  fi
  echo "host memory available: ${avail} MiB (the stand stops itself below ${MIN_AVAILABLE_MB} MiB)"
  [[ -n $ids ]] && docker stats --no-stream --format 'table {{.Name}}\t{{.MemUsage}}\t{{.CPUPerc}}' $ids
  [[ -n $ids ]] && docker inspect --format '{{.Name}} oom_killed={{.State.OOMKilled}} restarts={{.RestartCount}}' $ids
  return 0
}

cmd_load_data() {
  [[ ! -t 0 ]] || die "load-data reads the category SQL on stdin: scripts/categories-sql.sh all | ssh … load-data"
  # Read first: nothing else may consume the input.
  local sql out; sql=$(cat)
  grep -q '^INSERT INTO categories ' <<< "$sql" || die "stdin has no category SQL (scripts/categories-sql.sh all)"
  ! grep -vE '^(BEGIN;|COMMIT;|INSERT INTO categories .*;)$' <<< "$sql" | grep -q . || die "stdin is not the output of scripts/categories-sql.sh"
  acquire_lock
  check_env
  [[ -f $STATE/current.env ]] || die "deploy first"
  check_db
  [[ -f $STATE/data-loaded ]] && die "test data is already loaded ($(cat "$STATE/data-loaded"))"
  backup
  # The demo seed first: the approved tree then gives its categories the site's parents and names.
  compose run --rm -T tool seed
  pg <<< "$sql"
  # All 310 templates, drafts included (-allow-draft is refused only for APP_ENV=production; the tool runs as test).
  out=$(compose run --rm -T tool admin import-templates -allow-draft -apply 2>&1) || { printf '%s\n' "$out" | tail -20 >&2; die "template import failed: nothing written"; }
  grep -E '^(added|changed|unchanged|PROBLEMS)' <<< "$out" >&2 || true
  date -u +%Y-%m-%dT%H:%M:%SZ > "$STATE/data-loaded"
  record "load-data"
  log "test data loaded: categories, templates, demo cards"
}

check_contact() {
  [[ $1 =~ ^[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}$ ]] || die "contact must be an e-mail address"
}

cmd_create_account() {
  [[ $# -eq 2 ]] || die "usage: create-account <email> <full name>"
  [[ -t 0 ]] || die "create-account asks for the password: run it in a terminal"
  check_contact "$1"
  check_env; check_db
  local pw pw2
  read -rsp "Password for $1 (10-128 characters, not shown): " pw; echo >&2
  read -rsp "Again: " pw2; echo >&2
  [[ $pw == "$pw2" ]] || die "the passwords differ"
  printf '%s' "$pw" | compose_in run --rm -T tool admin create -plain -contact "$1" -name "$2"
  unset pw pw2
  record "create-account $1"
}

cmd_grant() {
  [[ $# -ge 2 ]] || die "usage: grant <email> mrx|catalog.moderate|catalog.categories|catalog.brands ..."
  local contact=$1 g; shift
  check_contact "$contact"
  for g in "$@"; do
    [[ $g =~ ^(mrx|catalog\.moderate|catalog\.categories|catalog\.brands)$ ]] || die "not allowed here: $g (SA is not granted on the test stand)"
  done
  check_env; check_db
  [[ $(pg -At -v contact="$contact" <<< "SELECT count(*) FROM users WHERE email = :'contact';") == 1 ]] \
    || die "no account $contact: create-account first"
  for g in "$@"; do
    if [[ $g == mrx ]]; then
      pg -v contact="$contact" <<'SQL'
INSERT INTO platform_roles (user_id, role) SELECT id, 'mrx' FROM users WHERE email = :'contact' ON CONFLICT DO NOTHING;
SQL
    else
      pg -v contact="$contact" -v perm="$g" <<'SQL'
INSERT INTO platform_permissions (user_id, permission) SELECT id, :'perm' FROM users WHERE email = :'contact' ON CONFLICT DO NOTHING;
SQL
    fi
    record "grant $contact $g"
  done
  log "granted to $contact: $*"
}

case ${1:-} in
  deploy) shift; cmd_deploy "$@" ;;
  rollback) cmd_rollback ;;
  status) cmd_status ;;
  start) acquire_lock; check_env; compose up -d --wait postgres api web; record start ;;
  stop) acquire_lock; compose stop; record stop ;;
  memory) shift; cmd_memory "$@" ;;
  backup) acquire_lock; backup ;;
  load-data) cmd_load_data ;;
  create-account) shift; cmd_create_account "$@" ;;
  grant) shift; cmd_grant "$@" ;;
  logs) compose logs --tail 200 "${2:-api}" ;;
  *) sed -n '2,25p' "$0"; exit 2 ;;
esac
