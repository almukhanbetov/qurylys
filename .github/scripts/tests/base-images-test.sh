#!/usr/bin/env bash
# Tests of the base-image scripts against a fake registry (fake-docker/docker):
# no network, no Docker. Run from the repository root; CI runs it in
# registry-preflight.
#
# Scenarios: every image updated and published; image missing in GHCR; wrong
# tag; wrong digest; incomplete copy; missing linux/amd64; the same version
# rebuilt (twice on one day); failed publication; a published tag with other
# content; wrong provenance; a version outside the policy; a pull request that
# changes more than FROM lines; pins synchronised after publication; and the
# source check on mutated copies of a test checkout.
#
# The tests are isolated from the state of the repository: the list, the policy
# and the checkout they check are built here. Only the scripts, ci.yml and the
# non-FROM lines of the two Dockerfiles are taken from the repository. So a
# pull request whose list is wrong (for example a Dependabot update outside the
# policy) fails in check-image-sources and registry-preflight, which CI runs on
# the real files right after this self-test, and not in here.
set -euo pipefail

ROOT=$(pwd)
S=$ROOT/.github/scripts
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
export FAKE_REGISTRY=$T/registry PATH="$S/tests/fake-docker:$PATH"
export BASE_IMAGES_POLICY=$T/policy BASE_IMAGES_DATE=20261220
# The approved policy, as a fixture (ci/base-images/policy may differ in a pull request).
cat > "$BASE_IMAGES_POLICY" <<'EOF'
postgres16 ^16\.[0-9]+-trixie$ commit
postgres17 ^17\.[0-9]+-alpine3\.24$ commit
golang ^1\.27\.[0-9]+-alpine3\.24$ commit
node ^26\.[0-9]+\.[0-9]+-alpine3\.24$ commit
alpine ^3\.24\.[0-9]+$ commit
buildkit ^v0\.35\.[0-9]+$ tag https://github.com/opencontainers/runc.git https://github.com/containers/dnsname.git
EOF
export GITHUB_OUTPUT=/dev/null GITHUB_STEP_SUMMARY=/dev/null
pass=0
failed=0

ok() { echo "ok   - $1"; pass=$((pass + 1)); }
no() { echo "FAIL - $1"; failed=$((failed + 1)); }
# expect_ok <name> <command...>; expect_fail <name> <message part> <command...>
expect_ok() {
  local name=$1; shift
  if out=$("$@" 2>&1); then ok "$name"; else no "$name"; echo "$out" | sed 's/^/     /'; fi
}
expect_fail() {
  local name=$1 want=$2; shift 2
  if out=$("$@" 2>&1); then no "$name (succeeded)"; echo "$out" | sed 's/^/     /'
  elif [[ $out == *"$want"* ]]; then ok "$name"
  else no "$name (wrong error)"; echo "     want: $want"; echo "$out" | sed 's/^/     /'
  fi
}

# image <repo> <tag> <provenance repo> <commit|tag> [platform ...]: an upstream
# image with the given platforms (and an attestation each); prints its digest.
image() {
  python3 - "$FAKE_REGISTRY" "$@" <<'PY'
import hashlib, json, os, sys, uuid
root, repo, tag, prov_repo, mode, *platforms = sys.argv[1:]
platforms = platforms or ["linux/amd64", "linux/arm64"]
r = repo.replace("/", "_")
os.makedirs(f"{root}/blobs/{r}", exist_ok=True)
os.makedirs(f"{root}/tags/{r}", exist_ok=True)
os.makedirs(f"{root}/prov", exist_ok=True)
def put(obj):
    b = json.dumps(obj, sort_keys=True).encode()
    h = hashlib.sha256(b).hexdigest()
    open(f"{root}/blobs/{r}/{h}", "wb").write(b)
    return "sha256:" + h, len(b)
manifests = []
for p in platforms:
    os_, arch, *var = p.split("/")
    d, n = put({"schemaVersion": 2, "config": str(uuid.uuid4()), "platform": p})
    plat = {"os": os_, "architecture": arch}
    if var:
        plat["variant"] = var[0]
    manifests.append({"digest": d, "size": n, "platform": plat})
    a, n = put({"schemaVersion": 2, "attestation": d})
    manifests.append({"digest": a, "size": n, "platform": {"os": "unknown", "architecture": "unknown"}})
d, _ = put({"schemaVersion": 2, "mediaType": "application/vnd.oci.image.index.v1+json", "manifests": manifests})
open(f"{root}/tags/{r}/{tag}", "w").write(d)
ref = f"{prov_repo}#{'refs/tags/' + tag if mode == 'tag' else hashlib.sha1(d.encode()).hexdigest()}"
prov = {"SLSA": {"invocation": {"configSource": {"uri": ref}}}}
if "buildkit" in repo:
    prov["SLSA"]["materials"] = [{"uri": "https://github.com/opencontainers/runc.git#v1.5.2"}]
open(f"{root}/prov/{d.split(':')[1]}.json", "w").write(json.dumps(prov))
print(d)
PY
}

