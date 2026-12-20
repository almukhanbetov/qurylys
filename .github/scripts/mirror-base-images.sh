#!/usr/bin/env bash
# Copies the official base images listed in ci/base-images/Dockerfile to
# GHCR without changes: the image index keeps its digest, with all
# architectures and build attestations.
#
#   mirror-base-images.sh <list> <namespace> [--check]
#
# The version policy is ci/base-images/policy next to the list, or the file
# named by BASE_IMAGES_POLICY (base-image-sync.yml passes the one from main).
#
# For every image, before anything is written:
#   - its version must be allowed by the policy, and its GHCR tag must be the
#     upstream tag or the upstream tag with a rebuild date;
#   - the source (mirror.gcr.io only) must serve exactly the pinned digest;
#   - its build attestation (SLSA provenance) must name the expected source
#     repository (at a full commit hash, or for BuildKit at the release tag)
#     and no repository the policy does not allow;
#   - an existing GHCR tag must already hold the same digest (a published tag
#     is never given other content).
# --check stops there and writes nothing. Without it the image is copied.
# After copying, and for every copy already there, the GHCR index and every
# manifest it lists (all platforms and attestations) are fetched by digest and
# their bytes checked: an incomplete copy fails.
set -euo pipefail
# shellcheck source=base-images-lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/base-images-lib.sh"

[[ $# -ge 2 && $# -le 3 ]] || die "usage: $0 <list> <namespace> [--check]"
LIST=$1 NS=$2 CHECK=false
[[ ${3:-} == --check ]] && CHECK=true
[[ -z ${3:-} || $CHECK == true ]] || die "unknown option $3"
[[ $NS =~ ^[a-z0-9-]+$ ]] || die "bad namespace '$NS'"
POLICY=${BASE_IMAGES_POLICY:-$(dirname "$LIST")/policy}
SUMMARY=${GITHUB_STEP_SUMMARY:-/dev/null}

entries=$(parse_list "$LIST") || exit 1
# shellcheck disable=SC2046 # one word per stage
check_stages "$POLICY" $(cut -d' ' -f1 <<< "$entries") || exit 1

{
  echo "### Base images in GHCR"
  echo ""
  echo "| GHCR image | source | provenance | platforms | access |"
  echo "|---|---|---|---|---|"
} >> "$SUMMARY"

mirror_one() {
  local stage=$1 pkg=$2 tag=$3 repo=$4 source=$5 up=$6 digest=$7
  local src="$source@$digest" dst="ghcr.io/$NS/$pkg:$tag" got prov origin current platforms
  echo "== $dst <- $source:$up@$digest"

  check_policy "$POLICY" "$stage" "$up"
  got=$(tag_digest "$src") || exit 1
  [[ -n $got ]] || die "$src is not available"
  [[ $got == "$digest" ]] || die "$src serves $got"

  prov=$(docker buildx imagetools inspect "$src" --format '{{json .Provenance}}') \
    || die "$src: cannot read provenance"
  origin=$(check_provenance "$POLICY" "$stage" "$repo" "$up" "$prov") || exit 1
  echo "   provenance: $repo @ $origin"

  current=$(tag_digest "$dst") || exit 1
  if [[ -n $current ]]; then
    [[ $current == "$digest" ]] || die "$dst already exists with another digest: $current"
    echo "   already in GHCR"
  elif [[ $CHECK == true ]]; then
    echo "   not in GHCR yet (check only, nothing copied)"
    echo "| \`$dst@$digest\` | \`$source:$up\` | $repo @ $origin | not copied | - |" >> "$SUMMARY"
    return
  else
    docker buildx imagetools create -t "$dst" "$src" || die "$dst: copy failed"
    current=$(tag_digest "$dst") || exit 1
    [[ $current == "$digest" ]] || die "$dst: the copy has digest '${current:-none}', expected $digest"
    echo "   copied"
  fi

  platforms=$(verify_copy "ghcr.io/$NS/$pkg" "$digest" "$dst") || exit 1
  echo "   complete: $platforms"

  # Anonymous read: tells whether the package is public.
  local access="public"
  if ! DOCKER_CONFIG=$(mktemp -d) docker buildx imagetools inspect "$dst@$digest" > /dev/null 2>&1; then
    access="private"
    echo "::warning::$dst is private: see docs/deployment.md, section 11"
  fi
  echo "| \`$dst@$digest\` | \`$source:$up\` | $repo @ $origin | $platforms | $access |" >> "$SUMMARY"
}

n=0
while read -r stage pkg tag repo source up digest; do
  mirror_one "$stage" "$pkg" "$tag" "$repo" "$source" "$up" "$digest"
  n=$((n + 1))
done <<< "$entries"
echo "$n images OK"
