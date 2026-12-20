#!/usr/bin/env bash
# Fails if CI or an image build would pull an image from anywhere but our GHCR.
#
# Checks backend/Dockerfile, frontend/Dockerfile and .github/workflows/ci.yml
# against the list ci/base-images/Dockerfile:
#   - every FROM (except earlier build stages) is
#     ghcr.io/<namespace>/qurylys-<name>:<tag>@sha256:<digest> and is in the
#     list with the same tag and digest;
#   - in ci.yml every image (image:, BuildKit image=) is either such a
#     reference or exactly ${{ needs.registry-preflight.outputs.<stage> }}
#     for a stage of the list (or the matrix value that carries one);
#   - backend/.go-version and frontend/.nvmrc name the Go and Node.js versions
#     of the list;
#   - no other registry is named.
# Run from the repository root.
set -euo pipefail
# shellcheck source=base-images-lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/base-images-lib.sh"

LIST=ci/base-images/Dockerfile
DOCKERFILES=(backend/Dockerfile frontend/Dockerfile)
WORKFLOW=.github/workflows/ci.yml
REF="ghcr\.io/$NS/qurylys-[a-z0-9-]+:[A-Za-z0-9._-]+@sha256:[0-9a-f]{64}"
fail=0
bad() { echo "::error::$*"; fail=1; }

entries=$(parse_list "$LIST") || exit 1
declare -A mirrored=() stages=() version=()
while read -r stage pkg tag repo source up digest; do
  mirrored["ghcr.io/$NS/$pkg:$tag@$digest"]=1
  stages[$stage]=1
  version[$stage]=${up%%-*}
done <<< "$entries"

for f in "${DOCKERFILES[@]}"; do
  built=()
  while read -r image stage; do
    if [[ " ${built[*]} " == *" $image "* ]]; then :
    elif ! [[ $image =~ ^$REF$ ]]; then bad "$f: FROM $image is not a pinned image from our GHCR"
    elif [[ -z ${mirrored[$image]:-} ]]; then bad "$f: FROM $image is not in $LIST"
    fi
    [[ -n $stage ]] && built+=("$stage")
  done < <(sed -nE 's/^FROM[[:space:]]+(--platform=[^[:space:]]+[[:space:]]+)?([^[:space:]]+)([[:space:]]+AS[[:space:]]+([^[:space:]]+))?.*/\2 \4/Ip' "$f")
done

# image: values and BuildKit's "image=" driver option.
check_ci_image() {
  local image=$1
  if [[ $image =~ ^\$\{\{\ needs\.registry-preflight\.outputs\.([a-z0-9]+)\ \}\}$ ]]; then
    [[ -n ${stages[${BASH_REMATCH[1]}]:-} ]] || bad "$WORKFLOW: image $image: no stage ${BASH_REMATCH[1]} in $LIST"
  elif [[ $image == '${{ matrix.db.image }}' ]]; then :
  elif [[ $image == '${{'* ]]; then bad "$WORKFLOW: image $image: only registry-preflight outputs may be used"
  elif ! [[ $image =~ ^$REF$ ]]; then bad "$WORKFLOW: image $image is not a pinned image from our GHCR"
  elif [[ -z ${mirrored[$image]:-} ]]; then bad "$WORKFLOW: image $image is not in $LIST"
  fi
}
while IFS= read -r image; do check_ci_image "$image"
done < <(sed -nE 's/^[[:space:]]*(image|[A-Z_]*IMAGE):[[:space:]]*(\$\{\{[^}]*\}\}|[^[:space:]#]+).*/\2/p' "$WORKFLOW" | grep -vE '^ghcr\.io/[^:@]+$|^\$\{\{ env\.')
while IFS= read -r image; do check_ci_image "$image"
done < <(sed -nE 's/.*driver-opts:[[:space:]]*image=(\$\{\{[^}]*\}\}|[^[:space:]#]+).*/\1/p' "$WORKFLOW")
# Without image= setup-buildx-action would pull moby/buildkit from Docker Hub.
[[ $(grep -cE 'uses:[[:space:]]*docker/setup-buildx-action@' "$WORKFLOW") == "$(grep -cE 'driver-opts:[[:space:]]*image=' "$WORKFLOW")" ]] \
  || bad "$WORKFLOW: every docker/setup-buildx-action needs driver-opts: image=<our BuildKit>"

# Tool versions installed by CI follow the base images.
[[ $(tr -d '[:space:]' < backend/.go-version) == "${version[golang]:-}" ]] \
  || bad "backend/.go-version is not ${version[golang]:-?} (Go in $LIST)"
[[ $(tr -d '[:space:]' < frontend/.nvmrc) == "${version[node]:-}" ]] \
  || bad "frontend/.nvmrc is not ${version[node]:-?} (Node.js in $LIST)"

# No other registry may be named anywhere in these files.
if grep -nE 'public\.ecr\.aws|docker\.io|registry-1\.docker|mirror\.gcr\.io' "${DOCKERFILES[@]}" "$WORKFLOW"; then
  bad "a registry other than ghcr.io is named above"
fi

(( fail == 0 )) && echo "All images come from ghcr.io/$NS (${#mirrored[@]} mirrored base images)."
exit "$fail"
