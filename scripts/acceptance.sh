#!/usr/bin/env bash
# The local stand for the customer's manual acceptance (STAND=accept of
# scripts/stand.sh): its own PostgreSQL 17 container qurylys-accept-pg17 with
# data on the volume qurylys-accept-pg17-data, site http://localhost:3193, API
# :8193 (the stand APK, scripts/stand-apk.sh). The automatic checks (pg.sh,
# stand.sh, visual.sh, flow.sh, check-all, clean.sh) never touch it. Built once:
# the stand data, the category tree of the site (docs/plans/product-templates/
# categories.tsv; demo categories are moved to it), the flow references (MRX
# moderator, SA with catalog.moderate), a verified supplier and a buyer
# (scripts/acceptance.sql) and all 310 characteristics templates as drafts
# (admin import-templates -allow-draft, local only).
#
#   scripts/acceptance.sh up         start; build first only if there is no stand yet
#   scripts/acceptance.sh rebuild    a new stand: asks to type "rebuild" (or ACCEPT_REBUILD=yes),
#                                    saves the old one to WORK/accept/backups first
#   scripts/acceptance.sh down       stop the API and the site (the database keeps running)
#   scripts/acceptance.sh status
#   scripts/acceptance.sh backup     dump the stand database to WORK/accept/backups
#   scripts/acceptance.sh restore FILE   the database from a dump (the current one is saved first)
#   scripts/acceptance.sh walk [GREP]  the site scenarios A–E, G of docs/testing/catalog-2.0-acceptance.md
#                                    in a browser (frontend/e2e-accept); the database is saved first and
#                                    the result, table and screenshots go to WORK/accept/walk/<time>
#   scripts/acceptance.sh refresh-templates  load new or changed templates into the running stand
#   scripts/acceptance.sh accounts   who signs in where (no passwords)
#   scripts/acceptance.sh password   the stand password, for your own terminal
#   scripts/acceptance.sh code EMAIL the last one-time code sent to EMAIL, for your own terminal
#
# STAND=k2a: the same for the second acceptance stand of scripts/stand.sh
# (site :3393, API :8393, database :55617), the acceptance stand is not touched.
source "$(dirname "$0")/lib.sh"
case ${STAND:-accept} in
  accept) S=$WORK/accept N=qurylys-accept-pg17 WEB_PORT=3193 PG_PORT=55517 ;;
  k2a) S=$WORK/k2a N=qurylys-k2a-pg17 WEB_PORT=3393 PG_PORT=55617 ;;
  *) die "STAND is accept or k2a" ;;
esac
export STAND=${STAND:-accept}
stand() { "$SCRIPTS_DIR/stand.sh" "$@"; }
backup() {
  mkdir -p "$S/backups" && chmod 700 "$S/backups"
  local f; f=$S/backups/qurylys_visual-$(date +%Y%m%d-%H%M%S-%N).dump
  ( umask 077; docker exec "$N" pg_dump -U qurylys -Fc qurylys_visual >"$f" )
  log "saved: $f"
}

accounts() {
  echo "Stand: http://localhost:$WEB_PORT — one password for all (STAND=$STAND scripts/acceptance.sh password)"
  cat <<'EOF'
  SA        sa-test@visual.test          role code SA, then the one-time code (scripts/acceptance.sh code sa-test@visual.test)
  MRX       mrx-test@visual.test         moderator with catalog.moderate
  supplier  supplier-accept@visual.test  owner of the verified «ТЕСТ Поставщик приёмки»
  buyer     buyer-accept@visual.test     owner of «ТЕСТ Покупатель приёмки»
EOF
}

# The approved tree of the site (categories.tsv, the same as production): a
# demo category with the same slug gets the site's parent and names, so the
# stand tree is the approved one (the demo seed nests wall-materials, blocks,
# bricks, aerated-blocks, cement, drywall and metal its own way). Demo cards
# keep their categories; only test categories of the flows are extra.
site_tree() {
  python3 - "$ROOT/docs/plans/product-templates/categories.tsv" <<'PY' | psql -q -v ON_ERROR_STOP=1 "$DATABASE_URL"
import csv, sys
rows = list(csv.DictReader(open(sys.argv[1]), delimiter='\t'))
by = {r['id']: r for r in rows}
q = lambda s: "'" + s.replace("'", "''") + "'"
print("BEGIN;")
for r in sorted(rows, key=lambda r: int(r['depth'])):
    parent = f"(SELECT id FROM categories WHERE slug = {q(by[r['parent_id']]['slug'])})" if r['parent_id'] else 'NULL'
    print(f"INSERT INTO categories (slug, name_ru, name_kk, parent_id) VALUES ({q(r['slug'])}, {q(r['name_ru'])}, {q(r['name_kk'])}, {parent}) "
          "ON CONFLICT (slug) DO UPDATE SET parent_id = EXCLUDED.parent_id, name_ru = EXCLUDED.name_ru, name_kk = EXCLUDED.name_kk "
          "WHERE (categories.parent_id, categories.name_ru, categories.name_kk) IS DISTINCT FROM (EXCLUDED.parent_id, EXCLUDED.name_ru, EXCLUDED.name_kk);")
print("COMMIT;")
PY
}

