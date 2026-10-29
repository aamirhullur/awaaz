#!/usr/bin/env bash
# Sourced by the other scripts. Resolves the Apple Development identity and the team it belongs
# to. The team id is the certificate's OU; the bracketed id in the certificate name is not it.
# Override with AWAAZ_SIGN_IDENTITY when more than one identity is installed.

SIGN_IDENTITY="${AWAAZ_SIGN_IDENTITY:-}"
if [ -z "$SIGN_IDENTITY" ]; then
  SIGN_IDENTITY="$(security find-identity -v -p codesigning \
    | sed -n 's/.*"\(Apple Development: [^"]*\)".*/\1/p' | head -1)"
fi
if [ -z "$SIGN_IDENTITY" ]; then
  echo "error: no Apple Development identity in the keychain" >&2
  exit 1
fi

TEAM_ID="$(security find-certificate -c "$SIGN_IDENTITY" -p 2>/dev/null \
  | openssl x509 -noout -subject 2>/dev/null \
  | sed -n 's/.*OU *= *\([A-Z0-9]\{10\}\).*/\1/p' | head -1)"
if [ -z "$TEAM_ID" ]; then
  echo "error: could not read the team id (OU) from the certificate for $SIGN_IDENTITY" >&2
  exit 1
fi

export SIGN_IDENTITY TEAM_ID
