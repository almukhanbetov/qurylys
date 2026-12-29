#!/usr/bin/env bash
# SQL of the approved category tree (docs/plans/product-templates/categories.tsv)
# and of the approved categories not on the site yet (new-categories.tsv, T11),
# for the acceptance stands (scripts/acceptance.sh) and the closed test stand
# (deploy/test-stand). Adds or renames only: nothing is deleted.
#
#   scripts/categories-sql.sh site   the site tree
#   scripts/categories-sql.sh new    the new categories (after site)
#   scripts/categories-sql.sh all    both
set -euo pipefail
D=$(cd "$(dirname "$0")/.." && pwd)/docs/plans/product-templates
site() {
  python3 - "$D/categories.tsv" <<'PY'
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
new() {
  python3 - "$D/new-categories.tsv" <<'PY'
import csv, sys
q = lambda s: "'" + s.replace("'", "''") + "'"
print("BEGIN;")
for r in csv.DictReader(open(sys.argv[1]), delimiter='\t'):
    print(f"INSERT INTO categories (slug, name_ru, name_kk, parent_id, sort_order) SELECT {q(r['slug'])}, {q(r['name_ru'])}, {q(r['name_kk'])}, id, {int(r['sort_order'])} FROM categories WHERE slug = {q(r['parent_slug'])} ON CONFLICT (slug) DO NOTHING;")
print("COMMIT;")
PY
}
case ${1:-} in
  site) site ;;
  new) new ;;
  all) site; new ;;
  *) sed -n '2,10p' "$0"; exit 2 ;;
esac
