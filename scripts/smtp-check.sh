#!/usr/bin/env bash
# Read-only check of email delivery on the production VPS (docs/email.md):
# DNS of the domain (SPF, DKIM, DMARC, MX, PTR), the certificate and STARTTLS
# of mail.qurylys-b2b.kz from the host, the submission port from inside the API
# container, the mail settings of env/api.env WITHOUT the password, API
# readiness. Changes nothing, sends nothing.
#
#   scripts/smtp-check.sh                 # the checks above
#   scripts/smtp-check.sh --send EMAIL    # plus one test message (admin test-email)
#
# PROD_SSH (qurylys@83.141.104.203), PROD_SSH_PORT (22122): where the VPS is.
set -euo pipefail
SSH_TARGET=${PROD_SSH:-qurylys@83.141.104.203}
SSH_PORT=${PROD_SSH_PORT:-22122}
send=
if [[ ${1:-} == --send ]]; then
  send=${2:?usage: $0 [--send EMAIL]}
  [[ $send =~ ^[^[:space:]\'\"\;\`\$]+@[^[:space:]\'\"\;\`\$]+$ ]] || { echo "not an email address: $send" >&2; exit 2; }
fi

# shellcheck disable=SC2016 # expanded on the server
ssh -o BatchMode=yes -p "$SSH_PORT" "$SSH_TARGET" bash -s -- "$send" <<'REMOTE'
set -uo pipefail
send=${1:-} domain=qurylys-b2b.kz mx=mail.qurylys-b2b.kz bad=0
ok() { printf '  ✔ %s\n' "$*"; }
no() { printf '  ✘ %s\n' "$*"; bad=1; }
q() { dig +short "$@" @1.1.1.1 2>/dev/null | tr -d '"' | tr '\n' ' '; }

echo "== DNS"
spf=$(q TXT "$domain" | grep -o 'v=spf1[^ ]*.*' || true)
[[ $spf == *v=spf1* ]] && ok "SPF: $spf" || no "SPF record missing"
[[ $(q TXT "mail._domainkey.$domain") == *v=DKIM1* ]] && ok "DKIM: selector mail published" || no "DKIM mail._domainkey missing"
dmarc=$(q TXT "_dmarc.$domain")
[[ $dmarc == *v=DMARC1* ]] && ok "DMARC: $dmarc" || no "DMARC record missing"
[[ $(q MX "$domain") == *"$mx."* ]] && ok "MX: $mx" || no "MX does not point to $mx"
ip=$(q A "$mx" | awk '{print $1}')
[[ $(q -x "$ip") == *"$mx."* ]] && ok "PTR: $ip -> $mx" || no "PTR of $ip is not $mx"

echo "== TLS from the host"
tls=$(timeout 15 openssl s_client -starttls smtp -connect "$mx:587" -servername "$mx" -verify_return_error -brief </dev/null 2>&1)
if grep -q 'Verification: OK' <<<"$tls"; then
  ok "STARTTLS on 587: $(grep -m1 'Protocol version' <<<"$tls" | cut -d: -f2 | xargs), certificate valid"
  end=$(echo | timeout 15 openssl s_client -starttls smtp -connect "$mx:587" -servername "$mx" 2>/dev/null | openssl x509 -noout -enddate | cut -d= -f2)
  ok "certificate valid until $end"
else
  no "STARTTLS on 587 failed: $(head -3 <<<"$tls" | tr '\n' ' ')"
fi

echo "== from the API container"
ehlo=$(docker exec qurylys-api-1 sh -c "(sleep 2; printf 'EHLO check\r\n'; sleep 2; printf 'QUIT\r\n') | timeout 10 nc $mx 587" 2>&1 | tr -d '\r')
grep -q '^250-STARTTLS' <<<"$ehlo" && ok "port 587 reachable, STARTTLS offered" || no "no STARTTLS from the container: $(head -2 <<<"$ehlo" | tr '\n' ' ')"

echo "== env/api.env (no password)"
for k in CONTACT_DELIVERY SMTP_HOST SMTP_PORT SMTP_TLS SMTP_USERNAME SMTP_FROM SMTP_FROM_NAME EMAIL_DAILY_LIMIT PUBLIC_SITE_URL; do
  v=$(grep -m1 "^$k=" /opt/qurylys/env/api.env | cut -d= -f2-)
  [[ $v == *@* && $v != *"@$domain" ]] && v="…@${v#*@}" # a personal address is not printed
  printf '  %s=%s\n' "$k" "$v"
done
grep -q '^SMTP_PASSWORD=.' /opt/qurylys/env/api.env && ok "SMTP_PASSWORD is set" || no "SMTP_PASSWORD is empty"
[[ $(stat -c %a /opt/qurylys/env/api.env) == 600 ]] && ok "api.env mode 600" || no "api.env mode is not 600"
ls /opt/qurylys/env/api.env.bak-* 2>/dev/null | sed 's/^/  backup: /'

echo "== API"
[[ $(curl -s -o /dev/null -w '%{http_code}' --max-time 5 http://127.0.0.1:18080/api/v1/ready) == 200 ]] && ok "API ready" || no "API not ready"

if [[ -n $send ]]; then
  echo "== test message to $send"
  cd /opt/qurylys && docker compose --ansi never --project-directory /opt/qurylys -f compose.prod.yml --env-file state/current.env \
    exec -T api admin test-email -contact "$send" </dev/null && ok "handed to $(grep -m1 '^SMTP_HOST=' env/api.env | cut -d= -f2)" || no "test-email failed"
fi
exit $bad
REMOTE
