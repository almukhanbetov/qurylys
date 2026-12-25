#!/usr/bin/env bash
# Switches the system mail of production to the corporate mailbox and back
# (docs/email.md). Run by the owner in their own terminal: the password is
# typed without echo, goes to the VPS only over the SSH channel (stdin, never a
# command line) and lands only in /opt/qurylys/env/api.env (mode 600).
#
#   scripts/smtp-switch.sh apply       # back up api.env, set the corporate SMTP, restart the API
#   scripts/smtp-switch.sh rollback [api.env.bak-…]  # put a backup back (default: the newest), restart the API
#   scripts/smtp-switch.sh backups     # list the backups
#
# apply sets SMTP_HOST, SMTP_PORT, SMTP_TLS, SMTP_USERNAME, SMTP_PASSWORD,
# SMTP_FROM, SMTP_FROM_NAME and PUBLIC_SITE_URL; every other line, the daily
# limit included, stays. The password is tried on the mail server first. Only the API container is recreated, from the same
# image; the site, the database and the images do not change. If the API is
# not ready within 3 minutes, the backup is put back automatically.
set -euo pipefail
SSH_TARGET=${PROD_SSH:-qurylys@83.141.104.203}
SSH_PORT=${PROD_SSH_PORT:-22122}
cmd=${1:-}
[[ $cmd =~ ^(apply|rollback|backups)$ ]] || { echo "usage: $0 apply|rollback [api.env.bak-…]|backups" >&2; exit 2; }
pick=${2:-}
[[ -z $pick || $pick =~ ^api\.env\.bak-[0-9TZ]+$ ]] || { echo "a backup name looks like api.env.bak-20261225T120000Z" >&2; exit 2; }

REMOTE=$(cat <<'REMOTE'
set -euo pipefail
cd /opt/qurylys
umask 077
compose() { docker compose --ansi never --progress plain --project-directory /opt/qurylys -f compose.prod.yml --env-file state/current.env "$@" </dev/null; }
ready() {
  for _ in $(seq 36); do
    [[ $(curl -s -o /dev/null -w '%{http_code}' --max-time 5 http://127.0.0.1:18080/api/v1/ready) == 200 ]] && return 0
    sleep 5
  done
  return 1
}
restart() { compose up -d --no-build --no-deps --wait --wait-timeout 180 api >/dev/null && ready; }
exec 9>state/deploy.lock
flock -n 9 || { echo "a deploy is running (state/deploy.lock); try later" >&2; exit 1; }
case $1 in
  backups) ls -l env/api.env.bak-* 2>/dev/null || echo "no backups" ;;
  rollback)
    last=${2:+env/$2}
    [[ -n $last ]] || last=$(ls -t env/api.env.bak-* 2>/dev/null | head -1)
    [[ -z $last || -f $last ]] || { echo "no such backup: $last" >&2; exit 1; }
    [[ -n $last ]] || { echo "no backup to restore" >&2; exit 1; }
    cp -p "$last" env/api.env.new && chmod 600 env/api.env.new && mv env/api.env.new env/api.env
    echo "restored $last"
    restart && echo "API ready" || { echo "API not ready after the rollback: see docker logs qurylys-api-1" >&2; exit 1; } ;;
  apply)
    IFS= read -r pw || true
    [[ -n $pw ]] || { echo "empty password" >&2; exit 1; }
    # Sign in first (STARTTLS, AUTH, QUIT; nothing is sent): a wrong password
    # stops here and api.env is not touched. The password goes in through the
    # environment of this one process, never its command line.
    SMTP_PW=$pw python3 - <<'PY' || { echo "sign-in to mail.qurylys-b2b.kz as info@qurylys-b2b.kz failed: nothing changed" >&2; exit 1; }
import os, smtplib, ssl, sys
try:
    with smtplib.SMTP("mail.qurylys-b2b.kz", 587, timeout=20) as s:
        s.starttls(context=ssl.create_default_context())
        s.login("info@qurylys-b2b.kz", os.environ["SMTP_PW"])
except Exception as e:
    print(type(e).__name__, getattr(e, "smtp_code", ""), file=sys.stderr)
    sys.exit(1)
PY
    echo "sign-in to mail.qurylys-b2b.kz OK"
    backup=env/api.env.bak-$(date -u +%Y%m%dT%H%M%SZ)
    cp -p env/api.env "$backup"
    {
      grep -vE '^(SMTP_HOST|SMTP_PORT|SMTP_TLS|SMTP_USERNAME|SMTP_PASSWORD|SMTP_FROM|SMTP_FROM_NAME|PUBLIC_SITE_URL)=' env/api.env
      printf '%s\n' SMTP_HOST=mail.qurylys-b2b.kz SMTP_PORT=587 SMTP_TLS=starttls SMTP_USERNAME=info@qurylys-b2b.kz
      printf "SMTP_PASSWORD='%s'\n" "$pw" # single quotes: Compose takes the value literally
      printf '%s\n' SMTP_FROM=info@qurylys-b2b.kz 'SMTP_FROM_NAME=QURYLYS B2B' PUBLIC_SITE_URL=https://qurylys-b2b.kz
    } >env/api.env.new
    unset pw
    chmod 600 env/api.env.new && mv env/api.env.new env/api.env
    echo "backup: $backup"
    if restart; then
      echo "API ready with the corporate SMTP"
    else
      echo "API not ready: putting $backup back" >&2
      cp -p "$backup" env/api.env
      restart && echo "previous settings restored, API ready" >&2 || echo "API not ready after restoring; see docker logs qurylys-api-1" >&2
      exit 1
    fi ;;
esac
REMOTE
)

ssh_run() { ssh -o BatchMode=yes -p "$SSH_PORT" "$SSH_TARGET" "bash -c $(printf %q "$REMOTE") switch $1 $pick"; }

if [[ $cmd == apply ]]; then
  read -rsp "Password of info@qurylys-b2b.kz: " p1; echo
  read -rsp "Repeat: " p2; echo
  [[ -n $p1 && $p1 == "$p2" ]] || { echo "the passwords are empty or differ" >&2; exit 1; }
  # A single quote would end the quoted value in api.env; a line break would add a line.
  [[ $p1 != *"'"* && $p1 != *$'\n'* && $p1 != *$'\r'* ]] || { echo "the password must not contain ' or line breaks" >&2; exit 1; }
  unset p2
  printf '%s\n' "$p1" | ssh_run apply
  unset p1
else
  ssh_run "$cmd" </dev/null
fi
