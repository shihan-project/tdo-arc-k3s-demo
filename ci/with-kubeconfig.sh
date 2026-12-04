#!/usr/bin/env bash
# Użycie: bash ci/with-kubeconfig.sh readonly|oidc polecenie [argument...]
set -euo pipefail
umask 077
: "${K3S_NAMESPACE:?}" "${K3S_CA_B64:?}" "${K3S_API_SERVER:?}"
[[ $K3S_API_SERVER == https://* ]]
tmp=$(mktemp -d "${RUNNER_TEMP:?}/k3s.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
export KUBECONFIG="$tmp/config"
case "$1" in
  readonly) printf '%s' "${K3S_READ_TOKEN:?brak tokena tylko do odczytu}" > "$tmp/token" ;;
  oidc)
    jwt=$(printf 'Authorization: bearer %s\n' "${ACTIONS_ID_TOKEN_REQUEST_TOKEN:?}" |
      curl -fsS --proto '=https' --max-time 15 --header @- --get \
        --data-urlencode audience=tdo-k3s "${ACTIONS_ID_TOKEN_REQUEST_URL:?}" |
      jq -er '.value | strings | select(length > 0)')
    if [[ ${GITHUB_ACTIONS:-} == true ]]; then printf '::add-mask::%s\n' "$jwt"; fi
    printf '%s' "$jwt" > "$tmp/token" ;;
  *) exit 2 ;;
esac
shift
unset jwt K3S_READ_TOKEN ACTIONS_ID_TOKEN_REQUEST_TOKEN ACTIONS_ID_TOKEN_REQUEST_URL
printf '%s' "$K3S_CA_B64" | base64 -d > "$tmp/ca.crt"
kubectl config set-cluster k3s --server="$K3S_API_SERVER" --certificate-authority="$tmp/ca.crt" >/dev/null
kubectl config set users.ci.tokenFile "$tmp/token" >/dev/null
kubectl config set-context lab --cluster=k3s --user=ci --namespace="$K3S_NAMESPACE" >/dev/null
kubectl config use-context lab >/dev/null
"$@"
