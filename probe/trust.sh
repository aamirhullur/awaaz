#!/bin/bash
# Only on a throwaway CI Mac: trusts the made-up server's certificate.
set -eu
[ "${GITHUB_ACTIONS:-}" = true ] || { echo "CI only"; exit 1; }
. "$(dirname "$0")/env.sh"
sudo security authorizationdb write com.apple.trust-settings.admin allow
sudo security add-trusted-cert -d -r trustRoot -k /Library/Keychains/System.keychain "$CA"
curl -s -o /dev/null -w "trusted by the system: %{http_code}\n" -u "$ME:x" "$U/" || echo "not trusted"
