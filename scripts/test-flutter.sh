#!/usr/bin/env bash
# Flutter checks as in CI (ci.yml, job flutter): dependencies from the lock
# file, dart format, generated localisations up to date, analyze, unit and
# widget tests. Integration tests against a backend stay in CI.
#
#   scripts/test-flutter.sh [--analyze-only]
#
# FLUTTER_BIN: the flutter command (the snap one sometimes exits 255 without
# output; then use ~/snap/flutter/common/flutter/bin/flutter).
source "$(dirname "$0")/lib.sh"

FLUTTER=${FLUTTER_BIN:-flutter} # not FLUTTER: check-all uses FLUTTER=1 as a switch
if [[ $FLUTTER == flutter && -x $HOME/snap/flutter/common/flutter/bin/flutter ]]; then
  FLUTTER=$HOME/snap/flutter/common/flutter/bin/flutter
fi
DART=$(dirname "$FLUTTER")/dart
[[ -x $DART ]] || DART=dart

if [[ ${1:-} == --analyze-only ]]; then
  step flutter-analyze none bash -c "cd flutter && '$FLUTTER' analyze"
  exit
fi
code=0
step flutter-deps none bash -c "cd flutter && '$FLUTTER' pub get --enforce-lockfile" || exit 1
step flutter-format none bash -c "cd flutter && '$DART' format --output=none --set-exit-if-changed lib test" || code=1
# Generated files must match the ARB files: compared before and after, so an
# uncommitted change of a branch is checked as well as a committed one.
step flutter-l10n none bash -c "cd flutter && before=\$(md5sum lib/l10n/*) && '$FLUTTER' gen-l10n && diff <(echo \"\$before\") <(md5sum lib/l10n/*)" || code=1
step flutter-analyze none bash -c "cd flutter && '$FLUTTER' analyze" || code=1
step flutter-test flutter bash -c "cd flutter && '$FLUTTER' test --exclude-tags integration" || code=1
exit $code
