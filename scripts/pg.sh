#!/usr/bin/env bash
# Throwaway PostgreSQL 16 and 17 for tests, the same images and locales as CI
# (ci.yml, job backend): 16 — libc C.UTF-8 like production, 17 — builtin
# C.UTF-8. Images only from GHCR (ci/base-images/Dockerfile). Data lives in
# tmpfs and disappears with the container. Published on 127.0.0.1 only.
#
# The PostgreSQL 17 container also holds the automatic visual stand
# (scripts/stand.sh, database qurylys_visual): `down 17|both` stops its API and
# web too, and the next `stand.sh up` builds it again. The manual-acceptance
# stand has its own container on a volume (scripts/acceptance.sh) and is never
# touched here: only containers labelled qurylys.purpose=tests are removed.
#
#   scripts/pg.sh up [16|17|both]     start (default both) and wait until ready
#   scripts/pg.sh down [16|17|both]   remove
#   scripts/pg.sh url 16|17 [db]      DATABASE_URL (default db: qurylys_test)
#   scripts/pg.sh status
source "$(dirname "$0")/lib.sh"

PASSWORD=ci-only-password # local test containers only, as in ci.yml
port() { echo $((55400 + $1)); }
name() { echo "qurylys-test-pg$1"; }
versions() { case ${1:-both} in 16) echo 16 ;; 17) echo 17 ;; both) echo 16 17 ;; *) die "16, 17 or both" ;; esac; }

up_one() {
  local v=$1 n; n=$(name "$v")
  if docker ps --format '{{.Names}}' | grep -qx "$n"; then return 0; fi
  docker rm -f "$n" >/dev/null 2>&1 || true
  local ref initdb
  ref=$(image_ref "postgres$v")
  if [[ $v == 16 ]]; then initdb='--encoding=UTF8 --locale-provider=libc --locale=C.UTF-8'
  else initdb='--encoding=UTF8 --locale-provider=builtin --builtin-locale=C.UTF-8'; fi
  docker image inspect "$ref" >/dev/null 2>&1 || docker pull -q "$ref" >/dev/null
  docker run -d --rm --name "$n" --label qurylys.purpose=tests -p "127.0.0.1:$(port "$v"):5432" --tmpfs /var/lib/postgresql/data \
    -e POSTGRES_USER=qurylys -e POSTGRES_PASSWORD=$PASSWORD -e POSTGRES_DB=qurylys_test \
    -e POSTGRES_INITDB_ARGS="$initdb" "$ref" >/dev/null
  for _ in $(seq 60); do
    # Ready only after the init scripts: the server restarts once during initdb.
    if docker exec "$n" pg_isready -q -U qurylys -d qurylys_test -h 127.0.0.1 2>/dev/null \
      && docker exec "$n" psql -qAt -U qurylys -d qurylys_test -h 127.0.0.1 -c 'SELECT 1' >/dev/null 2>&1; then
      log "PostgreSQL $v ready: $(url "$v")"; return 0
    fi
    sleep 1
  done
  die "PostgreSQL $v did not start; docker logs $n"
}

down_one() {
  local n; n=$(name "$1")
  docker container inspect "$n" >/dev/null 2>&1 || return 0
  local purpose; purpose=$(docker container inspect -f '{{index .Config.Labels "qurylys.purpose"}}' "$n")
  [[ -z $purpose || $purpose == tests ]] || die "$n is labelled qurylys.purpose=$purpose, not a test container: not removed"
  [[ $1 == 17 ]] && "$SCRIPTS_DIR/stand.sh" down >/dev/null 2>&1 || true
  docker rm -f "$n" >/dev/null
}

url() { echo "postgres://qurylys:$PASSWORD@127.0.0.1:$(port "$1")/${2:-qurylys_test}?sslmode=disable"; }

case ${1:-} in
  up) for v in $(versions "${2:-both}"); do up_one "$v"; done ;;
  down) for v in $(versions "${2:-both}"); do down_one "$v"; done; log "PostgreSQL ${2:-both} removed" ;;
  url) [[ ${2:-} == 16 || ${2:-} == 17 ]] || die "url 16|17 [db]"; url "$2" "${3:-}" ;;
  status) docker ps --filter name=qurylys-test-pg --format '{{.Names}}  {{.Status}}  {{.Ports}}' ;;
  *) sed -n '2,16p' "$0"; exit 2 ;;
esac
