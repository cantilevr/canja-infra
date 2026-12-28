#!/usr/bin/env bash
# bootstrap/make-api-secrets.sh <GitHub user for the pull token>
# Reads RESEND_API_KEY, CANJA_API_KEY and GHCR_TOKEN (read:packages) from the environment.
set -euo pipefail

user=${1:?usage: bootstrap/make-api-secrets.sh <GitHub user for the pull token>}
: "${RESEND_API_KEY:?set RESEND_API_KEY}" "${CANJA_API_KEY:?set CANJA_API_KEY}" "${GHCR_TOKEN:?set GHCR_TOKEN}"
cd "$(git rev-parse --show-toplevel)"

out=environments/production/canja-api/secrets.sops.yaml
tmp=$(mktemp "$out.XXXXXX")
trap 'rm -f "$tmp"' EXIT
hash=$(printf '%s' "$CANJA_API_KEY" | shasum -a 256 | cut -d' ' -f1)
{
  kubectl create secret generic canja-api-sops --namespace canja \
    --from-literal=CANJA_EMAIL_RESENDAPIKEY="$RESEND_API_KEY" \
    --from-literal=CANJA_ADMIN_APIKEYHASH="$hash" \
    --dry-run=client -o yaml
  echo '---'
  kubectl create secret docker-registry ghcr-pull --namespace canja \
    --docker-server=ghcr.io --docker-username="$user" --docker-password="$GHCR_TOKEN" \
    --dry-run=client -o yaml
} | yq 'del(.metadata.creationTimestamp)' \
  | sops --encrypt --filename-override "$out" --input-type yaml --output-type yaml /dev/stdin > "$tmp"
mv "$tmp" "$out"
echo "Wrote $out"
