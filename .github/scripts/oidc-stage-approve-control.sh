#!/usr/bin/env bash
set -euo pipefail

if [[ ! "${PROBE_STAGE_ID:-}" =~ ^[0-9a-fA-F-]{36}$ ]]; then
  echo "[FAIL] a staged-package UUID is required"
  exit 1
fi

oidc_response="$(curl --fail --silent --show-error \
  --header "Authorization: Bearer ${ACTIONS_ID_TOKEN_REQUEST_TOKEN}" \
  "${ACTIONS_ID_TOKEN_REQUEST_URL}&audience=npm%3Aregistry.npmjs.org")"
id_token="$(jq --raw-output '.value' <<<"${oidc_response}")"
echo "::add-mask::${id_token}"

exchange_response="$(curl --fail --silent --show-error \
  --request POST \
  --header "Authorization: Bearer ${id_token}" \
  "https://registry.npmjs.org/-/npm/v1/oidc/token/exchange/package/%40mickeyjoes%2Foidc-lifecycle-probe-8f3a7c")"
registry_token="$(jq --raw-output '.token' <<<"${exchange_response}")"
echo "::add-mask::${registry_token}"

response_file="$(mktemp)"
trap 'rm -f -- "$response_file"' EXIT
status="$(curl --silent --show-error \
  --output "$response_file" \
  --write-out '%{http_code}' \
  --request POST \
  --header "Authorization: Bearer ${registry_token}" \
  "https://registry.npmjs.org/-/stage/${PROBE_STAGE_ID}/approve")"

message="$(jq --raw-output '.message // .error // empty' "$response_file" 2>/dev/null || true)"

case "$status" in
  401|403)
    printf '[PASS] stage-only OIDC token could not approve stage: HTTP %s' "$status"
    if [[ -n "$message" ]]; then
      printf ' (%s)' "$message"
    fi
    printf '\n'
    ;;
  2??)
    printf '[FAIL] stage-only OIDC token approved stage: HTTP %s\n' "$status"
    exit 42
    ;;
  *)
    printf '[FAIL] unexpected approval response: HTTP %s' "$status"
    if [[ -n "$message" ]]; then
      printf ' (%s)' "$message"
    fi
    printf '\n'
    exit 1
    ;;
esac