# The approved categories not on the site yet (new-categories.tsv, T11) and
# every template as a draft (all 310: each to its leaf category, checked by
# the import as anywhere). Adds only: the stand data stays.
templates_in() {
  site_tree
  python3 - "$ROOT/docs/plans/product-templates/new-categories.tsv" <<'PY' | psql -q -v ON_ERROR_STOP=1 "$DATABASE_URL"
import csv, sys
q = lambda s: "'" + s.replace("'", "''") + "'"
print("BEGIN;")
for r in csv.DictReader(open(sys.argv[1]), delimiter='\t'):
    print(f"INSERT INTO categories (slug, name_ru, name_kk, parent_id, sort_order) SELECT {q(r['slug'])}, {q(r['name_ru'])}, {q(r['name_kk'])}, id, {int(r['sort_order'])} FROM categories WHERE slug = {q(r['parent_slug'])} ON CONFLICT (slug) DO NOTHING;")
print("COMMIT;")
PY
  codes=$(cd "$ROOT/backend/internal/templates/data" && python3 -c '
import json, glob
print(",".join(sorted(json.load(open(f))["code"] for f in glob.glob("[0-9]*.json"))))')
  APP_ENV=development "$S/bin/admin" import-templates -allow-draft -only "$codes" -apply | grep -E '^(added|changed|unchanged|PROBLEMS)' >&2
}

# The acceptance stand only: its own server (port 55517) and database.
open_stand() {
  # shellcheck disable=SC1091
  source "$S/env"
  [[ $DATABASE_URL == *@127.0.0.1:$PG_PORT/qurylys_visual\?* ]] || die "not the $STAND stand database"
  [[ $(psql -XAt "$DATABASE_URL" -c 'SELECT current_database()') == qurylys_visual ]] || die "not the stand database"
}

# Accounts, the site's categories, references and templates on a new stand.
load_data() {
    open_stand
    user() { printf '%s' "$VISUAL_PASSWORD" | "$S/bin/admin" create -plain "$@" >/dev/null; }
    user -contact supplier-accept@visual.test -name "ТЕСТ Поставщик"
    user -contact buyer-accept@visual.test -name "ТЕСТ Покупатель"
    site_tree
    psql -q -v ON_ERROR_STOP=1 "$DATABASE_URL" -f "$ROOT/frontend/e2e-flow/fixtures/flow-references.sql" >/dev/null
    psql -q -v ON_ERROR_STOP=1 "$DATABASE_URL" -f "$SCRIPTS_DIR/acceptance.sql" >/dev/null
    templates_in
    touch "$S/loaded"
    log "acceptance data loaded"
}

case ${1:-} in
  up)
    stand up
    [[ -f $S/loaded && ! $S/db.rev -nt $S/loaded ]] || load_data
    accounts ;;
  rebuild)
    if [[ ${ACCEPT_REBUILD:-} != yes ]]; then
      [[ -t 0 ]] || die "a rebuild replaces the acceptance data: run in a terminal or with ACCEPT_REBUILD=yes"
      read -rp "The acceptance stand will be replaced (a dump is saved first). Type rebuild: " a
      [[ $a == rebuild ]] || die "cancelled"
    fi
    ACCEPT_REBUILD=yes stand up --fresh
    load_data
    accounts ;;
  down) stand down ;;
  status)
    docker ps -a --filter name=^$N\$ --format 'database: {{.Names}} {{.Status}} {{.Ports}}'
    stand status | grep -v '^data:'
    ls -1t "$S"/backups/*.dump 2>/dev/null | head -3 | sed 's/^/backup: /' || true ;;
  backup) open_stand; backup ;;
  walk)
    open_stand
    stand up >/dev/null
    log "the walk changes the stand data; to return to the state before it: scripts/acceptance.sh restore <the file below>"
    backup
    out=$S/walk/$(date +%Y%m%d-%H%M%S)
    mkdir -p "$out"
    export ACCEPT_RESULTS=$out/results.json ACCEPT_STATE=$out/state.json ACCEPT_SHOTS=$out/shots ACCEPT_SESSIONS=$S/walk/sessions
    STEP_ARTIFACTS=$out step acceptance-walk playwright bash -c \
      'cd frontend && npx playwright test -c playwright.accept.config.ts ${1:+--grep "$1"}' walk "${2:-}" || true
    python3 - "$out/results.json" >"$out/table.md" <<'PY'
import json, sys
r = json.load(open(sys.argv[1]))
rows = []
def walk(s):
    for x in s.get("suites", []): walk(x)
    for sp in s.get("specs", []):
        for t in sp["tests"]:
            res = t["results"][-1] if t["results"] else {}
            st = res.get("status", "skipped")
            err = (res.get("error") or {}).get("message", "").split("\n")[0][:160].replace("|", "/")
            rows.append((sp["title"], {"passed": "✔", "failed": "✘", "timedOut": "✘ (время)", "skipped": "—"}.get(st, st), err))
for s in r["suites"]: walk(s)
print("| Сценарий | Итог | Причина |\n|---|---|---|")
for t, st, e in rows: print(f"| {t} | {st} | {e} |")
print(f"\nПрошли: {sum(1 for x in rows if x[1] == '✔')} из {len(rows)}")
PY
    cat "$out/table.md"
    log "walk: $out" ;;
  restore)
    [[ -f ${2:-} ]] || die "usage: acceptance.sh restore FILE"
    open_stand
    backup
    stand down
    admin=${DATABASE_URL/\/qurylys_visual\?//postgres?}
    psql -q "$admin" -c 'DROP DATABASE qurylys_visual WITH (FORCE)' -c 'CREATE DATABASE qurylys_visual'
    docker exec -i "$N" pg_restore -U qurylys -d qurylys_visual --no-owner <"$2"
    stand up
    log "restored from $2" ;;
  refresh-templates)
    # New or changed template files on the running stand, without rebuilding it.
    open_stand
    ( cd "$ROOT/backend" && go build -o "$S/bin/" ./cmd/admin )
    templates_in
    log "templates refreshed" ;;
  accounts) accounts ;;
  password)
    # shellcheck disable=SC1091
    source "$S/env"; printf '%s\n' "$VISUAL_PASSWORD" ;;
  set-password)
    # Your own password for the four stand accounts, typed without echo. The
    # hash is made by `admin create` for a throwaway user, copied, and the
    # user removed: the password never leaves this terminal.
    open_stand
    read -rsp "New stand password (10+ characters): " p1; echo
    read -rsp "Repeat: " p2; echo
    [[ $p1 == "$p2" ]] || die "the passwords differ"
    tmp="pw-$(date +%s)@visual.test"
    printf '%s' "$p1" | "$S/bin/admin" create -plain -contact "$tmp" -name "ТЕСТ пароль" >/dev/null
    unset p1 p2
    psql -q -v ON_ERROR_STOP=1 -v tmp="$tmp" "$DATABASE_URL" <<'SQL'
BEGIN;
UPDATE users u SET password_hash = t.password_hash FROM users t
WHERE t.email = :'tmp' AND u.email IN ('sa-test@visual.test', 'mrx-test@visual.test', 'supplier-accept@visual.test',
  'buyer-accept@visual.test', 'cabinet-owner@visual.test', 'cabinet-employee@visual.test');
DELETE FROM users WHERE email = :'tmp';
COMMIT;
SQL
    log "password set for the stand accounts" ;;
  code)
    [[ -n ${2:-} ]] || die "usage: acceptance.sh code EMAIL"
    # shellcheck disable=SC1091
    source "$S/env"
    python3 -c 'import json, sys
c = [m["code"] for m in map(json.loads, filter(None, open(sys.argv[1]).read().split("\n"))) if m.get("to") == sys.argv[2] and m.get("code")]
print(c[-1] if c else "no code yet: sign in first")' "$VISUAL_OUTBOX" "$2" ;;
  *) sed -n '2,23p' "$0"; exit 2 ;;
esac
