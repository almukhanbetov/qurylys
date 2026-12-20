#!/usr/bin/env bash
# Copies the official base images listed in .github/base-images/Dockerfile to
# GHCR without changes: the image index keeps its digest, with all
# architectures and build attestations.
#
#   mirror-base-images.sh <list> <namespace> [--check]
#
# For every image, before anything is written:
#   - the source (mirror.gcr.io only) must serve exactly the pinned digest;
#   - its build attestation (SLSA provenance) must name only the expected
#     source repository, at full commit hashes;
#   - an existing GHCR tag must already hold the same digest (a published tag
#     is never given other content).
# --check stops there and writes nothing. Without it the image is copied and
# the copy is checked again.
set -euo pipefail

die() { echo "::error::$*" >&2; exit 1; }

[[ $# -ge 2 && $# -le 3 ]] || die "usage: $0 <list> <namespace> [--check]"
LIST=$1 NS=$2 CHECK=false
[[ ${3:-} == --check ]] && CHECK=true
[[ -z ${3:-} || $CHECK == true ]] || die "unknown option $3"
[[ $NS =~ ^[a-z0-9-]+$ ]] || die "bad namespace '$NS'"
[[ -r $LIST ]] || die "cannot read $LIST"
SUMMARY=${GITHUB_STEP_SUMMARY:-/dev/null}

digest_of() { docker buildx imagetools inspect "$1" --format '{{.Manifest.Digest}}'; }

{
  echo "### Base images in GHCR"
  echo ""
  echo "| GHCR image | digest | source | provenance | access |"
  echo "|---|---|---|---|---|"
} >> "$SUMMARY"

mirror_one() {
  local target=$1 repo=$2 source=$3 tag=$4 digest=$5
  local src="$source@$digest" dst="ghcr.io/$NS/$target"
  echo "== $dst <- $source:$tag@$digest"

  local got
  got=$(digest_of "$src") || die "$src is not available"
  [[ $got == "$digest" ]] || die "$src serves $got"

  # Every source reference in the attestation must be the expected repository
  # at a full commit hash; an attestation without any reference is refused.
  local prov refs
  prov=$(docker buildx imagetools inspect "$src" --format '{{json .Provenance}}') \
    || die "$src: cannot read provenance"
  refs=$(grep -oE '"https://github\.com/[^"]*\.git(#[^"]*)?"' <<< "$prov" | tr -d '"' | sed 's/#.*//' | sort -u)
  [[ -n $refs ]] || die "$src: no source repository in provenance"
  [[ $refs == "$repo" ]] || die "$src: provenance names $(tr '\n' ' ' <<< "$refs"), expected $repo"
  local commits
  commits=$(grep -oE "${repo//./\\.}#[0-9a-f]{40}" <<< "$prov" | sed 's/.*#//' | sort -u | cut -c1-12 | paste -sd ' ')
  [[ -n $commits ]] || die "$src: provenance has no commit for $repo"
  echo "   provenance: $repo @ $commits"

  local current=""
  if current=$(digest_of "$dst" 2>/dev/null); then
    [[ $current == "$digest" ]] || die "$dst already exists with another digest: $current"
    echo "   already in GHCR"
  elif [[ $CHECK == true ]]; then
    echo "   not in GHCR yet (check only, nothing copied)"
  else
    docker buildx imagetools create -t "$dst" "$src"
    got=$(digest_of "$dst") || die "$dst: cannot read the copy"
    [[ $got == "$digest" ]] || die "$dst: copy has digest $got"
    echo "   copied"
  fi

  local access="not published"
  if [[ -n $current || $CHECK == false ]]; then
    # Anonymous read: tells whether the package is public.
    if DOCKER_CONFIG=$(mktemp -d) docker buildx imagetools inspect "$dst@$digest" > /dev/null 2>&1; then
      access="public"
    else
      access="private"
      echo "::warning::$dst is private: see docs/deployment.md, section 11"
    fi
  fi
  echo "| \`$dst@$digest\` | \`$digest\` | \`$source:$tag\` | $repo @ $commits | $access |" >> "$SUMMARY"
}

target="" repo="" n=0
while IFS= read -r line || [[ -n $line ]]; do
  if [[ $line =~ ^#\ mirror:\ ([a-z0-9-]+:[A-Za-z0-9._-]+)\ (https://github\.com/[A-Za-z0-9._-]+/[A-Za-z0-9._-]+\.git)$ ]]; then
    [[ -z $target ]] || die "mirror line for $target has no FROM"
    target=${BASH_REMATCH[1]} repo=${BASH_REMATCH[2]}
    continue
  fi
  [[ $line =~ ^FROM ]] || continue
  [[ -n $target ]] || die "FROM without a mirror line: $line"
  [[ $line =~ ^FROM\ (mirror\.gcr\.io/library/[a-z0-9-]+):([A-Za-z0-9._-]+)@(sha256:[0-9a-f]{64})(\ AS\ [a-z0-9]+)?$ ]] \
    || die "unexpected FROM (only mirror.gcr.io/library/<name>:<tag>@sha256:<digest>): $line"
  mirror_one "$target" "$repo" "${BASH_REMATCH[1]}" "${BASH_REMATCH[2]}" "${BASH_REMATCH[3]}"
  target="" n=$((n + 1))
done < "$LIST"
[[ -z $target ]] || die "mirror line for $target has no FROM"
(( n > 0 )) || die "no images in $LIST"
echo "$n images OK"
