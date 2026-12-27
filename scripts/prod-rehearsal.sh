#!/usr/bin/env bash
# Rehearsal of the Catalog 2.0 release on a COPY of the production database,
# on this machine only (docs/plans/catalog-2.0/stage-10.md). The copy lives in
# its own throwaway PostgreSQL 16 container (GHCR image of ci/base-images, the
# version production runs, libc C.UTF-8, tmpfs, 127.0.0.1 only) and is removed
# after. Every program that opens the copy runs under `strace -e connect` with a
# clean environment: no SMTP settings, mail to a local folder; the report lists
# every connection it made. Output: counts, codes, timings, versions, table
# names — no row contents, no personal data, no secrets.
#
#   scripts/prod-rehearsal.sh fetch      # pg_dump over SSH, read only (needs PROD_DUMP_ALLOWED=yes)
#   scripts/prod-rehearsal.sh run        # the rehearsal on the fetched copy; report in WORK/prod-rehearsal/
#   scripts/prod-rehearsal.sh rollback   # the rollback after the template import, on a copy of the stand backup
#   scripts/prod-rehearsal.sh clean      # remove the container, the copy and its temporary files
#   scripts/prod-rehearsal.sh selftest   # the guards and the tools on a copy of the acceptance stand backup
#
# The dump holds personal data: fetch only with the customer's permission for
# that copy (WORK/prod-copy, mode 700). The read-only state of the server
# before it: scripts/prod-diagnose.sh (its last report gives the image of the
# running backend, OLD_REF).
source "$(dirname "$0")/lib.sh"
SSH_TARGET=${PROD_SSH:-qurylys@83.141.104.203}
SSH_PORT=${PROD_SSH_PORT:-22122}
C=$WORK/prod-copy
N=qurylys-prodcopy-pg16 PORT=55616 API_NEW=8693 API_OLD=8694 WEB=3693
TOOL=$SCRIPTS_DIR/tools/rehearsal.py
mkdir -p "$C" && chmod 700 "$C"

ms() { awk '{ printf "%d", $1 * 1000 }' /proc/uptime; } # monotonic: system clock changes do not matter
R=$C/report.md BLOCK=0
rep() { echo "$*" | tee -a "$R" >&2; }
ok() { rep "- ✔ $*"; }
bad() { rep "- ✘ $*"; BLOCK=$((BLOCK + 1)); }

pg_up() {
  local ref; ref=$(image_ref postgres16)
  docker image inspect "$ref" >/dev/null 2>&1 || docker pull -q "$ref" >/dev/null
  ( umask 077; openssl rand -hex 24 >"$C/pg-password" )
  docker rm -f "$N" >/dev/null 2>&1 || true
  docker run -d --rm --name "$N" --label qurylys.purpose=prod-rehearsal -p "127.0.0.1:$PORT:5432" --tmpfs /var/lib/postgresql/data \
    -e POSTGRES_USER=rehearsal -e POSTGRES_PASSWORD="$(cat "$C/pg-password")" -e POSTGRES_DB=postgres \
    -e POSTGRES_INITDB_ARGS='--encoding=UTF8 --locale-provider=libc --locale=C.UTF-8' "$ref" >/dev/null
  for _ in $(seq 60); do
    docker exec "$N" psql -qAt -U rehearsal -d postgres -h 127.0.0.1 -c 'SELECT 1' >/dev/null 2>&1 && return 0
    sleep 1
  done
  die "the copy's PostgreSQL did not start"
}
url() { echo "postgres://rehearsal:$(cat "$C/pg-password")@127.0.0.1:$PORT/$1?sslmode=disable"; }
q() { local db=$1; shift; psql -XAtq -v ON_ERROR_STOP=1 "$(url "$db")" "$@"; }
restore() { # restore DB FILE: a new database from a pg_dump -Fc archive, by pg_restore of the server's own version
  q postgres -c "DROP DATABASE IF EXISTS $1 WITH (FORCE)" -c "CREATE DATABASE $1"
  docker exec -i "$N" pg_restore -U rehearsal -h 127.0.0.1 -d "$1" --no-owner --no-privileges --exit-on-error <"$2"
}
# restore_sql DB FILE: an archive of a newer pg_dump (the acceptance stand runs 17): as SQL.
restore_sql() {
  q postgres -c "DROP DATABASE IF EXISTS $1 WITH (FORCE)" -c "CREATE DATABASE $1"
  pg_restore --no-owner --no-privileges -f - "$2" | grep -v '^SET transaction_timeout' | q "$1" >/dev/null
}
dump() { docker exec "$N" pg_dump -U rehearsal -h 127.0.0.1 -Fc --no-owner --no-privileges "$1" >"$2"; }
ver() { q "${1:-qurylys_prodcopy}" -c 'SELECT COALESCE(max(version_id), 0) FROM goose_db_version WHERE is_applied'; }

