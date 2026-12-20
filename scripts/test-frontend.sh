#!/usr/bin/env bash
# Frontend checks: eslint, TypeScript, unit tests; --build adds the production
# build (the visual stand builds it anyway, see scripts/stand.sh).
#
#   scripts/test-frontend.sh [--build] [--files "$(printf '%s\n' src/a.ts 'src/app/(auth)/b.tsx')"]
#   (--files: newline-separated paths relative to frontend/; eslint only on them)
source "$(dirname "$0")/lib.sh"

BUILD=0 FILES=
while [[ $# -gt 0 ]]; do
  case $1 in
    --build) BUILD=1; shift ;;
    --files) FILES=$2; shift 2 ;;
    *) die "unknown option $1" ;;
  esac
done

[[ -d $ROOT/frontend/node_modules ]] || step frontend-install none bash -c 'cd frontend && npm ci --no-audit --no-fund'
code=0
lint_files=(.)
[[ -n $FILES ]] && mapfile -t lint_files <<<"$FILES"
step frontend-lint none bash -c 'cd frontend && exec npx eslint -- "$@"' eslint "${lint_files[@]}" || code=1
step frontend-typecheck none bash -c 'cd frontend && npm run -s typecheck' || code=1
step frontend-unit node bash -c 'cd frontend && npm test' || code=1
if [[ $BUILD == 1 ]]; then
  step frontend-build none bash -c 'cd frontend && npm run -s build' || code=1
fi
exit $code
