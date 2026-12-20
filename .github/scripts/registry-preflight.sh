#!/usr/bin/env bash
# Before any job pulls a base image: proves that every image in the list
# ci/base-images/Dockerfile is published in our GHCR exactly as pinned.
#
#   registry-preflight.sh [<list>]        (run from the repository root)
#
# For every image:
#   - its version is allowed by ci/base-images/policy;
#   - ghcr.io/<namespace>/<package>@<digest> exists and its bytes hash to the
#     digest (a missing or partial copy fails here, not as "manifest unknown"
#     in a service container);
#   - the GHCR tag points to that same digest (catches a wrong tag);
#   - the index lists every platform in REQUIRED_PLATFORMS (linux/amd64), and
#     that platform's manifest is there with its exact digest.
# Writes "<stage>=<GHCR reference>" to $GITHUB_OUTPUT: CI takes PostgreSQL and
# BuildKit from these outputs, so it uses only references checked here.
# Reads the registry with whatever credentials docker has (CI: GITHUB_TOKEN
# with packages: read); writes nothing.
set -euo pipefail
# shellcheck source=base-images-lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/base-images-lib.sh"

LIST=${1:-ci/base-images/Dockerfile}
POLICY=${BASE_IMAGES_POLICY:-$(dirname "$LIST")/policy}
OUT=${GITHUB_OUTPUT:-/dev/null}
SUMMARY=${GITHUB_STEP_SUMMARY:-/dev/null}

entries=$(parse_list "$LIST") || exit 1
# shellcheck disable=SC2046 # one word per stage
check_stages "$POLICY" $(cut -d' ' -f1 <<< "$entries") || exit 1

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

# check_one <stage> <package> <tag> <digest> <upstream tag>: prints the result
# word on stdout and errors on stderr. The images are checked in parallel.
check_one() {
  local stage=$1 pkg=$2 tag=$3 digest=$4 up=$5 dir=$tmp/$1 ref pointed kids p d
  ref="ghcr.io/$NS/$pkg:$tag@$digest"
  mkdir -p "$dir"
  if ! (check_policy "$POLICY" "$stage" "$up"); then echo "version-not-allowed"; return; fi
  if ! fetch "ghcr.io/$NS/$pkg@$digest" "$dir/index"; then
    echo "::error::$stage: $ref is not published in GHCR (or serves other content). Copy it first: Actions -> mirror-base-images on this branch (docs/deployment.md, section 11)." >&2
    echo "missing"; return
  fi
  if ! pointed=$(tag_digest "ghcr.io/$NS/$pkg:$tag"); then
    echo "::error::$stage: cannot read tag $pkg:$tag" >&2; echo "tag-unreadable"; return
  fi
  if [[ $pointed != "$digest" ]]; then
    echo "::error::$stage: tag $pkg:$tag points to '${pointed:-nothing}', the list pins $digest" >&2
    echo "wrong-tag"; return
  fi
  if ! kids=$(children "$dir/index"); then
    echo "::error::$stage: $ref is not a multi-platform image index" >&2; echo "not-an-index"; return
  fi
  for p in $REQUIRED_PLATFORMS; do
    d=$(awk -v p="$p" '$2 == p {print $1; exit}' <<< "$kids")
    if [[ -z $d ]]; then
      echo "::error::$stage: $ref has no $p image" >&2; echo "no-$p"; return
    elif ! fetch "ghcr.io/$NS/$pkg@$d" "$dir/child"; then
      echo "::error::$stage: $ref lists $p as $d, which is not in GHCR (incomplete copy)" >&2
      echo "incomplete"; return
    fi
  done
  echo "ok"
}

while read -r stage pkg tag repo source up digest; do
  check_one "$stage" "$pkg" "$tag" "$digest" "$up" > "$tmp/$stage.result" 2> "$tmp/$stage.err" &
done <<< "$entries"
wait

{
  echo "### Base images (registry preflight)"
  echo ""
  echo "| stage | GHCR reference | result |"
  echo "|---|---|---|"
} >> "$SUMMARY"
fail=0
while read -r stage pkg tag repo source up digest; do
  ref="ghcr.io/$NS/$pkg:$tag@$digest"
  result=$(cat "$tmp/$stage.result")
  cat "$tmp/$stage.err" >&2
  echo "$stage ${result:-failed}: $ref"
  echo "| $stage | \`$ref\` | ${result:-failed} |" >> "$SUMMARY"
  if [[ $result == ok ]]; then echo "$stage=$ref" >> "$OUT"; else fail=1; fi
done <<< "$entries"

(( fail == 0 )) && echo "All base images are published in ghcr.io/$NS as pinned."
exit "$fail"
