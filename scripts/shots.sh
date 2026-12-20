#!/usr/bin/env bash
# Screenshots of pages for a report: each page in Russian and Kazakh, desktop
# and phone (frontend/e2e-tools/shots.spec.ts), on the running stand.
#
#   scripts/shots.sh [--as sa|guest] 'name=/path,/other/path' [out dir]
#
# Default out dir: WORK/shots/<UTC time>. The stand data is not changed.
source "$(dirname "$0")/lib.sh"

AS=guest
[[ ${1:-} == --as ]] && { AS=$2; shift 2; }
PAGES=${1:?"pages: 'name=/path,/path'"}
OUT=${2:-$WORK/shots/$(date -u +%Y%m%dT%H%M%SZ)}
"$SCRIPTS_DIR/stand.sh" up >/dev/null
# shellcheck disable=SC1091
source "$WORK/stand/env"
mkdir -p "$OUT"
cat >"$OUT/playwright.config.ts" <<EOF
import base from "$ROOT/frontend/playwright.config";
export default { ...base, testDir: "$ROOT/frontend/e2e-tools", globalSetup: "$ROOT/frontend/e2e/global-setup.ts", outputDir: "$OUT/test-results", workers: 1 };
EOF
SHOTS_PAGES=$PAGES SHOTS_AS=$AS SHOTS_OUT=$OUT STEP_ARTIFACTS=$OUT \
  step shots playwright bash -c "cd frontend && npx playwright test -c '$OUT/playwright.config.ts' --reporter=line"
rm -f "$OUT/playwright.config.ts"
log "screenshots: $OUT"
