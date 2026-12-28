#!/usr/bin/env bash
# Installs the stand app «QURYLYS Стенд» (scripts/stand-apk.sh) on a real
# Android phone connected by USB and connects it to the acceptance stand:
# checks the APK against its .sha256, `adb install -r` (the regular app and its
# data are not touched), `adb reverse tcp:PORT tcp:PORT` (the phone reaches
# the stand as localhost, nothing on the LAN), checks the API from the phone
# and starts the app. No emulators: a device whose serial starts with
# "emulator-" is refused.
#
#   scripts/stand-phone.sh [APK]     default: the newest flutter/release/stand/*/qurylys-stand-*.apk
#   STAND_NAME=k2a …                 the «QURYLYS K2A» app (flutter/release/stand-k2a/)
#   ADB_SERIAL=<id> …                when several devices are connected
#   scripts/stand-phone.sh reverse   only `adb reverse` again (after replugging the cable)
source "$(dirname "$0")/lib.sh"

NAME=${STAND_NAME:-}
command -v adb >/dev/null || die "adb is not installed"
mapfile -t devices < <(adb devices | awk 'NR > 1 && $2 == "device" {print $1}')
SERIAL=${ADB_SERIAL:-}
if [[ -z $SERIAL ]]; then
  [[ ${#devices[@]} -gt 0 ]] || die "no phone: connect it by USB with USB debugging on and accept the computer (adb devices)"
  [[ ${#devices[@]} -eq 1 ]] || die "several devices (${devices[*]}): set ADB_SERIAL"
  SERIAL=${devices[0]}
fi
[[ $SERIAL != emulator-* ]] || die "$SERIAL is an emulator: only a real phone"
a() { adb -s "$SERIAL" "$@"; }
log "phone $SERIAL: $(a shell getprop ro.product.model | tr -d '\r'), Android $(a shell getprop ro.build.version.release | tr -d '\r')"

reverse() {
  local port=$1
  a reverse "tcp:$port" "tcp:$port" >/dev/null
  curl -fsS "http://127.0.0.1:$port/api/v1/health" >/dev/null || die "the stand API does not answer on :$port (scripts/acceptance.sh up)"
  a shell curl -fsS "http://127.0.0.1:$port/api/v1/health" >/dev/null 2>&1 || die "the phone does not reach localhost:$port through adb reverse"
  log "phone → localhost:$port connected (adb reverse, checked from the phone)"
}

if [[ ${1:-} == reverse ]]; then reverse "${2:-8193}"; exit; fi

apk=${1:-$(ls -t "$ROOT"/flutter/release/stand${NAME:+-$NAME}/*/qurylys-stand-*.apk 2>/dev/null | head -1)}
[[ -f $apk ]] || die "no APK: make stand-apk"
( cd "$(dirname "$apk")" && sha256sum -c --quiet "$(basename "$apk").sha256" ) || die "checksum mismatch: $apk"
# The package is the one the APK was built as (BUILD-INFO.txt).
PKG=$(sed -n 's#^app:.*(\(kz\.qurylys\.qurylys_mobile\.stand[a-z0-9.]*\)).*#\1#p' "$(dirname "$apk")/BUILD-INFO.txt")
[[ -n $PKG ]] || die "no stand package in BUILD-INFO.txt"
port=$(sed -n 's#^api: *http://localhost:\([0-9]*\)/.*#\1#p' "$(dirname "$apk")/BUILD-INFO.txt")
[[ $port =~ ^[0-9]+$ ]] || die "no API port in BUILD-INFO.txt"
log "APK $(basename "$(dirname "$apk")") for the stand API :$port"
out=$(a install -r "$apk" 2>&1) || {
  echo "$out" >&2
  [[ $out == *INSTALL_FAILED_UPDATE_INCOMPATIBLE* ]] && die "another signature is installed: adb -s $SERIAL uninstall $PKG (its data is removed), then run again"
  [[ $out == *INSTALL_FAILED_USER_RESTRICTED* ]] && die "confirm the installation on the phone (MIUI: Developer options → Install via USB)"
  die "install failed"
}
log "installed: $PKG $(a shell dumpsys package "$PKG" | sed -n 's/^ *versionName=//p' | head -1 | tr -d '\r')"
reverse "$port"
a shell monkey -p "$PKG" -c android.intent.category.LAUNCHER 1 >/dev/null 2>&1 || true
a shell dumpsys window | grep -q 'isKeyguardShowing=true' && log "the phone is locked: unlock it to see the app"
log "started $PKG; sign-in codes: ${NAME:+STAND=$NAME }scripts/acceptance.sh code <email>"