# list <file> <stage=tag@digest ...>: a list with the six real stages, GHCR
# tags equal to the upstream tags unless given as stage=ghcrtag/uptag@digest.
G=https://github.com
declare -A SRC=([postgres16]=library/postgres [postgres17]=library/postgres [golang]=library/golang
  [alpine]=library/alpine [node]=library/node [buildkit]=moby/buildkit)
declare -A PKG=([postgres16]=qurylys-postgres [postgres17]=qurylys-postgres [golang]=qurylys-golang
  [alpine]=qurylys-alpine [node]=qurylys-node [buildkit]=qurylys-buildkit)
declare -A PROV=([postgres16]=$G/docker-library/postgres.git [postgres17]=$G/docker-library/postgres.git
  [golang]=$G/docker-library/golang.git [alpine]=$G/alpinelinux/docker-alpine.git
  [node]=$G/nodejs/docker-node.git [buildkit]=$G/moby/buildkit.git)
STAGES=(postgres16 postgres17 golang alpine node buildkit)
list() {
  local out=$1 s spec ghcr up digest; shift
  local -A e=()
  for spec in "$@"; do e[${spec%%=*}]=${spec#*=}; done
  {
    echo "# test list"
    for s in "${STAGES[@]}"; do
      spec=${e[$s]}; digest=${spec#*@}; up=${spec%@*}; ghcr=$up
      [[ $up == */* ]] && { ghcr=${up%/*}; up=${up#*/}; }
      echo ""
      echo "# mirror: ${PKG[$s]}:$ghcr ${PROV[$s]}"
      echo "FROM mirror.gcr.io/${SRC[$s]}:$up@$digest AS $s"
    done
  } > "$out"
}
upstream() { # upstream <stage> <tag> [platform ...]: prints "<tag>@<digest>"
  local s=$1 tag=$2; shift 2
  local mode=commit; [[ $s == buildkit ]] && mode=tag
  echo "$tag@$(image "mirror.gcr.io/${SRC[$s]}" "$tag" "${PROV[$s]}" "$mode" "$@")"
}

# --- Base state: the six images as today, mirrored. ---
P16=$(upstream postgres16 16.16-trixie); P17=$(upstream postgres17 17.11-alpine3.24)
GO=$(upstream golang 1.27.4-alpine3.24); AL=$(upstream alpine 3.24.4)
NO=$(upstream node 26.13.1-alpine3.24); BK=$(upstream buildkit v0.35.2)
list "$T/main.list" postgres16="$P16" postgres17="$P17" golang="$GO" alpine="$AL" node="$NO" buildkit="$BK"

expect_fail "preflight: nothing copied yet -> missing" "is not published in GHCR" "$S/registry-preflight.sh" "$T/main.list"
expect_ok "mirror: copies all six images" "$S/mirror-base-images.sh" "$T/main.list" almukhanbetov
expect_ok "mirror: second run only re-verifies" "$S/mirror-base-images.sh" "$T/main.list" almukhanbetov
out=$(GITHUB_OUTPUT=$T/out "$S/registry-preflight.sh" "$T/main.list" 2>&1) && [[ $(wc -l < "$T/out") == 6 ]] \
  && grep -qx "postgres16=ghcr.io/almukhanbetov/qurylys-postgres:16.16-trixie@${P16#*@}" "$T/out" \
  && ok "preflight: all published, six checked references" || { no "preflight: all published"; echo "$out"; }

# --- Wrong tag: the GHCR tag points to other content. ---
cp "$FAKE_REGISTRY/tags/ghcr.io_almukhanbetov_qurylys-alpine/3.24.4" "$T/keep"
echo "${GO#*@}" > "$FAKE_REGISTRY/tags/ghcr.io_almukhanbetov_qurylys-alpine/3.24.4"
cp "$FAKE_REGISTRY/blobs/ghcr.io_almukhanbetov_qurylys-golang/${GO#*@sha256:}" "$FAKE_REGISTRY/blobs/ghcr.io_almukhanbetov_qurylys-alpine/"
expect_fail "preflight: wrong tag" "points to" "$S/registry-preflight.sh" "$T/main.list"
expect_fail "mirror: refuses to give a published tag other content" "already exists with another digest" \
  "$S/mirror-base-images.sh" "$T/main.list" almukhanbetov
cp "$T/keep" "$FAKE_REGISTRY/tags/ghcr.io_almukhanbetov_qurylys-alpine/3.24.4"

expect_fail "mirror: a registry error is not a free tag" "cannot read the registry" \
  env FAKE_INSPECT_FAIL=ghcr.io/almukhanbetov/qurylys-node "$S/mirror-base-images.sh" "$T/main.list" almukhanbetov

# --- Wrong digest: the list pins a digest nobody serves. ---
BAD=sha256:$(printf 'x' | sha256sum | cut -d' ' -f1)
list "$T/bad.list" postgres16="16.16-trixie@$BAD" postgres17="$P17" golang="$GO" alpine="$AL" node="$NO" buildkit="$BK"
expect_fail "mirror: wrong digest" "is not available" "$S/mirror-base-images.sh" "$T/bad.list" almukhanbetov
expect_fail "preflight: wrong digest" "is not published in GHCR" "$S/registry-preflight.sh" "$T/bad.list"

# --- Missing linux/amd64. ---
N2=$(upstream node 26.15.0-alpine3.24 linux/arm64 linux/s390x)
list "$T/arch.list" postgres16="$P16" postgres17="$P17" golang="$GO" alpine="$AL" node="$N2" buildkit="$BK"
expect_fail "mirror: no linux/amd64" "no linux/amd64 image" "$S/mirror-base-images.sh" "$T/arch.list" almukhanbetov
expect_fail "preflight: no linux/amd64" "has no linux/amd64 image" "$S/registry-preflight.sh" "$T/arch.list"

# --- Failed publication, then an incomplete copy. ---
G2=$(upstream golang 1.27.5-alpine3.24 linux/amd64 linux/arm64 linux/386)
list "$T/go.list" postgres16="$P16" postgres17="$P17" golang="$G2" alpine="$AL" node="$NO" buildkit="$BK"
expect_fail "mirror: publication fails" "copy failed" env FAKE_CREATE_FAIL=1 "$S/mirror-base-images.sh" "$T/go.list" almukhanbetov
expect_fail "preflight: after the failed publication" "is not published in GHCR" "$S/registry-preflight.sh" "$T/go.list"
expect_fail "mirror: incomplete copy" "incomplete copy" env FAKE_PARTIAL=1 "$S/mirror-base-images.sh" "$T/go.list" almukhanbetov
expect_fail "preflight: incomplete copy" "incomplete copy" "$S/registry-preflight.sh" "$T/go.list"
expect_fail "mirror --check: an incomplete copy already there" "incomplete copy" \
  "$S/mirror-base-images.sh" "$T/go.list" almukhanbetov --check
rm -rf "$FAKE_REGISTRY/tags/ghcr.io_almukhanbetov_qurylys-golang/1.27.5-alpine3.24"
expect_ok "mirror: the retry after the failures copies everything" "$S/mirror-base-images.sh" "$T/go.list" almukhanbetov

# --- Provenance. ---
A2=$(echo "3.24.5@$(image mirror.gcr.io/library/alpine 3.24.5 https://github.com/evil/docker-alpine.git commit)")
list "$T/prov.list" postgres16="$P16" postgres17="$P17" golang="$GO" alpine="$A2" node="$NO" buildkit="$BK"
expect_fail "mirror: provenance from another repository" "does not name" "$S/mirror-base-images.sh" "$T/prov.list" almukhanbetov

# --- Resolve a Dependabot pull request (main list -> PR list). ---
pr_list() { # pr_list <out> <stage> <new up@digest> [<from>]: a list (main.list) with one FROM changed
  python3 - "${4:-$T/main.list}" "$1" "$2" "$3" <<'PY'
import re, sys
src, out, stage, new = sys.argv[1:]
up, digest = new.split("@")
s = open(src).read()
s2 = re.sub(rf"^(FROM [^:]+):\S+@sha256:[0-9a-f]+ AS {stage}$", rf"\g<1>:{up}@{digest} AS {stage}", s, flags=re.M)
assert s2 != s
open(out, "w").write(s2)
PY
}
# Every image updated at once, then copied, pinned and checked.
P16b=$(upstream postgres16 16.17-trixie); P17b=$(upstream postgres17 17.12-alpine3.24)
G3=$(upstream golang 1.27.6-alpine3.24); A3=$(upstream alpine 3.24.6)
N3=$(upstream node 26.16.0-alpine3.24); B3=$(upstream buildkit v0.35.3)
cp "$T/main.list" "$T/pr.list"
for u in postgres16="$P16b" postgres17="$P17b" golang="$G3" alpine="$A3" node="$N3" buildkit="$B3"; do
  pr_list "$T/pr.tmp" "${u%%=*}" "${u#*=}" "$T/pr.list" && mv "$T/pr.tmp" "$T/pr.list"
done
expect_ok "resolve: all six updates allowed" "$S/resolve-base-images.sh" "$T/main.list" "$T/pr.list" "$T/resolved.list"
[[ $(grep -c '^# mirror: .*:\(16.17-trixie\|17.12-alpine3.24\|1.27.6-alpine3.24\|3.24.6\|26.16.0-alpine3.24\|v0.35.3\) ' "$T/resolved.list") == 6 ]] \
  && ok "resolve: new versions keep their upstream tags" || { no "resolve: tags"; cat "$T/resolved.list"; }
expect_fail "preflight: new references before publication" "is not published in GHCR" "$S/registry-preflight.sh" "$T/resolved.list"
expect_ok "mirror: publishes the six updates" "$S/mirror-base-images.sh" "$T/resolved.list" almukhanbetov
expect_ok "preflight: all six updates published" "$S/registry-preflight.sh" "$T/resolved.list"

# Pins in a copy of the real checkout move to the published references.
mkdir -p "$T/co/backend" "$T/co/frontend" "$T/co/ci/base-images" "$T/co/.github/workflows"
cp "$T/main.list" "$T/co/ci/base-images/Dockerfile"; cp "$BASE_IMAGES_POLICY" "$T/co/ci/base-images/policy"
cp "$ROOT/.github/workflows/ci.yml" "$T/co/.github/workflows/ci.yml"
for f in backend/Dockerfile frontend/Dockerfile; do
  sed -E "s#^FROM ghcr\.io/[^ ]+#FROM __${f%%/*}__#" "$ROOT/$f" > "$T/co/$f"
done
sed -i "s#__backend__ AS build#ghcr.io/almukhanbetov/qurylys-golang:1.27.4-alpine3.24@${GO#*@} AS build#; s#^FROM __backend__\$#FROM ghcr.io/almukhanbetov/qurylys-alpine:3.24.4@${AL#*@}#" "$T/co/backend/Dockerfile"
sed -i "s#__frontend__#ghcr.io/almukhanbetov/qurylys-node:26.13.1-alpine3.24@${NO#*@}#" "$T/co/frontend/Dockerfile"
echo 1.27.4 > "$T/co/backend/.go-version"; echo 26.13.1 > "$T/co/frontend/.nvmrc"
expect_ok "check-image-sources: the test checkout before the update" bash -c "cd '$T/co' && '$S/check-image-sources.sh'"
expect_ok "sync: pins move to the published references" "$S/sync-base-image-pins.sh" "$T/main.list" "$T/resolved.list" "$T/co"
expect_ok "check-image-sources: the synchronised checkout" bash -c "cd '$T/co' && '$S/check-image-sources.sh'"
[[ $(cat "$T/co/backend/.go-version") == 1.27.6 && $(cat "$T/co/frontend/.nvmrc") == 26.16.0 ]] \
  && grep -q "qurylys-golang:1.27.6-alpine3.24@${G3#*@} AS build" "$T/co/backend/Dockerfile" \
  && grep -q "qurylys-node:26.16.0-alpine3.24@${N3#*@}" "$T/co/frontend/Dockerfile" \
  && ok "sync: versions and Dockerfile pins updated" || no "sync: versions and Dockerfile pins updated"

# The same version rebuilt: dated tag, and a second rebuild that day gets .2.
P16r=$(upstream postgres16 16.16-trixie)
pr_list "$T/re.list" postgres16 "$P16r"
expect_ok "resolve: rebuild of the same version" "$S/resolve-base-images.sh" "$T/main.list" "$T/re.list" "$T/re.out"
grep -q "^# mirror: qurylys-postgres:16.16-trixie-20261220 " "$T/re.out" && ok "resolve: rebuild gets the dated tag" || no "resolve: dated tag"
expect_ok "mirror: publishes the rebuild" "$S/mirror-base-images.sh" "$T/re.out" almukhanbetov
P16s=$(upstream postgres16 16.16-trixie)
pr_list "$T/re2.list" postgres16 "$P16s"
"$S/resolve-base-images.sh" "$T/main.list" "$T/re2.list" "$T/re2.out" > /dev/null 2>&1 || true
grep -q "^# mirror: qurylys-postgres:16.16-trixie-20261220.2 " "$T/re2.out" 2>/dev/null \
  && ok "resolve: second rebuild that day gets .2" || no "resolve: second rebuild that day gets .2"

# Refusals.
pr_list "$T/major.list" postgres16 "$(upstream postgres16 18.7-trixie)"
expect_fail "resolve: PostgreSQL 18 is outside the policy" "outside the policy" "$S/resolve-base-images.sh" "$T/main.list" "$T/major.list" "$T/x"
A25=$(upstream alpine 3.25.1)
pr_list "$T/alp.list" alpine "$A25"
expect_fail "resolve: Alpine 3.25 is outside the policy" "outside the policy" "$S/resolve-base-images.sh" "$T/main.list" "$T/alp.list" "$T/x"
sed 's#docker-library/golang.git#evil/golang.git#' "$T/main.list" > "$T/edit.list"
expect_fail "resolve: a change beyond FROM lines" "changes more than FROM lines" "$S/resolve-base-images.sh" "$T/main.list" "$T/edit.list" "$T/x"
sed 's#mirror.gcr.io/library/alpine:#mirror.gcr.io/library/busybox:#' "$T/main.list" > "$T/src.list"
expect_fail "resolve: another source image" "stages or sources" "$S/resolve-base-images.sh" "$T/main.list" "$T/src.list" "$T/x"
sed 's#^FROM mirror.gcr.io/library/alpine:#FROM docker.io/library/alpine:#' "$T/main.list" > "$T/reg.list"
expect_fail "list: a registry other than mirror.gcr.io" "unexpected FROM" "$S/registry-preflight.sh" "$T/reg.list"

# check-image-sources on mutated copies of the synchronised test checkout
# (checked above), never of the repository's own files.
for case in hub expr nvmrc buildx; do
  rm -rf "$T/r"; cp -r "$T/co" "$T/r"
  case $case in
    hub) sed -i '0,/^FROM ghcr/s#^FROM ghcr\.io/[^ ]*#FROM docker.io/library/golang:1.27#' "$T/r/backend/Dockerfile"; want="not a pinned image" ;;
    expr) sed -i 's#\${{ needs.registry-preflight.outputs.postgres16 }}#${{ vars.PG }}#' "$T/r/.github/workflows/ci.yml"; want="only registry-preflight outputs" ;;
    nvmrc) echo 26.99.0 > "$T/r/frontend/.nvmrc"; want="frontend/.nvmrc is not" ;;
    buildx) sed -i '0,/driver-opts: image=/{/driver-opts: image=/d}' "$T/r/.github/workflows/ci.yml"; want="needs driver-opts" ;;
  esac
  expect_fail "check-image-sources: $case" "$want" bash -c "cd '$T/r' && '$S/check-image-sources.sh'"
