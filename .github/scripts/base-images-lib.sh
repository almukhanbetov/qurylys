# Shared by the base-image scripts: reads the list ci/base-images/Dockerfile and
# the version policy ci/base-images/policy. Source it; do not run it.
#
# A list entry is two lines:
#   # mirror: <GHCR package>:<GHCR tag> <provenance repository>
#   FROM mirror.gcr.io/<image>:<upstream tag>@sha256:<digest> AS <stage>
# <image> is library/<name> (official images) or moby/buildkit. The GHCR tag is
# the upstream tag, or the upstream tag with a rebuild date
# (<tag>-YYYYMMDD, then <tag>-YYYYMMDD.2, ...) when the same version was
# rebuilt: a published tag never gets other content.
#
# A policy line:
#   <stage> <allowed upstream tag, anchored ERE> <commit|tag> [repository ...]
# commit: the provenance must name the repository at a full commit hash;
# tag: at refs/tags/<upstream tag>. Further repositories are allowed to appear
# in the provenance as build inputs (BuildKit names runc and dnsname).

# shellcheck shell=bash

NS=${BASE_IMAGES_NAMESPACE:-almukhanbetov}
REQUIRED_PLATFORMS=${REQUIRED_PLATFORMS:-linux/amd64}

die() { echo "::error::$*" >&2; exit 1; }
# Functions that die are often called in $(...): callers capture the output
# first (x=$(f) || exit 1) instead of reading it through <(...), which would
# hide the failure.

