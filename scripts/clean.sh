#!/usr/bin/env bash
# Stops what scripts/*.sh started and removes temporary data.
#
#   scripts/clean.sh          stand processes, test containers, stand secrets and outbox
#   scripts/clean.sh --all    also logs, results, screenshots and reports (the whole WORK)
source "$(dirname "$0")/lib.sh"

"$SCRIPTS_DIR/stand.sh" down || true
"$SCRIPTS_DIR/pg.sh" down both
rm -rf "$WORK/stand"
[[ ${1:-} == --all ]] && rm -rf "$WORK"
log "cleaned${1:+ ($1)}"
