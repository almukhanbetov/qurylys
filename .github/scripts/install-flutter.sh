#!/usr/bin/env bash
# Installs the pinned Flutter SDK from the official release archive and checks
# its SHA-256 before unpacking. Used by the flutter jobs in ci.yml.
#   FLUTTER_VERSION, FLUTTER_SHA256  pinned in ci.yml
set -euo pipefail

: "${FLUTTER_VERSION:?}" "${FLUTTER_SHA256:?}" "${RUNNER_TEMP:?}" "${GITHUB_PATH:?}"

archive="flutter_linux_${FLUTTER_VERSION}-stable.tar.xz"
url="https://storage.googleapis.com/flutter_infra_release/releases/stable/linux/${archive}"

cd "$RUNNER_TEMP"
curl -fsSL --retry 3 -o "$archive" "$url"
echo "${FLUTTER_SHA256}  ${archive}" | sha256sum -c -
tar -xJf "$archive"
rm -f "$archive"

echo "$RUNNER_TEMP/flutter/bin" >> "$GITHUB_PATH"
"$RUNNER_TEMP/flutter/bin/flutter" --disable-analytics >/dev/null
"$RUNNER_TEMP/flutter/bin/flutter" --version
