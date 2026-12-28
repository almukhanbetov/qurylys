#!/usr/bin/env bash
# The test Android app for a local stand ("QURYLYS Стенд",
# kz.qurylys.qurylys_mobile.stand): installs next to the regular app and keeps
# its data and session apart. Never for production or Play (build.gradle.kts
# refuses an App Bundle of it).
#
#   scripts/stand-apk.sh [PORT]      # API of the stand, default 8193 (acceptance.sh)
#   STAND_NAME=k2a scripts/stand-apk.sh 8393   # another stand app, «QURYLYS K2A»
#                                    # (kz.qurylys.qurylys_mobile.stand.k2a), beside both apps
#
# The APK goes to flutter/release/stand/<date-time>-<commit>/ (ignored by git) with
# its .sha256 and BUILD-INFO.txt. The phone reaches the stand through
# `adb reverse tcp:PORT tcp:PORT`, so the address is localhost: no LAN, no
# cleartext to other hosts. Installation steps: flutter/README.md.
source "$(dirname "$0")/lib.sh"

PORT=${1:-8193}
[[ $PORT =~ ^[0-9]+$ ]] || die "port: $PORT"
FLUTTER=${FLUTTER_BIN:-flutter} # not FLUTTER: check-all uses FLUTTER=1 as a switch
if [[ $FLUTTER == flutter && -x $HOME/snap/flutter/common/flutter/bin/flutter ]]; then
  FLUTTER=$HOME/snap/flutter/common/flutter/bin/flutter
fi

NAME=${STAND_NAME:-}
[[ -z $NAME || $NAME =~ ^[a-z][a-z0-9]{0,15}$ ]] || die "STAND_NAME: lower-case letters and digits"
pkg=kz.qurylys.qurylys_mobile.stand${NAME:+.$NAME}
label="QURYLYS ${NAME:+${NAME^^}}"; [[ -n $NAME ]] || label="QURYLYS Стенд"
api="http://localhost:$PORT/api/v1"
defines=$WORK/stand-apk.json
printf '{\n  "API_BASE_URL": "%s"\n}\n' "$api" >"$defines"
sha=$(git -C "$ROOT" rev-parse --short=12 HEAD)
dirty=$([[ -n $(git -C "$ROOT" status --porcelain -- flutter) ]] && echo ", with uncommitted changes in flutter/" || true)
out=$ROOT/flutter/release/stand${NAME:+-$NAME}/$(date +%Y%m%d-%H%M)-$sha
apk=$out/qurylys-stand-$PORT.apk

step stand-apk none bash -c "cd flutter && ORG_GRADLE_PROJECT_qurylysStand=true ORG_GRADLE_PROJECT_qurylysStandName='$NAME' nice '$FLUTTER' build apk --release --dart-define-from-file='$defines'"
mkdir -p "$out"
cp "$ROOT/flutter/build/app/outputs/flutter-apk/app-release.apk" "$apk"
(cd "$out" && sha256sum "$(basename "$apk")" >"$(basename "$apk").sha256")
cat >"$out/BUILD-INFO.txt" <<EOF
app:      $label ($pkg), signed with the debug key
commit:   $sha$dirty
version:  $(awk '/^version:/ {print $2}' "$ROOT/flutter/pubspec.yaml")
api:      $api (adb reverse tcp:$PORT tcp:$PORT)
built:    $(date -u +%Y-%m-%dT%H:%MZ)
EOF
log "APK: $apk"