# fp DB NAME: number of rows and md5 of every table of the schema public.
fp() {
  q "$1" -F' | ' >"$C/fp-$2.txt" <<'SQL'
SELECT format('SELECT %L, count(*), md5(COALESCE(string_agg(x::text, %L ORDER BY x::text), %L)) FROM public.%I x', tablename, '|', '', tablename)
FROM pg_tables WHERE schemaname = 'public' AND tablename <> 'goose_db_version' ORDER BY tablename \gexec
SQL
}
# snapshot: the rows of production as fetched, in the schema snap of the copy.
snapshot() {
  q qurylys_prodcopy <<'SQL'
CREATE SCHEMA snap;
SELECT format('CREATE TABLE snap.%I AS TABLE public.%I', tablename, tablename)
FROM pg_tables WHERE schemaname = 'public' AND tablename <> 'goose_db_version' ORDER BY tablename \gexec
SQL
}
# kept LABEL: how many rows of production are changed or gone, table by table
# (the columns production has, compared as text; new rows are allowed).
kept() {
  local out=$C/kept-$1.txt
  q qurylys_prodcopy -F' | ' >"$out" <<'SQL'
SELECT format($f$SELECT %L, (SELECT count(*) FROM snap.%I), (SELECT count(*) FROM public.%I),
  (SELECT count(*) FROM (SELECT ROW(%s)::text FROM snap.%I EXCEPT ALL SELECT ROW(%s)::text FROM public.%I) d)$f$, t, t, t, cols, t, cols, t)
FROM (SELECT table_name AS t, string_agg(quote_ident(column_name), ', ' ORDER BY ordinal_position) AS cols
      FROM information_schema.columns WHERE table_schema = 'snap' GROUP BY table_name) s
WHERE to_regclass('public.' || quote_ident(t)) IS NOT NULL ORDER BY t \gexec
SQL
  local tables changed missing
  tables=$(wc -l <"$out")
  # rate_limits: counters of the limiter; shared keys (the daily mail limit) and
  # expired windows change with any work of the application, as on production.
  changed=$(awk -F' [|] ' '$4 > 0 && $1 != "rate_limits" { printf "%s %s; ", $1, $4 }' "$out")
  local limits; limits=$(awk -F' [|] ' '$1 == "rate_limits" { print $4 }' "$out")
  missing=$(q qurylys_prodcopy -c "SELECT count(*) FROM information_schema.tables s WHERE s.table_schema = 'snap' AND to_regclass('public.' || quote_ident(s.table_name)) IS NULL")
  if [[ -z $changed && $missing == 0 ]]; then ok "$1: rows of production kept in all $tables tables (0 changed or gone; rate_limits: ${limits:-0} limiter counters updated)"
  else bad "$1: rows of production changed or gone — ${changed:-none}; tables gone: $missing"; fi
}
same() { # same A B [ALLOW]: fingerprints equal (ALLOW: tables that may differ)
  local o; if o=$(python3 "$TOOL" cmp "$C/fp-$1.txt" "$C/fp-$2.txt" ${3:+--allow "$3"}); then ok "fingerprint $1 = $2 ($(head -1 <<<"$o"))"
  else bad "fingerprint $1 ≠ $2"; fi
  sed '1d; s/^/    /' <<<"$o" >>"$R"
}
migrate() { env -i PATH="$PATH" DATABASE_URL="$(url qurylys_prodcopy)" PGOPTIONS='-c lock_timeout=1000' MIGRATE_LOCK_WAIT=30s "$C/bin/migrate" "$@"; }

