#!/usr/bin/env bash
# Fast level: only what changed against origin/main (committed or not).
#   Go: gofmt of the changed files, vet and build of the changed packages,
#       their tests without a database (integration tests skip themselves).
#   Frontend: eslint of the changed files, typecheck, unit tests.
#   Flutter: analyze.
#   Migrations or stand fixtures changed: a reminder of the functional level.
source "$(dirname "$0")/lib.sh"

rm -f "$WORK"/results/*.json; date +%s >"$WORK/run.started"
mapfile -t files < <(changed_files)
code=0

go_files=$(printf '%s\n' "${files[@]}" | grep -E '^backend/.*\.go$' | while read -r f; do [[ -f $ROOT/$f ]] && echo "$f"; done || true)
if [[ -n $go_files ]]; then
  pkgs=$(echo "$go_files" | xargs -n1 dirname | sort -u | sed 's#^backend#.#' | tr '\n' ' ')
  rel=$(echo "$go_files" | sed 's#^backend/##' | tr '\n' ' ')
  step fast-go-static none bash -c "cd backend && out=\$(gofmt -l $rel) && [ -z \"\$out\" ] || { echo \"\$out\"; exit 1; }; go vet $pkgs && go build ./..." || code=1
  # Packages whose tests need PostgreSQL (TEST_DATABASE_URL) run at the next level: make test-backend.
  unit=$(for p in $pkgs; do grep -lqs TEST_DATABASE_URL "$ROOT/backend/$p"/*_test.go || echo "$p"; done | tr '\n' ' ')
  db=$(for p in $pkgs; do grep -lqs TEST_DATABASE_URL "$ROOT/backend/$p"/*_test.go && echo "$p"; done | tr '\n' ' ' || true)
  if [[ -n ${unit// } ]]; then
    step fast-go-unit go env -u TEST_DATABASE_URL bash -c "cd backend && go test -count=1 -v $unit" || code=1
  fi
  [[ -n ${db// } ]] && log "need PostgreSQL, not run here: $db -> make test-backend PKG=<pkg>"
else
  skip fast-go "no Go changes"
fi

fe=$(printf '%s\n' "${files[@]}" | grep -E '^frontend/.*\.(ts|tsx|mjs)$' | while read -r f; do [[ -f $ROOT/$f ]] && echo "${f#frontend/}"; done || true)
if printf '%s\n' "${files[@]}" | grep -qE '^frontend/'; then
  "$SCRIPTS_DIR/test-frontend.sh" ${fe:+--files "$fe"} || code=1
else
  skip fast-frontend "no frontend changes"
fi

if printf '%s\n' "${files[@]}" | grep -qE '^flutter/'; then
  "$SCRIPTS_DIR/test-flutter.sh" --analyze-only || code=1
else
  skip fast-flutter "no Flutter changes"
fi

if printf '%s\n' "${files[@]}" | grep -qE '^backend/migrations/|^frontend/e2e/fixtures/'; then
  log "migrations or stand fixtures changed: run make test-migrations / make stand-up FRESH=1 at the functional level"
fi
exit $code