# parse_list <list>: one line per image, in list order (LENIENT_TAGS=1 skips the
# tag check, for a Dependabot list whose mirror lines are not updated yet):
#   <stage> <package> <ghcr-tag> <repo> <source> <upstream-tag> <digest>
parse_list() {
  local list=$1 line pkg="" tag="" repo="" n=0
  local -A seen=()
  [[ -r $list ]] || die "cannot read $list"
  while IFS= read -r line || [[ -n $line ]]; do
    if [[ $line =~ ^#\ mirror:\ (qurylys-[a-z0-9-]+):([A-Za-z0-9._-]+)\ (https://github\.com/[A-Za-z0-9._-]+/[A-Za-z0-9._-]+\.git)$ ]]; then
      [[ -z $pkg ]] || die "$list: mirror line for $pkg:$tag has no FROM"
      pkg=${BASH_REMATCH[1]} tag=${BASH_REMATCH[2]} repo=${BASH_REMATCH[3]}
      continue
    fi
    [[ $line =~ ^#\ mirror: ]] && die "$list: malformed mirror line: $line"
    [[ $line =~ ^FROM ]] || continue
    [[ -n $pkg ]] || die "$list: FROM without a mirror line: $line"
    [[ $line =~ ^FROM\ (mirror\.gcr\.io/(library/[a-z0-9-]+|moby/buildkit)):([A-Za-z0-9._-]+)@(sha256:[0-9a-f]{64})\ AS\ ([a-z0-9]+)$ ]] \
      || die "$list: unexpected FROM (only mirror.gcr.io/library/<name> or mirror.gcr.io/moby/buildkit, :<tag>@sha256:<digest> AS <stage>): $line"
    local source=${BASH_REMATCH[1]} up=${BASH_REMATCH[3]} digest=${BASH_REMATCH[4]} stage=${BASH_REMATCH[5]}
    [[ -z ${seen[$stage]:-} ]] || die "$list: stage $stage appears twice"
    seen[$stage]=1
    [[ ${LENIENT_TAGS:-} == 1 ]] || ghcr_tag_ok "$up" "$tag" || die "$list: GHCR tag $pkg:$tag does not match upstream tag $up (expected $up or $up-YYYYMMDD[.N])"
    echo "$stage $pkg $tag $repo $source $up $digest"
    pkg="" tag="" repo="" n=$((n + 1))
  done < "$list"
  [[ -z $pkg ]] || die "$list: mirror line for $pkg:$tag has no FROM"
  (( n > 0 )) || die "$list: no images"
}

# ghcr_tag_ok <upstream tag> <ghcr tag>
ghcr_tag_ok() {
  local up=$1 tag=$2
  [[ $tag == "$up" ]] && return 0
  [[ ${tag:0:${#up}} == "$up" && ${tag:${#up}} =~ ^-[0-9]{8}(\.[0-9]+)?$ ]]
}

# policy_line <policy> <stage>: prints "<regex> <mode> [repo ...]" or fails.
policy_line() {
  local policy=$1 stage=$2 s rest
  [[ -r $policy ]] || die "cannot read $policy"
  while read -r s rest; do
    [[ -z $s || $s == \#* ]] && continue
    [[ $s == "$stage" ]] && { echo "$rest"; return 0; }
  done < "$policy"
  die "$policy: no rule for stage $stage (a new base image needs a rule)"
}

# check_policy <policy> <stage> <upstream tag>
check_policy() {
  local policy=$1 stage=$2 up=$3 regex mode rule
  rule=$(policy_line "$policy" "$stage") || exit 1
  read -r regex mode _ <<< "$rule"
  [[ $mode == commit || $mode == tag ]] || die "$policy: stage $stage: mode must be commit or tag"
  [[ $up =~ $regex ]] \
    || die "$stage: version $up is outside the policy ($regex in $policy): a decision for the owner, not an automatic update"
}

# check_provenance <policy> <stage> <repo> <upstream tag> <provenance json>
# Prints the commits (or the tag) that the provenance names for <repo>.
check_provenance() {
  local policy=$1 stage=$2 repo=$3 up=$4 prov=$5 regex mode extras refs r rule
  rule=$(policy_line "$policy" "$stage") || exit 1
  read -r regex mode extras <<< "$rule"
  refs=$(grep -oE '"https://github\.com/[^"]*\.git(#[^"]*)?"' <<< "$prov" | tr -d '"' | sed 's/#.*//' | sort -u)
  [[ -n $refs ]] || die "$stage: no source repository in provenance"
  grep -qxF "$repo" <<< "$refs" || die "$stage: provenance does not name $repo"
  while read -r r; do
    [[ $r == "$repo" || " $extras " == *" $r "* ]] || die "$stage: provenance names $r, not allowed for this image"
  done <<< "$refs"
  if [[ $mode == commit ]]; then
    local commits
    commits=$(grep -oE "${repo//./\\.}#[0-9a-f]{40}" <<< "$prov" | sed 's/.*#//' | sort -u | cut -c1-12 | paste -sd ' ')
    [[ -n $commits ]] || die "$stage: provenance has no commit for $repo"
    echo "$commits"
  else
    grep -qF "\"$repo#refs/tags/$up\"" <<< "$prov" || die "$stage: provenance does not name $repo at refs/tags/$up"
    echo "refs/tags/$up"
  fi
}

# check_stages <policy> <stage ...>: every stage has a rule and every rule a stage.
check_stages() {
  local policy=$1 s rest; shift
  local -A listed=()
  for s in "$@"; do listed[$s]=1; policy_line "$policy" "$s" > /dev/null || exit 1; done
  while read -r s rest; do
    [[ -z $s || $s == \#* ]] && continue
    [[ -n ${listed[$s]:-} ]] || die "$policy: rule for $s, which is not in the list"
  done < "$policy"
}

# raw <ref>: the manifest bytes, unchanged.
raw() { docker buildx imagetools inspect --raw "$1"; }

# fetch <ref@sha256:digest> <file>: saves the manifest and succeeds only if the
# registry serves it and its bytes hash to the digest (the bytes are hashed
# from the file: a shell variable would drop trailing newlines).
fetch() {
  local ref=$1 file=$2 want=${1##*@sha256:} got
  [[ $want =~ ^[0-9a-f]{64}$ ]] || die "fetch: $ref has no digest"
  raw "$ref" > "$file" 2> /dev/null || return 1
  got=$(sha256sum < "$file" | cut -d' ' -f1)
  [[ $got == "$want" ]]
}

# tag_digest <repo:tag>: the digest a tag points to; empty only when the
# registry answers "not found". Any other failure (network, auth) dies: it must
# never be taken for a free tag, which would then be overwritten.
tag_digest() {
  local out
  if out=$(docker buildx imagetools inspect "$1" --format '{{.Manifest.Digest}}' 2>&1); then
    [[ $out =~ ^sha256:[0-9a-f]{64}$ ]] || die "$1: unexpected answer: $out"
    echo "$out"
  elif [[ $out == *"not found"* ]]; then
    :
  else
    die "$1: cannot read the registry: $out"
  fi
}

# children <index file>: "<digest> <os/arch[/variant]>" per manifest in an index.
children() {
  python3 -c '
import json, sys
m = json.load(sys.stdin)
if "manifests" not in m:
    sys.exit("not an image index")
for x in m["manifests"]:
    p = x.get("platform") or {}
    name = "/".join(v for v in (p.get("os", "unknown"), p.get("architecture", "unknown"), p.get("variant", "")) if v)
    print(x["digest"], name)
' < "$1"
}

# verify_copy <repo> <digest> <label>: the index and every manifest it lists
# (all platforms and attestations) are in <repo> with their exact digests, and
# the required platforms are there. Prints the platforms.
verify_copy() {
  local repo=$1 digest=$2 label=$3 tmp d p kids platforms="" missing=""
  tmp=$(mktemp -d)
  fetch "$repo@$digest" "$tmp/index" || { rm -rf "$tmp"; die "$label: $repo@$digest is not in the registry (or serves other content)"; }
  kids=$(children "$tmp/index") || { rm -rf "$tmp"; die "$label: $repo@$digest is not a multi-platform image index"; }
  while read -r d p; do
    fetch "$repo@$d" "$tmp/child" || missing+=" $p($d)"
    [[ $p == unknown/unknown ]] || platforms+="$p "
  done <<< "$kids"
  rm -rf "$tmp"
  [[ -z $missing ]] || die "$label: incomplete copy, missing manifests:$missing"
  for p in $REQUIRED_PLATFORMS; do
    [[ " $platforms " == *" $p "* ]] || die "$label: no $p image"
  done
  echo "${platforms% }"
}
