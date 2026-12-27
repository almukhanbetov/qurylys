#!/usr/bin/env bash
# Load check of the catalogue search and characteristic filters (Catalog 2.0,
# stage 7) on synthetic cards. Its own PostgreSQL 16 (the production version,
# libc C.UTF-8) with data on a docker volume, not tmpfs: a million cards do not
# fit in memory. Never the stand, the test containers or a shared database.
#
#   scripts/perf.sh up              start the container (127.0.0.1:55516)
#   scripts/perf.sh load N          fresh database qurylys_perf with N synthetic cards
#   scripts/perf.sh bench [NAME]    run the API on it and time the queries (WORK/perf/NAME)
#   scripts/perf.sh explain NAME    EXPLAIN (ANALYZE, BUFFERS) of the bench queries by auto_explain
#   PERF_API=bin scripts/perf.sh bench NAME  another API binary (e.g. the one before a change)
#   PERF_BEFORE=bin scripts/perf.sh same   old and new API give the same answers on this data
#   PERF_BEFORE=bin scripts/perf.sh compare N   all of it for a change with a migration: load N,
#                                   the last migration down (old binary timed) and up again (new
#                                   binary timed), data fingerprints, same answers, EXPLAIN, regress
#   scripts/perf.sh ab NAME=BIN …   interleaved timing of several API binaries on the loaded data
#                                   (search in small/mid/largest category, facets with several
#                                   filters) and the same answers from all (WORK/perf/CARDS-ab-NAMES.json)
#   scripts/perf.sh table [AFTER]   markdown tables before → after (or CARDS-AFTER) of every `compare`
#   scripts/perf.sh regress         existing catalogue behaviour on the large data (WORK/perf/regress.md)
#   scripts/perf.sh down            remove the container and its volume
#
# The synthetic cards (scripts/perf/synth.sql) are marked «ПЕРФ», live only in
# this database and are removed with it.
source "$(dirname "$0")/lib.sh"

N=qurylys-perf-pg16 VOL=qurylys-perf-pg16 PORT=55516 PASSWORD=perf-only-password
P=$WORK/perf
DB="postgres://qurylys:$PASSWORD@127.0.0.1:$PORT/qurylys_perf?sslmode=disable"
ADMIN_DB="postgres://qurylys:$PASSWORD@127.0.0.1:$PORT/postgres?sslmode=disable"
mkdir -p "$P/bin"

up() {
  docker ps --format '{{.Names}}' | grep -qx "$N" && return 0
  docker rm -f "$N" >/dev/null 2>&1 || true
  local ref; ref=$(image_ref postgres16)
  docker image inspect "$ref" >/dev/null 2>&1 || docker pull -q "$ref" >/dev/null
  # Default memory settings as a small VPS has them; auto_explain is loaded
  # per session only when `explain` asks for it.
  docker run -d --rm --name "$N" --shm-size=1g -p "127.0.0.1:$PORT:5432" -v "$VOL:/var/lib/postgresql/data" \
    -e POSTGRES_USER=qurylys -e POSTGRES_PASSWORD=$PASSWORD -e POSTGRES_DB=postgres \
    -e POSTGRES_INITDB_ARGS='--encoding=UTF8 --locale-provider=libc --locale=C.UTF-8' "$ref" \
    -c shared_buffers=512MB -c work_mem=4MB -c max_wal_size=4GB -c checkpoint_timeout=15min \
    -c logging_collector=off -c log_destination=stderr >/dev/null
  for _ in $(seq 60); do
    if docker exec "$N" psql -qAt -U qurylys -d postgres -h 127.0.0.1 -c 'SELECT 1' >/dev/null 2>&1; then
      log "perf PostgreSQL 16 ready on 127.0.0.1:$PORT"; return 0
    fi
    sleep 1
  done
  die "perf PostgreSQL did not start; docker logs $N"
}

