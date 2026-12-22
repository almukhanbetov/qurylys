#!/usr/bin/env bash
# The local stand prepared for the customer's manual acceptance of the product
# form: a fresh stand (scripts/stand.sh), the category tree of the site
# (docs/plans/product-templates/categories.tsv), the flow references (MRX
# moderator, SA with catalog.moderate), a verified supplier and a buyer
# (scripts/acceptance.sql) and every characteristics template as a draft
# (admin import-templates -allow-draft, local only). Local database
# qurylys_visual only; afterwards the visual suite needs `stand.sh up --fresh`.
#
#   scripts/acceptance.sh up         build and start (replaces the stand database)
#   scripts/acceptance.sh refresh-templates  load new or changed templates into the running stand
#   scripts/acceptance.sh accounts   who signs in where (no passwords)
#   scripts/acceptance.sh password   the stand password, for your own terminal
#   scripts/acceptance.sh code EMAIL the last one-time code sent to EMAIL, for your own terminal
source "$(dirname "$0")/lib.sh"
S=$WORK/stand

accounts() {
  cat <<'EOF'
Stand: http://localhost:3193 — one password for all (scripts/acceptance.sh password)
  SA        sa-test@visual.test          role code SA, then the one-time code (scripts/acceptance.sh code sa-test@visual.test)
  MRX       mrx-test@visual.test         moderator with catalog.moderate
  supplier  supplier-accept@visual.test  owner of the verified «ТЕСТ Поставщик приёмки»
  buyer     buyer-accept@visual.test     owner of «ТЕСТ Покупатель приёмки»
EOF
}

# The approved categories not on the site yet (new-categories.tsv, T11) and
# every template as a draft. Adds only: the stand data stays.
templates_in() {
  python3 - "$ROOT/docs/plans/product-templates/new-categories.tsv" <<'PY' | psql -q -v ON_ERROR_STOP=1 "$DATABASE_URL"
import csv, sys
q = lambda s: "'" + s.replace("'", "''") + "'"
print("BEGIN;")
for r in csv.DictReader(open(sys.argv[1]), delimiter='\t'):
    print(f"INSERT INTO categories (slug, name_ru, name_kk, parent_id, sort_order) SELECT {q(r['slug'])}, {q(r['name_ru'])}, {q(r['name_kk'])}, id, {int(r['sort_order'])} FROM categories WHERE slug = {q(r['parent_slug'])} ON CONFLICT (slug) DO NOTHING;")
print("COMMIT;")
PY
  # In the demo tree wall-materials and blocks have subcategories (leaf on
  # the site), so their templates cannot be loaded here.
  codes=$(cd "$ROOT/backend/internal/templates/data" && python3 -c '
import json, glob
print(",".join(c for c in sorted(json.load(open(f))["code"] for f in glob.glob("[0-9]*.json")) if c not in ("wall-materials", "blocks")))')
  APP_ENV=development "$S/bin/admin" import-templates -allow-draft -only "$codes" -apply | grep -E '^(added|changed|unchanged|PROBLEMS)' >&2
}

case ${1:-} in
  up)
    "$SCRIPTS_DIR/stand.sh" up --fresh
    # shellcheck disable=SC1091
    source "$S/env"
    [[ $(psql -XAt "$DATABASE_URL" -c 'SELECT current_database()') == qurylys_visual ]] || die "not the stand database"
    user() { printf '%s' "$VISUAL_PASSWORD" | "$S/bin/admin" create -plain "$@" >/dev/null; }
    user -contact supplier-accept@visual.test -name "ТЕСТ Поставщик"
    user -contact buyer-accept@visual.test -name "ТЕСТ Покупатель"
    # The site's tree first, so the pilot categories get their real parents;
    # demo categories with the same slug keep theirs.
    python3 - "$ROOT/docs/plans/product-templates/categories.tsv" <<'PY' | psql -q -v ON_ERROR_STOP=1 "$DATABASE_URL"
import csv, sys
rows = list(csv.DictReader(open(sys.argv[1]), delimiter='\t'))
by = {r['id']: r for r in rows}
q = lambda s: "'" + s.replace("'", "''") + "'"
print("BEGIN;")
for r in sorted(rows, key=lambda r: int(r['depth'])):
    parent = f"(SELECT id FROM categories WHERE slug = {q(by[r['parent_id']]['slug'])})" if r['parent_id'] else 'NULL'
    print(f"INSERT INTO categories (slug, name_ru, name_kk, parent_id) VALUES ({q(r['slug'])}, {q(r['name_ru'])}, {q(r['name_kk'])}, {parent}) ON CONFLICT (slug) DO NOTHING;")
print("COMMIT;")
PY
    psql -q -v ON_ERROR_STOP=1 "$DATABASE_URL" -f "$ROOT/frontend/e2e-flow/fixtures/flow-references.sql" >/dev/null
    psql -q -v ON_ERROR_STOP=1 "$DATABASE_URL" -f "$SCRIPTS_DIR/acceptance.sql" >/dev/null
    templates_in
    touch "$S/dirty"
    log "acceptance data loaded; the visual suite needs scripts/stand.sh up --fresh afterwards"
    accounts ;;
  refresh-templates)
    # New or changed template files on the running stand, without rebuilding it.
    # shellcheck disable=SC1091
    source "$S/env"
    [[ $(psql -XAt "$DATABASE_URL" -c 'SELECT current_database()') == qurylys_visual ]] || die "not the stand database"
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
    # shellcheck disable=SC1091
    source "$S/env"
    [[ $(psql -XAt "$DATABASE_URL" -c 'SELECT current_database()') == qurylys_visual ]] || die "not the stand database"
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
  *) sed -n '2,15p' "$0"; exit 2 ;;
esac
