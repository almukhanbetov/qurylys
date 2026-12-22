#!/usr/bin/env bash
# The SA functional flow (frontend/e2e-flow, docs/testing/visual.md) on the
# stand: loads the flow's reference rows, runs `npm run test:flow`, keeps the
# screenshots in WORK/flow/shots. The flow adds users and companies, so the
# stand is marked changed: the visual suite needs `stand.sh up --fresh` next.
#
#   scripts/flow.sh [--times N]
source "$(dirname "$0")/lib.sh"

[[ -d $ROOT/frontend/e2e-flow ]] || { skip flow "no frontend/e2e-flow in this checkout"; exit 0; }
times=1; [[ ${1:-} == --times ]] && times=${2:?}
"$SCRIPTS_DIR/stand.sh" up >/dev/null
# shellcheck disable=SC1091
source "$WORK/stand/env"
psql -q -v ON_ERROR_STOP=1 "$DATABASE_URL" -f "$ROOT/frontend/e2e-flow/fixtures/flow-references.sql" >/dev/null
touch "$WORK/stand/dirty"
for i in $(seq "$times"); do
  rm -rf "$WORK/flow/shots"
  FLOW_SHOTS=$WORK/flow/shots STEP_ARTIFACTS=$WORK/flow/shots \
    step "flow-run$i" playwright bash -c 'cd frontend && npm run -s test:flow -- --reporter=line' || exit 1
done