load() {
  local n=${1:?load N}
  [[ $n =~ ^[0-9]+$ ]] || die "N is a number of cards"
  up
  ( cd "$ROOT/backend" && go build -o "$P/bin/" ./cmd/migrate ./cmd/seed ./cmd/admin ./cmd/api )
  psql -q "$ADMIN_DB" -c 'DROP DATABASE IF EXISTS qurylys_perf WITH (FORCE)' -c 'CREATE DATABASE qurylys_perf'
  export DATABASE_URL=$DB APP_ENV=development
  [[ $(psql -XAt "$DB" -c 'SELECT current_database()') == qurylys_perf ]] || die "not the perf database"
  "$P/bin/migrate" up >/dev/null
  "$P/bin/seed" >/dev/null # demo suppliers for the offers
  # The site's category tree and every template, as scripts/acceptance.sh does.
  python3 - "$ROOT/docs/plans/product-templates/categories.tsv" "$ROOT/docs/plans/product-templates/new-categories.tsv" <<'PY' | psql -q -v ON_ERROR_STOP=1 "$DB"
import csv, sys
q = lambda s: "'" + s.replace("'", "''") + "'"
rows = list(csv.DictReader(open(sys.argv[1]), delimiter='\t'))
by = {r['id']: r for r in rows}
print("BEGIN;")
for r in sorted(rows, key=lambda r: int(r['depth'])):
    parent = f"(SELECT id FROM categories WHERE slug = {q(by[r['parent_id']]['slug'])})" if r['parent_id'] else 'NULL'
    print(f"INSERT INTO categories (slug, name_ru, name_kk, parent_id) VALUES ({q(r['slug'])}, {q(r['name_ru'])}, {q(r['name_kk'])}, {parent}) ON CONFLICT (slug) DO NOTHING;")
for r in csv.DictReader(open(sys.argv[2]), delimiter='\t'):
    print(f"INSERT INTO categories (slug, name_ru, name_kk, parent_id, sort_order) SELECT {q(r['slug'])}, {q(r['name_ru'])}, {q(r['name_kk'])}, id, {int(r['sort_order'])} FROM categories WHERE slug = {q(r['parent_slug'])} ON CONFLICT (slug) DO NOTHING;")
print("COMMIT;")
PY
  local codes
  codes=$(cd "$ROOT/backend/internal/templates/data" && python3 -c '
import json, glob
print(",".join(c for c in sorted(json.load(open(f))["code"] for f in glob.glob("[0-9]*.json")) if c not in ("wall-materials", "blocks")))')
  "$P/bin/admin" import-templates -allow-draft -only "$codes" -apply | grep -E '^PROBLEMS' >&2 || true
  log "generating $n synthetic cards"
  local t0=$SECONDS
  psql -q -v ON_ERROR_STOP=1 -v n="$n" "$DB" -f "$SCRIPTS_DIR/perf/synth.sql"
  log "loaded $n cards in $((SECONDS - t0)) s; $(psql -XAt "$DB" -c "SELECT pg_size_pretty(pg_database_size('qurylys_perf'))")"
}

# The data fingerprint of deploy/sql/sa-stage2-integrity.sql without the version line.
# Plus every row of the catalogue tables: count and an order-free sum of row hashes.
fingerprint() {
  psql -XAt -F' | ' -v ON_ERROR_STOP=1 -f "$ROOT/deploy/sql/sa-stage2-integrity.sql" "$DB" | grep -v '^schema version'
  local t
  for t in products product_attribute_values product_attribute_options offers attribute_options template_attributes categories; do
    psql -XAt -F' | ' -v ON_ERROR_STOP=1 "$DB" -c "SELECT '$t', count(*), COALESCE(sum(('x' || left(md5(x::text), 15))::bit(60)::bigint::numeric), 0) FROM $t x"
  done
}

compare() {
  local n=${1:?compare N} before=${PERF_BEFORE:?PERF_BEFORE: the API binary before the change} t c
  load "$n"
  c=$((n + $(psql -XAt "$DB" -c "SELECT count(*) FROM products WHERE slug NOT LIKE 'perf-%'")))
  local d=$P/$c-migration; mkdir -p "$d"
  fingerprint >"$d/1-up.txt"
  psql -XAt "$DB" -c "SELECT indexname FROM pg_indexes WHERE indexname LIKE '%trgm%' ORDER BY 1" >"$d/1-up-indexes.txt"
  t=$SECONDS; "$P/bin/migrate" down >/dev/null; echo "down $((SECONDS - t)) s" >"$d/timing.txt"
  fingerprint >"$d/2-down.txt"
  psql -XAt "$DB" -c "SELECT indexname FROM pg_indexes WHERE indexname LIKE '%trgm%' ORDER BY 1" >"$d/2-down-indexes.txt"
  PERF_API=$before python3 "$SCRIPTS_DIR/perf/bench.py" bench "$DB" "$P" "$c-before"
  t=$SECONDS; "$P/bin/migrate" up >/dev/null; echo "up $((SECONDS - t)) s" >>"$d/timing.txt"
  fingerprint >"$d/3-up.txt"
  diff -q "$d/1-up.txt" "$d/2-down.txt" && diff -q "$d/1-up.txt" "$d/3-up.txt" || die "data changed by the migration: $d"
  log "migration down/up: data the same; $(tr '\n' ' ' <"$d/timing.txt")"
  python3 "$SCRIPTS_DIR/perf/bench.py" bench "$DB" "$P" "$c-after"
  PERF_BEFORE=$before python3 "$SCRIPTS_DIR/perf/bench.py" same "$DB" "$P" "$c-after"
  python3 "$SCRIPTS_DIR/perf/bench.py" explain "$DB" "$P" "$c-after" >/dev/null
  python3 "$SCRIPTS_DIR/perf/regress.py" "$DB" "$P" && cp "$P/regress.md" "$P/$c-after/regress.md"
}

case ${1:-} in
  compare) shift; compare "$@" ;;
  up) up ;;
  load) shift; load "$@" ;;
  bench | explain | same) shift_name=${2:-}; exec python3 "$SCRIPTS_DIR/perf/bench.py" "$1" "$DB" "$P" "$shift_name" ;;
  ab) shift; (($#)) || die "ab NAME=BIN …"
    exec python3 "$SCRIPTS_DIR/perf/ab.py" "$DB" "$P" "$P/$(psql -XAt "$DB" -c 'SELECT count(*) FROM products')-ab-$(printf '%s\n' "$@" | cut -d= -f1 | paste -sd-).json" "$@" ;;
  table) exec python3 "$SCRIPTS_DIR/perf/table.py" "$P" "${2:-after}" ;;
  regress) exec python3 "$SCRIPTS_DIR/perf/regress.py" "$DB" "$P" ;;
  down) docker rm -f "$N" >/dev/null 2>&1 || true; docker volume rm "$VOL" >/dev/null 2>&1 || true; log "perf database removed" ;;
  *) sed -n '2,23p' "$0"; exit 2 ;;
esac
