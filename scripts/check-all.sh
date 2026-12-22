#!/usr/bin/env bash
# Full acceptance of the current commit, once, before a PR or an acceptance:
#   1. in parallel, each with its own database or none: backend on PostgreSQL
#      16 and on 17 (gofmt, vet, build first), frontend lint/typecheck/unit,
#      Flutter (if flutter/ changed against origin/main, or FLUTTER=1);
#   2. a fresh stand (its Next.js production build is the frontend build check),
#      the migration rehearsal on its copy if backend/migrations changed, the
#      visual suite twice in a row, the functional flows;
#   3. the report (scripts/report.sh).
# Nothing is skipped silently: a skipped part is in the report with the reason.
source "$(dirname "$0")/lib.sh"

rm -f "$WORK"/results/*.json; date +%s >"$WORK/run.started"
git -C "$ROOT" diff --quiet HEAD || log "note: uncommitted changes are tested too; commit before the final run"
code=0

step backend-static none bash -c 'cd backend && test -z "$(gofmt -l .)" || { gofmt -l .; exit 1; }; go mod verify && go vet ./... && go build ./...' || code=1
"$SCRIPTS_DIR/test-backend.sh" --pg both --no-static & be=$!
"$SCRIPTS_DIR/test-frontend.sh" & fe=$!
fl=
if [[ ${FLUTTER:-} == 1 ]] || changed '^flutter/'; then
  "$SCRIPTS_DIR/test-flutter.sh" & fl=$!
else
  skip flutter "flutter/ not changed against origin/main (checked by CI on the PR)"
fi
wait $be || code=1
wait $fe || code=1
[[ -n $fl ]] && { wait $fl || code=1; }

if "$SCRIPTS_DIR/stand.sh" up --fresh; then
  # The rehearsal copies the stand as built: after the flow its data uses the
  # newest migration and a rollback is refused by design.
  if changed '^backend/migrations/'; then
    "$SCRIPTS_DIR/migrations.sh" || code=1
  else
    skip migrations "backend/migrations not changed"
  fi
  "$SCRIPTS_DIR/visual.sh" run --times 2 || code=1
  "$SCRIPTS_DIR/flow.sh" || code=1
else
  code=1
fi

"$SCRIPTS_DIR/report.sh" >/dev/null
log "report: $(ls -t "$WORK"/reports/*.md | head -1)"
exit $code