done
# A version bumped in the list without its GHCR tag (Dependabot's Alpine 3.25.1
# in #37): refused, as is the version itself once the tag matches.
rm -rf "$T/r"; cp -r "$T/co" "$T/r"
sed -i -E 's#^(FROM mirror\.gcr\.io/library/alpine):[^@]+@\S+ AS alpine$#\1:3.25.1@'"${A25#*@}"' AS alpine#' "$T/r/ci/base-images/Dockerfile"
grep -q 'alpine:3.25.1@' "$T/r/ci/base-images/Dockerfile" || no "test setup: Alpine 3.25.1 in the list"
expect_fail "check-image-sources: version bumped without its GHCR tag" "does not match upstream tag 3.25.1" \
  bash -c "cd '$T/r' && '$S/check-image-sources.sh'"
sed -i -E 's#^(\# mirror: qurylys-alpine):\S+#\1:3.25.1#' "$T/r/ci/base-images/Dockerfile"
expect_fail "preflight: Alpine 3.25 is outside the policy" "outside the policy" "$S/registry-preflight.sh" "$T/r/ci/base-images/Dockerfile"

# --- Which pull requests the daily base-image-sync finishes. ---
python3 - "$T/candidates.json" <<'PY2'
import copy, json, sys
L = "ci/base-images/Dockerfile"
def c(n, **kw):
    pr = {"state": "open", "user": {"login": "dependabot[bot]"}, "labels": [],
          "head": {"ref": f"dependabot/docker/ci/base-images/library/x-{n}", "repo": {"full_name": "o/r"}},
          "base": {"ref": "main"}}
    d = {"number": n, "pr": pr, "files": [L], "authors": ["dependabot[bot]"], "behind_by": 0}
    for k, v in kw.items():
        if k == "pr":
            for path, val in v.items():
                cur = pr
                *ks, last = path.split(".")
                for x in ks: cur = cur[x]
                cur[last] = val
        else:
            d[k] = v
    return d
