#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."
bundle=core/Clash.Meta/component/ca/ca-certificates.crt
digest=a41b5d356aea97a529fe27e0f7316d2f9d946d75927476cf9cf1b90637d00505
if printf '%s  %s\n' "$digest" "$bundle" | sha256sum -c --status; then
  exit 0
fi
if ! git -C core/Clash.Meta diff HEAD --quiet -- component/ca/ca-certificates.crt; then
  echo 'Refusing to overwrite a locally modified CA bundle.' >&2
  exit 1
fi
download="$(mktemp)"
trap 'rm -f -- "$download"' EXIT
curl --fail --silent --show-error --location --retry 3 \
  --output "$download" 'https://curl.se/ca/cacert-2026-09-25.pem'
printf '%s  %s\n' "$digest" "$download" | sha256sum -c -
cp -- "$download" "$bundle"
