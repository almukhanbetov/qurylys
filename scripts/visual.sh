#!/usr/bin/env bash
# Visual regression tests on the stand (docs/testing/visual.md).
#
#   scripts/visual.sh run [--times N]   the whole suite N times in a row (default 1); stops at a failure
#   scripts/visual.sh compare           fresh snapshots next to the references, pixel diff and
#                                       before/after/diff images in WORK/visual/compare;
#                                       the references in the repository are never written
#
# Needs a running stand (scripts/stand.sh up) with data as built: after the
# functional flow the stand must be rebuilt (stand.sh up --fresh).
source "$(dirname "$0")/lib.sh"

S=$WORK/stand
[[ -f $S/env ]] || die "no stand: scripts/stand.sh up"
[[ ! -f $S/dirty ]] || die "the functional flow changed the stand data: scripts/stand.sh up --fresh"
"$SCRIPTS_DIR/stand.sh" up >/dev/null
# shellcheck disable=SC1091
source "$S/env"

case ${1:-} in
  run)
    times=1; [[ ${2:-} == --times ]] && times=${3:?}
    for i in $(seq "$times"); do
      step "visual-run$i" playwright bash -c 'cd frontend && npx playwright test --reporter=line' || exit 1
    done ;;
  compare)
    out=$WORK/visual/compare
    rm -rf "$out" && mkdir -p "$out/fresh"
    cp "$ROOT"/frontend/e2e/__screenshots__/linux/*.png "$out/fresh/"
    # Same tests and settings, but the snapshots go to a copy; changed ones are rewritten there only.
    cat >"$out/playwright.config.ts" <<EOF
import base from "$ROOT/frontend/playwright.config";
export default {
  ...base,
  testDir: "$ROOT/frontend/e2e",
  globalSetup: "$ROOT/frontend/e2e/global-setup.ts",
  outputDir: "$out/test-results",
  snapshotPathTemplate: "$out/fresh/{arg}{ext}",
};
EOF
    STEP_ARTIFACTS=$out step visual-capture playwright bash -c \
      "cd frontend && npx playwright test -c '$out/playwright.config.ts' --update-snapshots=changed --reporter=line" || true
    STEP_ARTIFACTS=$out step visual-compare none python3 "$SCRIPTS_DIR/tools/imgdiff.py" \
      "$ROOT/frontend/e2e/__screenshots__/linux" "$out/fresh" "$out" || true
    cat "$WORK/logs/visual-compare.log" ;;
  *) sed -n '2,10p' "$0"; exit 2 ;;
esac
