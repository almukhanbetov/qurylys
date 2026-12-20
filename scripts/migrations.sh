#!/usr/bin/env bash
# Rehearsal of the branch's new migrations on copies of the stand database,
# PostgreSQL 16 and 17: up to the head, down to the version of origin/main,
# up again; the data fingerprint (deploy/sql/sa-stage2-integrity.sql: counts and
# md5 of the columns that exist before the new migrations) must be the same at
# every point, only the version line may differ. The production rehearsal on a
# copy of the real dump is deploy/bin/rehearse-migration.sh.
#
#   scripts/migrations.sh [--integrity file.sql]
#
# DOWN_PGOPTIONS: the operator options the down migrations ask for when data
# would be lost (default: those of 00021 and 00022; a copy only).
source "$(dirname "$0")/lib.sh"

INTEGRITY=$ROOT/deploy/sql/sa-stage2-integrity.sql
[[ ${1:-} == --integrity ]] && INTEGRITY=$(realpath "$2")
DOWN_PGOPTIONS=${DOWN_PGOPTIONS:--c qurylys.downgrade_links=drop -c qurylys.downgrade_deleted=block}
last() { grep -oE '^[0-9]{5}' | sort | tail -1 | sed 's/^0*//'; }
HEAD_V=$(ls "$ROOT/backend/migrations" | last)
BASE_V=$(git -C "$ROOT" ls-tree --name-only origin/main backend/migrations/ | xargs -n1 basename | last)
if [[ $HEAD_V == "$BASE_V" ]]; then skip migrations "no new migrations against origin/main ($BASE_V)"; exit 0; fi
log "migrations $BASE_V -> $HEAD_V"

"$SCRIPTS_DIR/pg.sh" up both
"$SCRIPTS_DIR/stand.sh" up >/dev/null # the stand database is the source of the copies
( cd "$ROOT/backend" && go build -o "$WORK/stand/bin/" ./cmd/migrate )
out=$WORK/migrations; rm -rf "$out"; mkdir -p "$out"

rehearse() {
  local v=$1 db admin; db=$("$SCRIPTS_DIR/pg.sh" url "$v" qurylys_rehearse); admin=$("$SCRIPTS_DIR/pg.sh" url "$v" postgres)
  psql -q "$admin" -c 'DROP DATABASE IF EXISTS qurylys_rehearse WITH (FORCE)' -c 'CREATE DATABASE qurylys_rehearse'
  docker exec qurylys-test-pg17 pg_dump -U qurylys --no-owner --no-privileges qurylys_visual \
    | grep -v '^SET transaction_timeout' | psql -q -v ON_ERROR_STOP=1 "$db" >/dev/null
  fp() { psql -XAt -F' | ' -v ON_ERROR_STOP=1 -f "$INTEGRITY" "$db" | grep -v '^schema version' >"$out/pg$v-$1.txt"; }
  fp 1-head
  local n=$((HEAD_V - BASE_V))
  for _ in $(seq "$n"); do
    DATABASE_URL=$db "$WORK/stand/bin/migrate" down >/dev/null 2>&1 || DATABASE_URL=$db PGOPTIONS=$DOWN_PGOPTIONS "$WORK/stand/bin/migrate" down
  done
  [[ $(psql -qAt "$db" -c 'SELECT max(version_id) FROM goose_db_version WHERE is_applied') == "$BASE_V" ]] || { echo "down did not reach $BASE_V"; return 1; }
  fp 2-base
  DATABASE_URL=$db "$WORK/stand/bin/migrate" up
  fp 3-head-again
  diff "$out/pg$v-1-head.txt" "$out/pg$v-2-base.txt" && diff "$out/pg$v-2-base.txt" "$out/pg$v-3-head-again.txt" \
    && echo "PostgreSQL $v: $HEAD_V -> $BASE_V -> $HEAD_V, data identical ($(wc -l <"$out/pg$v-1-head.txt") lines)"
  psql -q "$admin" -c 'DROP DATABASE qurylys_rehearse WITH (FORCE)'
}
export -f rehearse; export HEAD_V BASE_V INTEGRITY DOWN_PGOPTIONS WORK SCRIPTS_DIR out
code=0
STEP_ARTIFACTS=$out step migrations-pg16 none bash -c 'rehearse 16' || code=1
STEP_ARTIFACTS=$out step migrations-pg17 none bash -c 'rehearse 17' || code=1
exit $code
