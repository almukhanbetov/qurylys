#!/usr/bin/env bash
# Fails if CI or an image build would pull an image from anywhere but our GHCR.
#
# Checks backend/Dockerfile, frontend/Dockerfile and .github/workflows/ci.yml:
#   - every FROM (except earlier build stages) and every image: is
#     ghcr.io/almukhanbetov/qurylys-<name>:<tag>@sha256:<digest>;
#   - every base image is one that mirror-base-images.yml copies
#     (.github/base-images/Dockerfile), with the same tag and digest.
# Run from the repository root.
set -euo pipefail

LIST=.github/base-images/Dockerfile
DOCKERFILES=(backend/Dockerfile frontend/Dockerfile)
WORKFLOW=.github/workflows/ci.yml
REF='ghcr\.io/almukhanbetov/qurylys-[a-z0-9-]+:[A-Za-z0-9._-]+@sha256:[0-9a-f]{64}'
fail=0
bad() { echo "::error::$*"; fail=1; }

# Base images that the mirror makes: "<package>:<tag>@<digest>".
declare -A mirrored=()
target=""
while IFS= read -r line; do
  if [[ $line =~ ^#\ mirror:\ ([^ ]+) ]]; then target=${BASH_REMATCH[1]}; continue; fi
  if [[ $line =~ ^FROM\ .*@(sha256:[0-9a-f]{64}) && -n $target ]]; then
    mirrored["ghcr.io/almukhanbetov/$target@${BASH_REMATCH[1]}"]=1
    target=""
  fi
done < "$LIST"
(( ${#mirrored[@]} > 0 )) || bad "$LIST lists no images"

for f in "${DOCKERFILES[@]}"; do
  stages=()
  while read -r image stage; do
    if [[ " ${stages[*]} " == *" $image "* ]]; then :
    elif ! [[ $image =~ ^$REF$ ]]; then bad "$f: FROM $image is not a pinned image from our GHCR"
    elif [[ -z ${mirrored[$image]:-} ]]; then bad "$f: FROM $image is not in $LIST"
    fi
    [[ -n $stage ]] && stages+=("$stage")
  done < <(sed -nE 's/^FROM[[:space:]]+(--platform=[^[:space:]]+[[:space:]]+)?([^[:space:]]+)([[:space:]]+AS[[:space:]]+([^[:space:]]+))?.*/\2 \4/Ip' "$f")
done

# image: lines and the BuildKit image (made by mirror-buildkit.yml).
while read -r image; do
  [[ $image == '${{'* ]] && continue
  if ! [[ $image =~ ^$REF$ ]]; then bad "$WORKFLOW: image $image is not a pinned image from our GHCR"
  elif [[ $image != ghcr.io/almukhanbetov/qurylys-buildkit:* && -z ${mirrored[$image]:-} ]]; then
    bad "$WORKFLOW: image $image is not in $LIST"
  fi
done < <(sed -nE 's/^[[:space:]]*(image|BUILDKIT_IMAGE):[[:space:]]*([^[:space:]#]+).*/\2/p' "$WORKFLOW")

# No other registry may be named anywhere in these files.
if grep -nE 'public\.ecr\.aws|docker\.io|registry-1\.docker|mirror\.gcr\.io' "${DOCKERFILES[@]}" "$WORKFLOW"; then
  bad "a registry other than ghcr.io is named above"
fi

(( fail == 0 )) && echo "All images come from ghcr.io/almukhanbetov (${#mirrored[@]} mirrored base images)."
exit "$fail"
