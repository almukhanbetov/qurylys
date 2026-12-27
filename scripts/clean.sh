#!/usr/bin/env bash
# Stops what scripts/*.sh started and removes temporary data. The manual-
# acceptance stand (scripts/acceptance.sh: WORK/accept, its container and
# volume) is kept: it has its own commands.
#
#   scripts/clean.sh          visual stand processes, test containers, visual stand secrets and outbox
#   scripts/clean.sh --all    also logs, results, screenshots and reports (all of WORK but WORK/accept)
source "$(dirname "$0")/lib.sh"

"$SCRIPTS_DIR/stand.sh" down || true
"$SCRIPTS_DIR/pg.sh" down both
rm -rf "$WORK/stand"
[[ ${1:-} == --all ]] && find "$WORK" -mindepth 1 -maxdepth 1 ! -name accept -exec rm -rf {} +
log "cleaned${1:+ ($1)}"
