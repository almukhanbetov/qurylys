#!/usr/bin/env bash
# Rehearse pending migrations on an ISOLATED COPY of a database dump.
#
#   rehearse-migration.sh <dump.pgcustom> <backend-image-ref>
#
# Run as the deploy user (member of "docker") on a machine that already has a
# pg_dump archive (deploy.sh backup or a manual pg_dump -Fc). The production
# database is never touched: the archive is restored into a throwaway
# PostgreSQL 16 container (libc C.UTF-8, like production) on an internal Docker
# network without Internet access. No API is started, so nothing can send
# e-mails or codes. Everything is removed on exit.
#
# Output: table names, row counts and hashes, schema versions and aggregate
# counts only. No row contents, no personal data, no secrets.
set -euo pipefail

readonly PG_IMAGE='postgres:16@sha256:3950ad7c3148ca2175ef1b6c36c9efbf78957ae8fbe8b3a5d7c35af50500382f'

die() { echo "rehearse: $*" >&2; exit 1; }
[[ $# -eq 2 ]] || die "usage: $0 <dump-file> <backend-image-ref>"
DUMP=$(readlink -f "$1"); REF=$2
[[ -r $DUMP && -s $DUMP ]] || die "cannot read $DUMP"
[[ $REF =~ ^ghcr\.io/almukhanbetov/qurylys-backend:[0-9a-f]{40}(@sha256:[0-9a-f]{64})?$ ]] || die "unexpected backend ref"
command -v docker >/dev/null || die "docker is not available"
command -v openssl >/dev/null || die "openssl is not available"

ID="qurylys-rehearsal-$$"
NET="$ID-net"; DB="$ID-db"
PW=$(openssl rand -hex 24)
cleanup() {
  docker rm -f -v "$DB" >/dev/null 2>&1 || true
  docker network rm "$NET" >/dev/null 2>&1 || true
}
trap cleanup EXIT

echo "== images"
docker image inspect "$PG_IMAGE" >/dev/null 2>&1 || docker pull -q "$PG_IMAGE" >/dev/null
docker image inspect "$REF" >/dev/null 2>&1 || docker pull -q "$REF" >/dev/null
echo "backend revision: $(docker image inspect --format '{{ index .Config.Labels "org.opencontainers.image.revision" }}' "$REF")"
echo "backend schema-version label: $(docker image inspect --format '{{ index .Config.Labels "kz.qurylys.schema-version" }}' "$REF")"

echo "== isolated database (internal network, no Internet, no API)"
docker network create --internal "$NET" >/dev/null
docker run -d --name "$DB" --network "$NET" --network-alias db \
  -e POSTGRES_USER=rehearsal -e POSTGRES_PASSWORD="$PW" -e POSTGRES_DB=copy \
  -e POSTGRES_INITDB_ARGS="--encoding=UTF8 --locale-provider=libc --locale=C.UTF-8" \
  -v "$DUMP:/dump/copy.dump:ro" "$PG_IMAGE" >/dev/null
for _ in $(seq 60); do docker exec "$DB" pg_isready -U rehearsal -d copy >/dev/null 2>&1 && break; sleep 1; done
sleep 2
docker exec "$DB" pg_isready -U rehearsal -d copy >/dev/null || die "rehearsal database did not start"

psql_q() { docker exec -i "$DB" psql -U rehearsal -d copy -XAt -v ON_ERROR_STOP=1 "$@"; }

echo "== restore"
docker exec "$DB" pg_restore -U rehearsal -d copy --no-owner --no-privileges --exit-on-error /dump/copy.dump \
  || die "pg_restore failed: the archive is not restorable"
echo "restored; schema version: $(psql_q -c 'SELECT COALESCE(max(version_id),0) FROM goose_db_version WHERE is_applied')"

SUMS_SQL="SELECT format('SELECT %L, count(*), md5(coalesce(string_agg(x::text, %L ORDER BY x::text), %L)) FROM %I x', tablename, '|', '', tablename)
FROM pg_tables WHERE schemaname = 'public' AND tablename <> 'goose_db_version' ORDER BY tablename \\gexec"
before=$(printf '%s\n' "$SUMS_SQL" | psql_q -F' ')
echo "tables: $(wc -l <<<"$before")"

echo "== migrate up ($REF)"
docker run --rm --network "$NET" \
  -e DATABASE_URL="postgres://rehearsal:$PW@db:5432/copy?sslmode=disable" -e MIGRATE_LOCK_WAIT=30s \
  "$REF" migrate up
echo "schema version: $(psql_q -c 'SELECT COALESCE(max(version_id),0) FROM goose_db_version WHERE is_applied')"
echo "second run:"
docker run --rm --network "$NET" -e DATABASE_URL="postgres://rehearsal:$PW@db:5432/copy?sslmode=disable" "$REF" migrate up 2>&1 | tail -n 1

echo "== data after migration"
after=$(printf '%s\n' "$SUMS_SQL" | psql_q -F' ')
if [[ $before == "$after" ]]; then
  echo "OK: all $(wc -l <<<"$before") tables have the same rows (count and hash) as before"
else
  echo "CHANGED tables (name count hash, before -> after):"
  diff <(echo "$before") <(echo "$after") || true
fi

echo "== step 3.4 checks (aggregates only)"
psql_q -F' | ' <<'SQL'
SELECT 'public offers (public_offers)', count(*) FROM public_offers;
SELECT 'real offers by owner state: ' || owner_state, count(*) FROM offers WHERE NOT is_demo GROUP BY owner_state ORDER BY 1;
SELECT 'published but not public', count(*) FROM offers o WHERE NOT o.is_demo AND o.owner_state = 'published'
  AND NOT EXISTS (SELECT 1 FROM public_offers p WHERE p.id = o.id);
SELECT 'public suppliers with offers', count(DISTINCT supplier_company_id) FROM public_offers;
SELECT 'cards with public offers', count(DISTINCT product_id) FROM public_offers;
SELECT 'wholesale tiers on public offers', count(*) FROM offer_price_tiers t JOIN public_offers p ON p.id = t.offer_id;
SELECT 'demo offers active (shown apart, never a real price)', count(*) FROM offers WHERE is_demo AND is_active;
SELECT 'trigger companies_supplier_removed', count(*) FROM pg_trigger WHERE tgname = 'companies_supplier_removed';
SQL
echo "== done; the isolated copy is removed on exit"
