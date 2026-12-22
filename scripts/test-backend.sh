#!/usr/bin/env bash
# Backend checks as in CI (ci.yml, job backend): gofmt, go vet, go build and
# unit + integration tests on a throwaway PostgreSQL (scripts/pg.sh).
#
#   scripts/test-backend.sh [--pg 16|17|both] [--pkg ./internal/router] [--run 'TestSA'] [--no-static]
#
# --pg both runs the two databases in parallel, each in its own container.
# Defaults: --pg 17, --pkg ./..., all tests, static checks on.
source "$(dirname "$0")/lib.sh"

PG=17 PKG=./... RUN= STATIC=1
while [[ $# -gt 0 ]]; do
  case $1 in
    --pg) PG=$2; shift 2 ;;
    --pkg) PKG=$2; shift 2 ;;
    --run) RUN=$2; shift 2 ;;
    --no-static) STATIC=0; shift ;;
    *) die "unknown option $1" ;;
  esac
done

if [[ $STATIC == 1 ]]; then
  step backend-static none bash -c 'cd backend && test -z "$(gofmt -l .)" || { gofmt -l .; exit 1; }; go vet ./... && go build ./...'
fi
"$SCRIPTS_DIR/pg.sh" up "$PG"

run_tests() {
  local v=$1 db
  db=$("$SCRIPTS_DIR/pg.sh" url "$v")
  # A clean database for every run, as CI starts from an empty service.
  docker exec "qurylys-test-pg$v" sh -c 'dropdb -U qurylys --if-exists --force qurylys_test && createdb -U qurylys qurylys_test'
  step "backend-pg$v" go env TEST_DATABASE_URL="$db" bash -c "cd backend && go test -count=1 -v $PKG ${RUN:+-run '$RUN'}"
}

case $PG in
  16 | 17) run_tests "$PG" ;;
  both)
    run_tests 16 & a=$!
    run_tests 17 & b=$!
    code=0; wait $a || code=1; wait $b || code=1
    exit $code ;;
  *) die "--pg 16|17|both" ;;
esac
