# Shared helpers of scripts/*.sh (docs/development.md). Source it, do not run.
#
#   ROOT  the checkout under test: QURYLYS_ROOT, or the repository of these
#         scripts. Another worktree can be tested with the scripts of this one.
#   WORK  results, logs, screenshots and the stand's secrets: QURYLYS_WORK, or
#         .work/ next to these scripts (ignored by git). Never in a report.
#
# Every check runs through `step`: it times the command, keeps its output in
# WORK/logs/<name>.log and writes WORK/results/<name>.json, from which
# scripts/report.sh builds the report.
set -euo pipefail

SCRIPTS_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
SELF_ROOT=$(cd "$SCRIPTS_DIR/.." && pwd)
ROOT=$(cd "${QURYLYS_ROOT:-$SELF_ROOT}" && pwd)
WORK=${QURYLYS_WORK:-$SELF_ROOT/.work}
mkdir -p "$WORK/logs" "$WORK/results"
export GOTOOLCHAIN=${GOTOOLCHAIN:-local}

log() { printf '\033[36m[%s]\033[0m %s\n' "$(date +%H:%M:%S)" "$*" >&2; }
die() { printf '\033[31merror:\033[0m %s\n' "$*" >&2; exit 1; }

# The GHCR mirror of a base image from ci/base-images/Dockerfile (the only list
# of versions and digests): image_ref postgres16 -> ghcr.io/…@sha256:…
image_ref() {
  local stage=$1 list=$ROOT/ci/base-images/Dockerfile
  awk -v s="$stage" '
    /^# mirror: / { pkg = $3 }
    $1 == "FROM" && $NF == s { split($2, a, "@"); print "ghcr.io/almukhanbetov/" pkg "@" a[2]; found = 1; exit }
    END { if (!found) exit 1 }' "$list" || die "no stage $stage in $list"
}

# Counts of passed and failed tests in a log, by its format.
count_tests() (
  set +e +o pipefail # a log without a summary line is not an error
  local kind=$1 file=$2 p=0 f=0
  case $kind in
    go) p=$(grep -cE '^\s*--- PASS' "$file" || true); f=$(grep -cE '^\s*--- FAIL' "$file" || true) ;;
    playwright)
      p=$(grep -oE '^\s+[0-9]+ passed' "$file" | tail -1 | grep -oE '[0-9]+' || true)
      f=$(grep -oE '^\s+[0-9]+ (failed|flaky)' "$file" | awk '{s += $1} END {print s + 0}') ;;
    node) p=$(grep -oE '^ℹ pass [0-9]+' "$file" | grep -oE '[0-9]+' || true); f=$(grep -oE '^ℹ fail [0-9]+' "$file" | grep -oE '[0-9]+' || true) ;;
    flutter)
      p=$(grep -oE '\+[0-9]+' "$file" | tail -1 | tr -d '+' || true)
      f=$(grep -oE ' -[0-9]+:' "$file" | tail -1 | tr -d ' -:' || true) ;;
  esac
  echo "${p:-0} ${f:-0}"
)

# step <name> <kind: go|playwright|node|flutter|none> <command…>
# Runs the command in ROOT, prints its output, records the result; returns its exit code.
step() {
  local name=$1 kind=$2; shift 2
  local logf=$WORK/logs/$name.log start end code=0
  log "▶ $name"
  start=$(date +%s)
  ( cd "$ROOT" && "$@" ) >"$logf" 2>&1 || code=$?
  end=$(date +%s)
  read -r passed failed < <(count_tests "$kind" "$logf")
  python3 - "$WORK/results/$name.json" <<PY
import json, sys
json.dump({"step": "$name", "command": $(printf '%s' "$*" | python3 -c 'import json,sys; print(json.dumps(sys.stdin.read()))'),
  "started": $start, "seconds": $((end - start)), "exit": $code, "passed": ${passed:-0}, "failed": ${failed:-0},
  "log": "$logf", "artifacts": "${STEP_ARTIFACTS:-}"}, open(sys.argv[1], "w"), ensure_ascii=False)
PY
  if [[ $code -eq 0 ]]; then
    log "✔ $name ($((end - start)) s$([[ ${passed:-0} -gt 0 ]] && echo ", passed $passed"))"
  else
    log "✘ $name ($((end - start)) s, exit $code) — $logf"
    tail -n 25 "$logf" >&2
  fi
  return $code
}

# skip <name> <reason>: records a deliberately skipped step for the report.
skip() {
  python3 - "$WORK/results/$1.json" "$2" <<'PY'
import json, sys, time
json.dump({"step": sys.argv[1].rsplit("/", 1)[1][:-5], "skipped": sys.argv[2], "started": int(time.time()), "seconds": 0, "exit": 0},
  open(sys.argv[1], "w"), ensure_ascii=False)
PY
  log "– $1: $2"
}

# Files changed against origin/main: committed, staged, unstaged and new.
changed_files() {
  ( cd "$ROOT"
    { git diff --name-only "$(git merge-base origin/main HEAD)"...HEAD; git diff --name-only HEAD; git ls-files --others --exclude-standard; } | sort -u )
}

# changed <path regex>: true when a changed file matches.
changed() { changed_files | grep -qE "$1"; }