# Programs on the copy: clean environment, mail to a local folder, every connect() logged.
start() { # start NAME PORT BINARY...
  local name=$1 port=$2; shift 2
  mkdir -p "$C/outbox-$name"
  env -i PATH=/usr/local/bin:/usr/bin:/bin HOME="$C" APP_ENV=development HTTP_ADDR="127.0.0.1:$port" DATABASE_URL="$(url qurylys_prodcopy)" \
    CONTACT_DELIVERY=local CONTACT_LOCAL_DIR="$C/outbox-$name" PUBLIC_SITE_URL="http://127.0.0.1:$WEB" CORS_ALLOWED_ORIGINS="http://127.0.0.1:$WEB" \
    setsid strace -f -qq -e trace=connect -o "$C/strace-$name.log" "$@" >"$C/$name.log" 2>&1 </dev/null &
  echo $! >"$C/$name.pid"
  for _ in $(seq 60); do curl -sf -o /dev/null "http://127.0.0.1:$port/api/v1/health" && return 0; sleep 0.5; done
  bad "$name did not start (log stays in the copy folder until clean)"; return 1
}
# Every program on the copy runs as `setsid strace -o $C/strace-…`: stop each by
# the process group of its strace (setsid may fork, so the pid file is not it).
stop_all() {
  local p g
  for p in $(pgrep -f -- "strace -f -qq -e trace=connect -o $C/" || true); do
    g=$(ps -o pgid= -p "$p" | tr -d ' ') && [[ -n $g ]] && kill -- -"$g" 2>/dev/null || true
  done
  rm -f "$C"/*.pid
  for _ in $(seq 20); do pgrep -f -- "-o $C/strace-" >/dev/null || return 0; sleep 0.2; done
  return 0
}

public_paths() { # public_paths FILE: the public GETs both APIs answer
  python3 - "$1" "$(url qurylys_prodcopy)" <<'PY'
import subprocess, sys, urllib.parse
q = lambda sql: subprocess.run(["psql", "-XAtq", sys.argv[2], "-c", sql], check=True, capture_output=True, text=True).stdout.split()
p = ["/categories/tree", "/products", "/products?sort=price_asc", "/products?sort=price_desc", "/products?sort=offers", "/products?in_stock=true",
     "/products?page=2&page_size=5", "/products?q=" + urllib.parse.quote("цемент"), "/products?q=" + urllib.parse.quote("сым"), "/brands", "/suppliers"]
p += [f"/products/{i}" for i in q("SELECT id FROM products WHERE is_active ORDER BY id")]
p += [f"/products/{i}/offers" for i in q("SELECT id FROM products WHERE is_active ORDER BY id")]
p += [f"/products?category={urllib.parse.quote(s)}" for s in q("SELECT slug FROM categories ORDER BY id")]
p += [f"/brands/{i}" for i in q("SELECT id FROM brands ORDER BY id LIMIT 40")]
p += [f"/suppliers/{urllib.parse.quote(s)}" for s in q("SELECT slug FROM companies WHERE is_supplier AND slug IS NOT NULL ORDER BY id")]
open(sys.argv[1], "w").write("\n".join("/api/v1" + x for x in p) + "\n")
PY
}
template_paths() { # template_paths FILE: the template of every category that has one
  python3 - "$1" "$(url qurylys_prodcopy)" <<'PY'
import subprocess, sys
ids = subprocess.run(["psql", "-XAtq", sys.argv[2], "-c", "SELECT DISTINCT category_id FROM category_templates ORDER BY 1"], check=True, capture_output=True, text=True).stdout.split()
open(sys.argv[1], "w").write("".join(f"/api/v1/categories/{i}/template\n" for i in ids))
PY
}
# signed_in: a temporary test account of the copy, signed in on each API (the template
# is for signed-in users); sets old_cookie and new_cookie, never printed.
signed_in() {
  ( umask 077; openssl rand -hex 16 >"$C/test-password" )
  mail=rehearsal-$$@example.kz
  env -i PATH="$PATH" DATABASE_URL="$(url qurylys_prodcopy)" APP_ENV=development "$C/bin/admin" create -plain -name 'ТЕСТ репетиция' -contact "$mail" <"$C/test-password" >/dev/null
  python3 -c 'import json, sys; print(json.dumps({"contact": sys.argv[1], "password": open(sys.argv[2]).read().strip()}))' "$mail" "$C/test-password" >"$C/login.json"
  session() { curl -s -o /dev/null -w '%{http_code}' -c "$C/jar-$1" -H 'Content-Type: application/json' -H 'X-Qurylys-Csrf: 1' -H "Origin: http://127.0.0.1:$1" \
    --data @"$C/login.json" "http://127.0.0.1:$1/api/v1/auth/login" >"$C/login-$1.code"; awk '$6 == "qurylys_session" { print "qurylys_session=" $7 }' "$C/jar-$1"; }
  old_cookie=$(session "$API_OLD"); new_cookie=$(session "$API_NEW")
}
# imp [-apply]: the template import on the copy; prints the summary lines of its report.
imp() { local c=0; env -i PATH="$PATH" DATABASE_URL="$(url qurylys_prodcopy)" APP_ENV=development "$C/bin/admin" import-templates -allow-draft "$@" >"$C/import.log" 2>&1 || c=$?
  grep -E '^(added|changed|unchanged|PROBLEMS|skipped[^:]*|conflicts[^:]*|missing[^:]*): [0-9]+$' "$C/import.log" | tr '\n' ';'; grep -E '^(nothing written|written)' "$C/import.log" | head -1; return $c; }
# old_api: the backend binary of the running production release (OLD_REF).
old_api() {
  docker image inspect "$OLD_REF" >/dev/null 2>&1 || docker pull -q "$OLD_REF" >/dev/null
  cid=$(docker create "$OLD_REF"); docker cp -q "$cid:/usr/local/bin/api" "$C/bin/api-old"; docker rm "$cid" >/dev/null
}

case ${1:-} in
  fetch)
    # The dump holds personal data: only with the customer's permission for this copy.
    [[ ${PROD_DUMP_ALLOWED:-} == yes ]] || die "the production dump needs the customer's permission: PROD_DUMP_ALLOWED=yes"
    umask 077
    # shellcheck disable=SC2016 # expanded on the server
    ssh -o BatchMode=yes -p "$SSH_PORT" "$SSH_TARGET" \
      'set -a; . /opt/qurylys/env/backup.env; set +a; export PGOPTIONS="-c default_transaction_read_only=on"; pg_dump -Fc --no-owner --no-privileges ${DATABASE_URL:+"$DATABASE_URL"}' >"$C/prod.dump.tmp"
    pg_restore --list "$C/prod.dump.tmp" >/dev/null || die "not a valid dump"
    mv "$C/prod.dump.tmp" "$C/prod.dump"
    sha256sum "$C/prod.dump" | cut -d' ' -f1 >"$C/prod.dump.sha256"
    log "copy: $C/prod.dump ($(du -h "$C/prod.dump" | cut -f1)), sha256 $(cut -c1-16 "$C/prod.dump.sha256")…" ;;

  run)
    DUMP=$C/prod.dump
    [[ -s $DUMP ]] || die "no copy: run fetch first"
    trap stop_all EXIT
    : >"$R"
    rep "# Repetition on the production copy, $(date '+%F %T')"
    rep "checkout $(git -C "$ROOT" rev-parse --short HEAD) + working tree; dump $(du -h "$DUMP" | cut -f1), sha256 $(cut -c1-16 "$C/prod.dump.sha256")…"
    [[ $(sha256sum "$DUMP" | cut -d' ' -f1) == $(cat "$C/prod.dump.sha256") ]] && ok "dump checksum" || bad "dump checksum"
    rep "- archive: $(pg_restore --list "$DUMP" | grep -c 'TABLE DATA') tables with data"
    diag=$(ls -t "$WORK"/prod-diag/*.txt 2>/dev/null | head -1)
    OLD_REF=${OLD_REF:-$(sed -n 's/^ *BACKEND_IMAGE=//p' "$diag" 2>/dev/null)}
    [[ $OLD_REF =~ ^ghcr\.io/almukhanbetov/qurylys-backend:[0-9a-f]{40}@sha256:[0-9a-f]{64}$ ]] || die "no image of the running backend: run scripts/prod-diagnose.sh"
    PROD_PG=$(sed -n 's/^server | \([0-9.]*\).*/\1/p' "$diag")

    rep "## 1. Copy"
    pg_up
    COPY_PG=$(q postgres -c 'SHOW server_version' | cut -d' ' -f1)
    [[ $COPY_PG == "$PROD_PG" ]] && ok "PostgreSQL of the copy $COPY_PG = production $PROD_PG; $(q postgres -c "SELECT datlocprovider::text || ' ' || datcollate FROM pg_database WHERE datname = 'postgres'")" \
      || bad "PostgreSQL of the copy $COPY_PG, production $PROD_PG"
    rep "- container: $(docker port "$N" | tr '\n' ' ')(only 127.0.0.1), data on tmpfs"
    t=$(ms); restore qurylys_prodcopy "$DUMP"; rep "- restore: $(($(ms) - t)) ms; schema $(ver)"
    BASE=$(ver)
    ( cd "$ROOT/backend" && go build -o "$C/bin/" ./cmd/migrate ./cmd/admin ./cmd/api && go test -c -o "$C/bin/router.test" ./internal/router )
    fp qurylys_prodcopy 1-copy; snapshot
    rep "- tables: $(wc -l <"$C/fp-1-copy.txt"), rows: $(awk -F' [|] ' '{ s += $2 } END { print s }' "$C/fp-1-copy.txt")"

    rep "## 2. Migrations $BASE → head → $BASE → head"
    t=$(ms); migrate up >"$C/migrate.log" 2>&1 && ok "up to $(ver): $(($(ms) - t)) ms (lock_timeout 1 s)" || bad "up: $(tail -1 "$C/migrate.log")"
    HEAD=$(ver); fp qurylys_prodcopy 2-up; same 1-copy 2-up; kept "after up"
    migrate up >"$C/migrate.log" 2>&1; [[ $(ver) == "$HEAD" ]] && ok "second up changes nothing ($(grep -c 'OK ' "$C/migrate.log" || true) migrations run)" || bad "second up"
    fp qurylys_prodcopy 2b; same 2-up 2b
    t=$(ms); while (($(ver) > BASE)); do migrate down >"$C/migrate.log" 2>&1 || { bad "down: $(tail -1 "$C/migrate.log")"; break; }; done
    ok "down to $(ver): $(($(ms) - t)) ms"; fp qurylys_prodcopy 3-down; same 1-copy 3-down; kept "after down"
    t=$(ms); migrate up >"$C/migrate.log" 2>&1 && ok "up again to $(ver): $(($(ms) - t)) ms" || bad "up again"
    fp qurylys_prodcopy 4-up; same 2-up 4-up

    rep "## 3. Backup and restore of the migrated copy (as deploy.sh)"
    t=$(ms); dump qurylys_prodcopy "$C/after-up.dump"; d=$(($(ms) - t))
    t=$(ms); restore qurylys_check "$C/after-up.dump"; r=$(($(ms) - t))
    fp qurylys_check 4-restored; same 4-up 4-restored; rep "- pg_dump $d ms ($(du -h "$C/after-up.dump" | cut -f1)), restore $r ms"
    q postgres -c 'DROP DATABASE qurylys_check WITH (FORCE)'

    old_api
    rep "## 4. Old application ($(sed 's/.*:\([0-9a-f]\{12\}\)[0-9a-f]*@.*/\1/' <<<"$OLD_REF")) and new on schema $HEAD, before the import"
    start new "$API_NEW" "$C/bin/api" && start old "$API_OLD" "$C/bin/api-old"
    public_paths "$C/paths.txt"
    rep "- $(wc -l <"$C/paths.txt") public requests to both; the old answer must be kept in the new one (new fields allowed):"
    python3 "$TOOL" compat "http://127.0.0.1:$API_OLD" "http://127.0.0.1:$API_NEW" "$C/paths.txt" >>"$R" && ok "old and new answer the same before the import" || bad "old and new answers differ"

    rep "## 5. Seven categories of formwork and scaffolding (new-categories.tsv, as MRX will) and the import"
    cat_before=$(q qurylys_prodcopy -c 'SELECT count(*) FROM categories')
    python3 - "$ROOT/docs/plans/product-templates/new-categories.tsv" <<'PY' | q qurylys_prodcopy >/dev/null
import csv, sys
s = lambda v: "'" + v.replace("'", "''") + "'"
print("BEGIN;")
for r in csv.DictReader(open(sys.argv[1]), delimiter="\t"):
    print(f"INSERT INTO categories (slug, name_ru, name_kk, parent_id, sort_order) SELECT {s(r['slug'])}, {s(r['name_ru'])}, {s(r['name_kk'])}, id, {int(r['sort_order'])} FROM categories WHERE slug = {s(r['parent_slug'])};")
print("COMMIT;")
PY
    rep "- categories $cat_before → $(q qurylys_prodcopy -c 'SELECT count(*) FROM categories')"
    s=$(imp) && ok "dry run: $s" || bad "dry run: $s $(tail -1 "$C/import.log")"
    t=$(ms); s=$(imp -apply) && ok "import: $s$(($(ms) - t)) ms" || bad "import: $s $(tail -1 "$C/import.log")"
    s=$(imp) && ok "dry run again: $s" || bad "dry run again: $s"
    grep -qE '^PROBLEMS: [1-9]' "$C/import.log" && bad "PROBLEMS in the import report"
    counts=$(q qurylys_prodcopy -F' ' -c "SELECT (SELECT count(*) FROM attribute_templates), (SELECT count(*) FROM attribute_template_versions),
      (SELECT count(*) FROM attributes), (SELECT count(*) FROM attribute_options), (SELECT count(*) FROM template_attributes), (SELECT count(*) FROM category_templates)")
    read -r nt nv na no nta nct <<<"$counts"
    [[ $nt == 310 && $na == 1497 ]] && ok "templates $nt, versions $nv, characteristics $na, values $no, template fields $nta, category links $nct" \
      || bad "templates $nt (want 310), characteristics $na (want 1497)"
    fp qurylys_prodcopy 5-templates
    same 4-up 5-templates '(categories|audit_events|attributes|attribute_options|attribute_templates|attribute_template_versions|template_attributes|category_templates|catalog_events)'
    kept "after the import"

    rep "## 6. Old and new application after the import"
    template_paths "$C/templates.txt"; signed_in
    rep "- a temporary test user signs in: old API $(cat "$C/login-$API_OLD.code"), new API $(cat "$C/login-$API_NEW.code")"
    rep "- templates of $(wc -l <"$C/templates.txt") categories, the old application:"
    REHEARSAL_COOKIE=$old_cookie python3 "$TOOL" status "http://127.0.0.1:$API_OLD" "$C/templates.txt" >>"$R" && ok "old application: no 5xx on the v2 templates" || bad "old application: 5xx on the v2 templates"
    rep "- new API, the app 1.0 (no multi_enum feature; 409 = asked to update):"
    REHEARSAL_COOKIE=$new_cookie python3 "$TOOL" status "http://127.0.0.1:$API_NEW" "$C/templates.txt" "QURYLYS-Mobile/1.0" >>"$R"
    rep "- new API, the app 1.1 (multi_enum feature):"
    REHEARSAL_COOKIE=$new_cookie REHEARSAL_FEATURES='groups, multi_enum' python3 "$TOOL" status "http://127.0.0.1:$API_NEW" "$C/templates.txt" "QURYLYS-Mobile/1.1" >>"$R" \
      && ok "the app 1.1 opens every template" || bad "the app 1.1: 5xx on a template"
    python3 "$TOOL" compat "http://127.0.0.1:$API_OLD" "http://127.0.0.1:$API_NEW" "$C/paths.txt" >>"$R" && ok "old and new answer the same after the import" || bad "old and new answers differ after the import"

    rep "## 7. Access, the 310 templates, a request: tests on the copy (new code, in the test process)"
    t=$(ms)
    ( cd "$ROOT/backend/internal/router" && env -i PATH="$PATH" HOME="$C" REHEARSAL_DATABASE_URL="$(url qurylys_prodcopy)" \
        strace -f -qq -e trace=connect -o "$C/strace-tests.log" "$C/bin/router.test" -test.run '^TestRehearsal' -test.v -test.count=1 ) >"$C/tests.log" 2>&1 \
      && ok "TestRehearsal*: $(grep -c -- '--- PASS' "$C/tests.log") passed, $(($(ms) - t)) ms" || bad "TestRehearsal*: $(grep -c -- '--- FAIL' "$C/tests.log") failed"
    grep -E -- '--- (PASS|FAIL|SKIP)|rehearsal_integration_test.go:[0-9]+:' "$C/tests.log" | sed 's/^ */    /' >>"$R"
    fp qurylys_prodcopy 6-tests; kept "after the tests (new rows of temporary test users only)"

    rep "## 8. Old application on schema $HEAD with multi_enum data (rollback of the application only)"
    python3 - "$C/paths2.txt" "$(url qurylys_prodcopy)" <<'PY'
import subprocess, sys
ids = subprocess.run(["psql", "-XAtq", sys.argv[2], "-c", "SELECT DISTINCT product_id FROM product_attribute_options ORDER BY 1"], check=True, capture_output=True, text=True).stdout.split()
open(sys.argv[1], "w").write("".join(f"/api/v1/products/{i}\n/api/v1/products/{i}/offers\n" for i in ids) + "/api/v1/products\n/api/v1/products?sort=price_asc\n/api/v1/categories/tree\n")
PY
    python3 "$TOOL" status "http://127.0.0.1:$API_OLD" "$C/paths2.txt" >>"$R" && ok "old application reads cards with multi_enum values without 5xx" || bad "old application: 5xx on cards with multi_enum"

    rep "## 9. Rollback of the migrations with multi_enum data"
    fp qurylys_prodcopy 7-before-down
    migrate down >"$C/migrate.log" 2>&1 && rep "- down $HEAD → $(ver) (indexes of 00027): done"
    if migrate down >"$C/migrate.log" 2>&1; then bad "00026 rolled back with multi_enum data"
    else ok "00026 refuses: $(grep -oE 'migration 00026 cannot be rolled back[^"]*' "$C/migrate.log" | head -1)"; fi
    rep "- schema now $(ver)"; kept "after the refused rollback"
    migrate up >"$C/migrate.log" 2>&1; fp qurylys_prodcopy 7-after; same 7-before-down 7-after
    t=$(ms); dump qurylys_prodcopy "$C/with-new-data.dump"; d=$(($(ms) - t)); t=$(ms); restore qurylys_check "$C/with-new-data.dump"; r=$(($(ms) - t))
    fp qurylys_check 7-restored; same 7-after 7-restored; rep "- a copy with the new data: pg_dump $d ms, restore $r ms"
    q postgres -c 'DROP DATABASE qurylys_check WITH (FORCE)'
    t=$(ms); restore qurylys_check "$DUMP"; r=$(($(ms) - t)); fp qurylys_check 9-original; same 1-copy 9-original
    rep "- restore of the copy taken before the release (loses everything made after it): $r ms"
    q postgres -c 'DROP DATABASE qurylys_check WITH (FORCE)'

    rep "## 10. Times of the slow queries of stage 7 (PERF-1…4), new API, 10 runs"
    cem=$(q qurylys_prodcopy -c "SELECT id FROM categories WHERE slug = 'cement'")
    python3 - "$C/perf.txt" "$cem" <<'PY'
import sys, urllib.parse as u
c = sys.argv[2]
p = ["/products?sort=price_asc", "/products?in_stock=true&price_max=100000", "/products?q=" + u.quote("цемент"), "/products?q=" + u.quote("другое"),
     "/products?category=cement&f.cement_type=cem_i&f.cement_strength=m500", "/categories/cement/facets", "/categories/cement/facets?f.cement_type=cem_i&f.cement_strength=m500&f.bulk_supply_form=bagged"]
open(sys.argv[1], "w").write("".join("/api/v1" + x + "\n" for x in p))
PY
    python3 "$TOOL" perf "http://127.0.0.1:$API_NEW" "$C/perf.txt" 10 >>"$R" && ok "every answer under 1 s" || bad "an answer over 1 s"
    rep "- cards on the copy now: $(q qurylys_prodcopy -c 'SELECT count(*) FROM products') (production: 18); PERF-1…4 show at 100 000 cards and more"

    rep "## 11. Site (Next.js) on the copy"
    if [[ -f $ROOT/frontend/.next/standalone/server.js ]]; then
      newer=$(cd "$ROOT/frontend" && find src -newer .next/BUILD_ID -type f | wc -l)
      rm -rf "$C/web" && cp -a "$ROOT/frontend/.next/standalone" "$C/web" && cp -a "$ROOT/frontend/.next/static" "$C/web/.next/static"
      ( cd "$C/web" && env -i PATH="$PATH" HOME="$C" NODE_ENV=production PORT=$WEB HOSTNAME=127.0.0.1 NEXT_TELEMETRY_DISABLED=1 \
          API_INTERNAL_URL="http://127.0.0.1:$API_NEW/api/v1" setsid strace -f -qq -e trace=connect -o "$C/strace-web.log" node server.js >"$C/web.log" 2>&1 </dev/null & echo $! >"$C/web.pid" )
      for _ in $(seq 60); do curl -sf -o /dev/null "http://127.0.0.1:$WEB/" && break; sleep 0.5; done
      q qurylys_prodcopy -c "SELECT bin FROM companies WHERE bin <> '' UNION SELECT email FROM users WHERE email IS NOT NULL UNION SELECT phone FROM users WHERE phone IS NOT NULL" >"$C/secrets.txt"
      { printf '%s\n' / /catalog /suppliers /brands /promotions /delivery
        q qurylys_prodcopy -c "SELECT '/products/' || id FROM products WHERE is_active AND NOT is_demo ORDER BY id"
        q qurylys_prodcopy -c "SELECT '/suppliers/' || slug FROM companies WHERE is_supplier AND slug IS NOT NULL ORDER BY id"; } >"$C/pages.txt"
      rep "- build: sources newer than the build: $newer"
      python3 "$TOOL" scan "http://127.0.0.1:$WEB" "$C/pages.txt" "$C/secrets.txt" | sed 's/^/    /' >>"$R" && ok "pages without 5xx and without BIN, e-mail or phone of real rows" || bad "site pages"
    else rep "- no production build of the site: skipped"; fi

    rep "## 12. Isolation"
    python3 "$TOOL" connects "$C"/strace-*.log | sed 's/^/    /' >>"$R" && ok "no connection outside this machine (APIs, site, tests)" || bad "a connection outside this machine"
    rep "- letters in the local folders of the APIs: $(find "$C"/outbox-* -type f 2>/dev/null | wc -l); SMTP settings: none in the environment of any program"
    rep "## Result: blocking problems $BLOCK"
    stop_all
    mkdir -p "$WORK/prod-rehearsal"; out=$WORK/prod-rehearsal/$(date +%Y%m%d-%H%M%S).md
    cp "$R" "$out"; chmod 600 "$out"; log "report: $out"
    exit $((BLOCK > 0)) ;;

  rollback)
    # The rollback after the template import (deploy/sql/catalog-v2-templates-off.sql)
    # with the application of the running release, on a copy of the latest
    # acceptance stand backup: test data only, with cards of the v2 templates
    # and multi_enum values. The stand is not touched; no production data.
    trap stop_all EXIT
    : >"$R"
    src=$(ls -t "$WORK"/accept/backups/*.dump 2>/dev/null | head -1)
    [[ -n $src ]] || die "no acceptance stand backup in $WORK/accept/backups"
    diag=$(ls -t "$WORK"/prod-diag/*.txt 2>/dev/null | head -1)
    OLD_REF=${OLD_REF:-$(sed -n 's/^ *BACKEND_IMAGE=//p' "$diag" 2>/dev/null)}
    [[ $OLD_REF =~ ^ghcr\.io/almukhanbetov/qurylys-backend:[0-9a-f]{40}@sha256:[0-9a-f]{64}$ ]] || die "no image of the running backend: run scripts/prod-diagnose.sh"
    OFF=$ROOT/deploy/sql/catalog-v2-templates-off.sql
    off() { env -i PATH="$PATH" psql -XAt -F' | ' -v ON_ERROR_STOP=1 "$@" -f "$OFF" "$(url qurylys_prodcopy)"; }
    active() { q qurylys_prodcopy -c "SELECT count(*) FROM attribute_template_versions v JOIN attribute_templates t ON t.id = v.template_id WHERE t.managed = 'import' AND v.status = 'active'"; }
    rep "# Rollback after the template import, $(date '+%F %T')"
    rep "checkout $(git -C "$ROOT" rev-parse --short HEAD) + working tree; a copy of the stand backup $(basename "$src"); old release $(sed 's/.*:\([0-9a-f]\{12\}\)[0-9a-f]*@.*/\1/' <<<"$OLD_REF")"

    rep "## 1. The copy with the templates imported"
    pg_up; restore_sql qurylys_prodcopy "$src"
    ( cd "$ROOT/backend" && go build -o "$C/bin/" ./cmd/migrate ./cmd/admin ./cmd/api )
    migrate up >"$C/migrate.log" 2>&1 || bad "up: $(tail -1 "$C/migrate.log")"
    rep "- PostgreSQL $(q postgres -c 'SHOW server_version' | cut -d' ' -f1), schema $(ver)"
    s=$(imp -apply) && ok "import of the files: $s" || bad "import: $s $(tail -1 "$C/import.log")"
    rep "- templates $(q qurylys_prodcopy -c "SELECT count(*) FROM attribute_templates WHERE managed = 'import'"), active versions $(active); cards with a template version $(q qurylys_prodcopy -c 'SELECT count(*) FROM products WHERE template_version_id IS NOT NULL'), with multi_enum values $(q qurylys_prodcopy -c 'SELECT count(DISTINCT product_id) FROM product_attribute_options'); requests with a template version $(q qurylys_prodcopy -c 'SELECT count(*) FROM catalog_requests WHERE template_version_id IS NOT NULL')"
    old_api
    start new "$API_NEW" "$C/bin/api" && start old "$API_OLD" "$C/bin/api-old"
    public_paths "$C/paths.txt"; template_paths "$C/templates.txt"; signed_in
    q qurylys_prodcopy -c "SELECT '/api/v1/products/' || id FROM products WHERE is_active AND template_version_id IS NOT NULL ORDER BY id" >"$C/cards.txt"
    rep "- a temporary test user signs in: old API $(cat "$C/login-$API_OLD.code"), new API $(cat "$C/login-$API_NEW.code")"
    rep "- templates of $(wc -l <"$C/templates.txt") categories before, the old application:"
    o=$(REHEARSAL_COOKIE=$old_cookie python3 "$TOOL" templates "http://127.0.0.1:$API_OLD" "$C/templates.txt"); echo "$o" >>"$R"
    v1=$(sed -n 's/^  templates: version \([0-9]*\)×[0-9]*$/\1/p' <<<"$o")
    fp qurylys_prodcopy r1

    rep "## 2. The script, dry run (the default)"
    o=$(off) && ok "dry run: $(grep '^result' <<<"$o" | cut -d'|' -f2 | xargs)" || bad "dry run failed"
    grep -E '^(schema|imported|active|cards|requests|categories)' <<<"$o" | sed 's/^/    /' >>"$R"
    fp qurylys_prodcopy r2; same r1 r2
    [[ $(active) -gt 0 ]] && ok "active versions after the dry run: $(active)" || bad "the dry run archived templates"

    rep "## 3. The script applied"
    t=$(ms); o=$(off -v apply=1) && ok "applied in $(($(ms) - t)) ms" || bad "apply failed: $(tail -1 <<<"$o")"
    grep -E '^(active|categories)' <<<"$o" | sed 's/^/    /' >>"$R"
    fp qurylys_prodcopy r3; same r1 r3 'attribute_template_versions'
    [[ $(active) == 0 ]] && ok "active imported versions: 0" || bad "active imported versions left: $(active)"
    o=$(off -v apply=1); fp qurylys_prodcopy r4; same r3 r4
    rep "- a second run: $(grep '^active imported versions before' <<<"$o" | cut -d'|' -f2 | xargs) versions to archive"

    rep "## 4. The rolled back release (old application) after the script"
    o=$(REHEARSAL_COOKIE=$old_cookie python3 "$TOOL" templates "http://127.0.0.1:$API_OLD" "$C/templates.txt") || bad "old application: 5xx on a category"
    echo "$o" >>"$R"
    grep -q '^  templates: none×[0-9]*$' <<<"$o" && ok "old application: no category offers a template, no 5xx" || bad "an archived template is still offered"
    rep "- cards with a template version ($(wc -l <"$C/cards.txt")), the old application:"
    python3 "$TOOL" status "http://127.0.0.1:$API_OLD" "$C/cards.txt" >>"$R" && ok "old application opens the cards without 5xx" || bad "old application: 5xx on a card"
    python3 "$TOOL" compat "http://127.0.0.1:$API_OLD" "http://127.0.0.1:$API_NEW" "$C/paths.txt" >>"$R" && ok "old and new answer the same public requests ($(wc -l <"$C/paths.txt"))" || bad "old and new answers differ"
    rep "- new application, the app 1.1:"
    REHEARSAL_COOKIE=$new_cookie REHEARSAL_FEATURES='groups, multi_enum' python3 "$TOOL" templates "http://127.0.0.1:$API_NEW" "$C/templates.txt" "QURYLYS-Mobile/1.1" >>"$R" || bad "new application: 5xx on a category"

    rep "## 5. The release again: the import publishes the templates as the next version"
    s=$(imp -apply) && ok "import: $s" || bad "import: $s $(tail -1 "$C/import.log")"
    s=$(imp) && ok "dry run again: $s" || bad "dry run again: $s"
    rep "- active versions $(active); versions per template: $(q qurylys_prodcopy -c "SELECT string_agg(n || '×' || c, ', ' ORDER BY n) FROM (SELECT n, count(*) c FROM (SELECT count(*) n FROM attribute_template_versions GROUP BY template_id) x GROUP BY n) y")"
    o=$(REHEARSAL_COOKIE=$new_cookie REHEARSAL_FEATURES='groups, multi_enum' python3 "$TOOL" templates "http://127.0.0.1:$API_NEW" "$C/templates.txt" "QURYLYS-Mobile/1.1") || bad "new application: 5xx after the re-import"
    echo "$o" >>"$R"
    [[ -n $v1 ]] && grep -qx "  templates: version $((v1 + 1))×$(wc -l <"$C/templates.txt")" <<<"$o" \
      && ok "every category has its template again, version $v1 → $((v1 + 1))" || bad "templates after the re-import (before: version ${v1:-?} in every category)"
    fp qurylys_prodcopy r5
    same r1 r5 '(attribute_template_versions|template_attributes|audit_events)'

    rep "## 6. Isolation"
    python3 "$TOOL" connects "$C"/strace-*.log | sed 's/^/    /' >>"$R" && ok "no connection outside this machine" || bad "a connection outside this machine"
    rep "## Result: blocking problems $BLOCK"
    stop_all
    mkdir -p "$WORK/prod-rehearsal"; out=$WORK/prod-rehearsal/rollback-$(date +%Y%m%d-%H%M%S).md
    cp "$R" "$out"; chmod 600 "$out"; log "report: $out"
    exit $((BLOCK > 0)) ;;

  clean)
    stop_all
    if docker container inspect "$N" >/dev/null 2>&1; then
      [[ $(docker container inspect -f '{{index .Config.Labels "qurylys.purpose"}}' "$N") == prod-rehearsal ]] || die "$N is not the rehearsal container"
      docker rm -f "$N" >/dev/null
    fi
    rm -rf "$C"; log "copy removed: container $N, $C" ;;

  selftest)
    # 1. fetch refuses without the permission, before any connection.
    if o=$(PROD_DUMP_ALLOWED='' PROD_SSH=selftest@0.0.0.0 "$0" fetch 2>&1); then die "fetch ran without the permission"; fi
    grep -q "needs the customer's permission" <<<"$o" && log "✔ fetch refuses without PROD_DUMP_ALLOWED=yes" || die "fetch failed otherwise: $o"
    [[ ! -e $C/prod.dump.tmp ]] || die "fetch left a file"
    # 2. the tools on a copy of the acceptance stand backup (read only: the stand is not touched).
    src=$(ls -t "$WORK"/accept/backups/*.dump | head -1)
    pg_up; restore_sql qurylys_selftest "$src"; log "✔ restored a copy of $(basename "$src") into qurylys_selftest, schema $(ver qurylys_selftest)"
    [[ $(docker port "$N") == "5432/tcp -> 127.0.0.1:$PORT" ]] && log "✔ the container listens on 127.0.0.1 only" || die "container ports: $(docker port "$N")"
    fp qurylys_selftest s1; dump qurylys_selftest "$C/s.dump"; restore qurylys_check "$C/s.dump"; fp qurylys_check s2 # dump of 16, restored by 16
    python3 "$TOOL" cmp "$C/fp-s1.txt" "$C/fp-s2.txt" >/dev/null && log "✔ dump and restore keep every table ($(wc -l <"$C/fp-s1.txt"))" || die "dump and restore differ"
    ( cd "$ROOT/backend" && go test -c -o "$C/bin/router.test" ./internal/router )
    if o=$(cd "$ROOT/backend/internal/router" && env -i PATH="$PATH" REHEARSAL_DATABASE_URL="$(url qurylys_selftest)" "$C/bin/router.test" -test.run '^TestRehearsal' 2>&1); then
      die "the rehearsal tests ran on a database that is not the production copy"; fi
    grep -q "must point at the production copy qurylys_prodcopy" <<<"$o" && log "✔ the rehearsal tests refuse any database but qurylys_prodcopy" || die "unexpected: $(tail -3 <<<"$o")"
    # 3. clean stops every program it started, whichever way it was started.
    ( setsid strace -f -qq -e trace=connect -o "$C/strace-a.log" sleep 300 >/dev/null 2>&1 </dev/null & )
    ( cd "$C" && env -i PATH="$PATH" setsid strace -f -qq -e trace=connect -o "$C/strace-b.log" sleep 300 >/dev/null 2>&1 </dev/null & echo $! >"$C/b.pid" )
    sleep 1
    "$0" clean
    pgrep -f -- "-o $C/strace-" >/dev/null && die "a program is still running" || log "✔ clean stops the programs on the copy"
    docker container inspect "$N" >/dev/null 2>&1 && die "container left" || log "✔ clean removes the container and $C" ;;

  *) die "usage: $0 fetch|run|rollback|clean|selftest" ;;
esac
