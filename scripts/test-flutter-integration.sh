#!/usr/bin/env bash
# The Flutter integration tests against a real backend, as the CI job
# flutter-integration (ci.yml): a fresh database qurylys_e2e in the PostgreSQL
# 16 test container (scripts/pg.sh, libc C.UTF-8 like production), migrations,
# demo seed, a super administrator, the API on 127.0.0.1:8381 with mail to a
# local outbox, then `flutter test test/integration/api_smoke_test.dart`.
# Never the stands, a shared database or production. The API is stopped and
# the database removed afterwards.
#
#   scripts/test-flutter-integration.sh
source "$(dirname "$0")/lib.sh"

FLUTTER=${FLUTTER_BIN:-flutter}
if [[ $FLUTTER == flutter && -x $HOME/snap/flutter/common/flutter/bin/flutter ]]; then
  FLUTTER=$HOME/snap/flutter/common/flutter/bin/flutter
fi
T=$WORK/flutter-integration PORT=8381
rm -rf "$T" && mkdir -p "$T/outbox" "$T/bin" && chmod 700 "$T"

"$SCRIPTS_DIR/pg.sh" up 16
admin_db=$("$SCRIPTS_DIR/pg.sh" url 16 postgres)
export DATABASE_URL; DATABASE_URL=$("$SCRIPTS_DIR/pg.sh" url 16 qurylys_e2e)
psql -q "$admin_db" -c 'DROP DATABASE IF EXISTS qurylys_e2e WITH (FORCE)' -c 'CREATE DATABASE qurylys_e2e'

export APP_ENV=development HTTP_ADDR=127.0.0.1:$PORT CONTACT_DELIVERY=local CONTACT_LOCAL_DIR=$T/outbox
export QURYLYS_API_BASE_URL=http://127.0.0.1:$PORT/api/v1 QURYLYS_OUTBOX=$T/outbox
export QURYLYS_ADMIN_CONTACT=ci-admin@example.kz QURYLYS_ADMIN_PASSWORD_FILE=$T/admin-password
( cd "$ROOT/backend" && go build -o "$T/bin/" ./cmd/api ./cmd/migrate ./cmd/seed ./cmd/admin )
"$T/bin/migrate" up >/dev/null
"$T/bin/seed" >/dev/null
( umask 077; openssl rand -base64 24 | tr -d '\n/+=' >"$QURYLYS_ADMIN_PASSWORD_FILE" )
"$T/bin/admin" create -contact "$QURYLYS_ADMIN_CONTACT" -name "CI Admin" <"$QURYLYS_ADMIN_PASSWORD_FILE" >/dev/null

fuser "$PORT/tcp" >/dev/null 2>&1 && die "port $PORT is busy"
setsid nohup "$T/bin/api" >"$T/api.log" 2>&1 </dev/null & api=$!
cleanup() {
  kill -- -"$api" 2>/dev/null || kill "$api" 2>/dev/null || true
  psql -q "$admin_db" -c 'DROP DATABASE IF EXISTS qurylys_e2e WITH (FORCE)' 2>/dev/null || true
  rm -f "$QURYLYS_ADMIN_PASSWORD_FILE"
}
trap cleanup EXIT
for _ in $(seq 60); do
  curl -fsS "$QURYLYS_API_BASE_URL/auth/options" >/dev/null 2>&1 && break
  sleep 1
done
curl -fsS "$QURYLYS_API_BASE_URL/auth/options" >/dev/null || die "API did not start: $T/api.log"

code=0
step flutter-deps none bash -c "cd flutter && '$FLUTTER' pub get --enforce-lockfile" || exit 1
step flutter-integration flutter bash -c "cd flutter && '$FLUTTER' test test/integration/api_smoke_test.dart" || code=1
[[ $code == 0 ]] || tail -n 50 "$T/api.log" >&2
exit $code
