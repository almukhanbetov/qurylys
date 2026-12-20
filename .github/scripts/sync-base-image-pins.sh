#!/usr/bin/env bash
# Moves the pinned base-image references of a checkout from one list to
# another, after the new images are published.
#
#   sync-base-image-pins.sh <old list> <new list> <checkout>
#
# In <checkout>: replaces every old GHCR reference of a changed image in
# backend/Dockerfile and frontend/Dockerfile by the new one, writes the Go and
# Node.js versions to backend/.go-version and frontend/.nvmrc, and installs
# the new list as ci/base-images/Dockerfile. ci.yml needs no change: it takes
# PostgreSQL and BuildKit from registry-preflight, which reads the list.
# Only edits files; runs nothing from the checkout.
set -euo pipefail
# shellcheck source=base-images-lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/base-images-lib.sh"

[[ $# == 3 ]] || die "usage: $0 <old list> <new list> <checkout>"
OLD=$1 NEW=$2 DIR=$3
old=$(parse_list "$OLD") || exit 1
new=$(parse_list "$NEW") || exit 1
[[ $(cut -d' ' -f1 <<< "$old") == "$(cut -d' ' -f1 <<< "$new")" ]] || die "the lists have different stages"

paste -d' ' <(echo "$old") <(echo "$new") \
| while read -r stage pkg tag _ _ _ digest _ npkg ntag _ _ nup ndigest; do
  from="ghcr.io/$NS/$pkg:$tag@$digest" to="ghcr.io/$NS/$npkg:$ntag@$ndigest"
  [[ $from == "$to" ]] && continue
  for f in backend/Dockerfile frontend/Dockerfile; do
    python3 - "$DIR/$f" "$from" "$to" <<'PY'
import sys
f, a, b = sys.argv[1:]
s = open(f).read()
if a in s:
    open(f, "w").write(s.replace(a, b))
PY
  done
  case $stage in
    golang) printf '%s\n' "${nup%%-*}" > "$DIR/backend/.go-version" ;;
    node) printf '%s\n' "${nup%%-*}" > "$DIR/frontend/.nvmrc" ;;
  esac
  echo "$stage: $from -> $to"
done
cp "$NEW" "$DIR/ci/base-images/Dockerfile"
