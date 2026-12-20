#!/usr/bin/env bash
# Turns a Dependabot change of the list into the list to copy and pin.
#
#   resolve-base-images.sh <list on main> <list from the pull request> <output>
#
# Trusted code (from main) reading the pull request's list as data:
#   - the pull request may change only FROM lines (tag and digest); every other
#     line, the stages, their order and their sources must equal main's;
#   - every changed version must be allowed by the policy (BASE_IMAGES_POLICY,
#     main's ci/base-images/policy);
#   - each changed image gets a GHCR tag that is free or already holds exactly
#     this digest: the upstream tag, else <tag>-<date> (UTC, or BASE_IMAGES_DATE),
#     then <tag>-<date>.2, .3 ...; a published tag is never reused.
# Writes main's list with the new mirror and FROM lines to <output> and prints
# one line per changed image: "<stage> <old GHCR ref> <new GHCR ref>".
# Exit 0 with no lines: nothing changed.
set -euo pipefail
# shellcheck source=base-images-lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/base-images-lib.sh"

[[ $# == 3 ]] || die "usage: $0 <main list> <pull request list> <output>"
BASE=$1 PR=$2 OUT=$3
POLICY=${BASE_IMAGES_POLICY:-$(dirname "$BASE")/policy}
DATE=${BASE_IMAGES_DATE:-$(date -u +%Y%m%d)}
[[ $DATE =~ ^[0-9]{8}$ ]] || die "bad date $DATE"

[[ $(grep -v '^FROM ' "$BASE") == "$(grep -v '^FROM ' "$PR")" ]] \
  || die "the pull request changes more than FROM lines of the list: not an automatic update"

base=$(parse_list "$BASE") || exit 1
new=$(LENIENT_TAGS=1 parse_list "$PR") || exit 1
[[ $(cut -d' ' -f1,5 <<< "$base") == "$(cut -d' ' -f1,5 <<< "$new")" ]] \
  || die "the pull request changes the stages or sources of the list"
# shellcheck disable=SC2046 # one word per stage
check_stages "$POLICY" $(cut -d' ' -f1 <<< "$base") || exit 1

cp "$BASE" "$OUT.tmp"
paste -d' ' <(echo "$base") <(echo "$new") \
| while read -r stage pkg tag repo source up digest _ _ _ _ _ nup ndigest; do
  [[ $nup == "$up" && $ndigest == "$digest" ]] && continue
  if [[ $ndigest == "$digest" ]]; then
    die "$stage: tag $up -> $nup with the same digest: refused"
  fi
  check_policy "$POLICY" "$stage" "$nup"
  ntag=""
  for candidate in "$nup" "$nup-$DATE" $(seq -f "$nup-$DATE.%g" 2 9); do
    [[ $candidate == "$tag" ]] && continue
    held=$(tag_digest "ghcr.io/$NS/$pkg:$candidate") || exit 1
    if [[ -z $held || $held == "$ndigest" ]]; then ntag=$candidate; break; fi
  done
  [[ -n $ntag ]] || die "$stage: no free GHCR tag for $nup"
  python3 - "$OUT.tmp" "$pkg" "$tag" "$repo" "$source" "$up" "$digest" "$ntag" "$nup" "$ndigest" "$stage" <<'PY'
import sys
f, pkg, tag, repo, source, up, digest, ntag, nup, ndigest, stage = sys.argv[1:]
s = open(f).read()
old_m = f"# mirror: {pkg}:{tag} {repo}\n"
old_f = f"FROM {source}:{up}@{digest} AS {stage}\n"
assert s.count(old_m + old_f) == 1, f"{stage}: entry not found once"
s = s.replace(old_m + old_f, f"# mirror: {pkg}:{ntag} {repo}\nFROM {source}:{nup}@{ndigest} AS {stage}\n")
open(f, "w").write(s)
PY
  echo "$stage ghcr.io/$NS/$pkg:$tag@$digest ghcr.io/$NS/$pkg:$ntag@$ndigest"
done
mv "$OUT.tmp" "$OUT"
parse_list "$OUT" > /dev/null
