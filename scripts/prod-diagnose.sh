#!/usr/bin/env bash
# READ-ONLY diagnostics of production before a release rehearsal (Catalog 2.0,
# stage 10, docs/plans/catalog-2.0/stage-10.md). Nothing is written on the
# server: no deploy.lock, no dump, no restart; the database session is
# read only (default_transaction_read_only plus BEGIN READ ONLY).
#
#   scripts/prod-diagnose.sh            # report to WORK/prod-diag/<time>.txt
#
# Output: versions, image references, container states, counts, sizes, file
# names of backups and the template categories found. No row contents, no
# environment values, no secrets.
source "$(dirname "$0")/lib.sh"
SSH_TARGET=${PROD_SSH:-qurylys@83.141.104.203}
SSH_PORT=${PROD_SSH_PORT:-22122}
out=$WORK/prod-diag; mkdir -p "$out" && chmod 700 "$out"
report=$out/$(date +%Y%m%d-%H%M%S).txt

# The categories of the 310 templates, as a VALUES list (slugs are checked:
# only our own files, only [a-z0-9-]).
values=$(python3 - "$ROOT/backend/internal/templates/data" <<'PY'
import glob, json, re, sys
rows = []
for f in sorted(glob.glob(sys.argv[1] + "/[0-9]*.json")):
    d = json.load(open(f))
    for s in d["categories"]:
        assert re.fullmatch(r"[a-z0-9-]+", s) and re.fullmatch(r"[a-z0-9-]+", d["code"]), f
        rows.append(f"('{d['code']}','{s}')")
print(",".join(rows))
PY
)

remote=$(cat <<'REMOTE'
set -euo pipefail
cd /opt/qurylys
echo "== host"
echo "disk (/opt/qurylys): $(df -h --output=size,used,avail,pcent /opt/qurylys | tail -1 | tr -s ' ')"
echo "disk (/var/lib/postgresql): $(df -h --output=size,used,avail,pcent /var/lib/postgresql 2>/dev/null | tail -1 | tr -s ' ')"
echo "== running containers"
docker ps --format '{{.Names}} | {{.Image}} | {{.Status}}' | sort
echo "== deployed images (state/current.env: only ghcr.io references and commit SHAs)"
grep -E '^[A-Z_]+=(ghcr\.io/[a-z0-9./_-]+(:[A-Za-z0-9._-]+)?(@sha256:[0-9a-f]{64})?|[0-9a-f]{40})$' state/current.env 2>/dev/null | sed 's/^/  /' || echo "  (no image lines or not readable)"
echo "== backups"
n=$(ls -1 backups 2>/dev/null | grep -cvE '\.sha256$' || true)
echo "files: $n; total: $(du -sh backups 2>/dev/null | cut -f1)"
ls -1t backups 2>/dev/null | grep -vE '\.sha256$' | head -5 | while read -r f; do
  s="no .sha256"
  [[ -f backups/$f.sha256 ]] && { (cd backups && sha256sum -c --status "$f.sha256") && s="sha256 ok" || s="SHA256 MISMATCH"; }
  t=$(pg_restore --list "backups/$f" 2>/dev/null | grep -c 'TABLE DATA' || true)
  echo "  $f | $(du -h "backups/$f" | cut -f1) | $(date -r "backups/$f" '+%F %T') | $s | table data: $t"
done
echo "== PostgreSQL (read only)"
set -a; . env/backup.env; set +a
export PGOPTIONS='-c default_transaction_read_only=on'
psql -XAtq -F' | ' -v ON_ERROR_STOP=1 ${DATABASE_URL:+"$DATABASE_URL"} <<SQL
BEGIN READ ONLY;
SELECT 'server', current_setting('server_version');
SELECT 'transaction read only', current_setting('transaction_read_only');
SELECT 'database size', pg_size_pretty(pg_database_size(current_database()));
SELECT 'collation', datlocprovider::text || ' ' || datcollate || ' / ' || datctype FROM pg_database WHERE datname = current_database();
SELECT 'schema version', COALESCE(max(version_id), 0) FROM goose_db_version WHERE is_applied;
SELECT 'migrations applied', string_agg(version_id::text, ' ' ORDER BY version_id) FROM goose_db_version WHERE is_applied AND version_id >= 20;
SELECT 'extension ' || extname, extversion FROM pg_extension ORDER BY extname;
SELECT 'available pg_trgm', default_version FROM pg_available_extensions WHERE name = 'pg_trgm';
\echo == rows per table
SELECT format('SELECT %L, count(*) FROM %I', tablename, tablename) FROM pg_tables WHERE schemaname = 'public' ORDER BY tablename \gexec
\echo == catalogue
SELECT 'categories (active / all)', count(*) FILTER (WHERE is_active) || ' / ' || count(*) FROM categories;
SELECT 'attribute templates', count(*) FROM attribute_templates;
SELECT 'products real / demo', count(*) FILTER (WHERE NOT is_demo) || ' / ' || count(*) FILTER (WHERE is_demo) FROM products;
SELECT 'public offers', count(*) FROM public_offers;
\echo == template categories
WITH t(code, slug) AS (VALUES __VALUES__),
c AS (SELECT t.code, t.slug, k.id, k.is_active,
             EXISTS (SELECT 1 FROM categories ch WHERE ch.parent_id = k.id) AS has_children
      FROM t LEFT JOIN categories k ON k.slug = t.slug)
SELECT 'state: ' || CASE WHEN id IS NULL THEN 'missing' WHEN has_children THEN 'not a leaf'
                         WHEN NOT is_active THEN 'inactive' ELSE 'ok' END, count(*) || ' template categories'
FROM c GROUP BY 1 ORDER BY 1;
SELECT 'templates / template categories', count(DISTINCT code) || ' / ' || count(*) FROM (VALUES __VALUES__) t(code, slug);
WITH t(code, slug) AS (VALUES __VALUES__)
SELECT 'not ok: ' || t.code, t.slug || CASE WHEN k.id IS NULL THEN ' (missing)' WHEN EXISTS (SELECT 1 FROM categories ch WHERE ch.parent_id = k.id) THEN ' (not a leaf)' ELSE ' (inactive)' END
FROM t LEFT JOIN categories k ON k.slug = t.slug
WHERE k.id IS NULL OR NOT k.is_active OR EXISTS (SELECT 1 FROM categories ch WHERE ch.parent_id = k.id) ORDER BY 1;
COMMIT;
SQL
REMOTE
)
remote=${remote//__VALUES__/$values}

umask 077
log "read-only diagnostics of $SSH_TARGET -> $report"
ssh -o BatchMode=yes -p "$SSH_PORT" "$SSH_TARGET" bash -s <<<"$remote" >"$report"
cat "$report"
