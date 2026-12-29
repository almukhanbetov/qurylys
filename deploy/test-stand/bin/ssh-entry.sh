#!/usr/bin/env bash
# Forced command of the test-stand deploy key (docs/test-stand.md), in
# ~qurylys/.ssh/authorized_keys:
#   restrict,command="/opt/qurylys-test/bin/ssh-entry.sh" ssh-ed25519 AAAA... qurylys-test-deploy
# The key can only deploy or check the test stand. Production has its own key
# and its own forced command (/opt/qurylys/bin/ssh-entry.sh); neither reaches
# the other. test-stand.sh checks the references again.
set -euo pipefail

read -r -a args <<< "${SSH_ORIGINAL_COMMAND:-}"

case "${args[0]:-}" in
  deploy)
    [[ ${#args[@]} -eq 3 ]] || { echo "usage: deploy <backend-ref> <frontend-ref>" >&2; exit 2; }
    exec /opt/qurylys-test/bin/test-stand.sh deploy "${args[1]}" "${args[2]}"
    ;;
  status)
    [[ ${#args[@]} -eq 1 ]] || { echo "usage: status" >&2; exit 2; }
    exec /opt/qurylys-test/bin/test-stand.sh status
    ;;
  *)
    echo "allowed commands: deploy <backend-ref> <frontend-ref> | status" >&2
    exit 2
    ;;
esac