json.dump([
    c(41), c(40, pr={"user.login": "someone"}), c(42, pr={"head.repo": {"full_name": "fork/r"}}),
    c(43, pr={"base.ref": "dev"}), c(44, pr={"labels": [{"name": "base-image:needs-decision"}]}),
    c(45, files=[L, "ci.yml"]), c(46, authors=["dependabot[bot]", "github-actions[bot]"]),
    c(47, behind_by=3), c(48, pr={"state": "closed"}), c(49, pr={"head.ref": "dependabot/npm/x"}), c(39),
], open(sys.argv[1], "w"))
PY2
if sel=$("$S/select-base-image-prs.py" "$T/candidates.json" o/r ci/base-images/Dockerfile 2> "$T/skipped") \
  && [[ $sel == "[39, 41]" ]] && [[ $(wc -l < "$T/skipped") == 9 ]] \
  && grep -q '#40: skipped: not opened by Dependabot' "$T/skipped" \
  && grep -q '#42: skipped: branch of another repository' "$T/skipped" \
  && grep -q '#43: skipped: not into main' "$T/skipped" \
  && grep -q '#44: skipped: outside the policy' "$T/skipped" \
  && grep -q '#45: skipped: already synchronised' "$T/skipped" \
  && grep -q '#46: skipped: already synchronised' "$T/skipped" \
  && grep -q '#47: skipped: behind main' "$T/skipped" \
  && grep -q '#48: skipped: not open' "$T/skipped" \
  && grep -q '#49: skipped: not a base-image branch' "$T/skipped"; then
  ok "select: only untouched Dependabot base-image updates, with reasons for the rest"
else
  no "select: pull requests"; echo "     selected: ${sel:-}"; sed 's/^/     /' "$T/skipped"
fi

echo "$pass passed, $failed failed"
(( failed == 0 ))
