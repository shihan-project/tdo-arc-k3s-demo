#!/usr/bin/env bash
# readonly: jeden odczyt podów; oidc: logowanie dla następnego kroku tego samego joba.
set +x
set -euo pipefail
umask 077
: "${RUNNER_TEMP:?}" "${K3S_NAMESPACE:?}" "${K3S_CA_B64:?}" "${K3S_API_SERVER:?}"
[[ $K3S_API_SERVER == https://* ]] || exit 2
mode=${1:?podaj readonly lub oidc}; shift
case "$mode" in
  readonly)
    [[ $# == 5 && $1 == kubectl && $2 == -n && $3 == "$K3S_NAMESPACE" && $4 == get && $5 == pods ]] || exit 2
    tmp=$(mktemp -d "$RUNNER_TEMP/k3s-read.XXXXXX") ;;
  oidc)
    [[ $# == 0 && -z ${K3S_READ_TOKEN:-} ]] || exit 2
    : "${GITHUB_ENV:?}"
    tmp="$RUNNER_TEMP/k3s-oidc"
    mkdir -m 700 -- "$tmp" ;;
  *) exit 2 ;;
esac
trap 'rm -rf -- "$tmp"' EXIT
export KUBECONFIG="$tmp/config"
if [[ $mode == readonly ]]; then
  printf '%s' "${K3S_READ_TOKEN:?brak tokena czytelnika}" > "$tmp/token"
else
  printf 'Authorization: bearer %s\n' "${ACTIONS_ID_TOKEN_REQUEST_TOKEN:?}" |
    curl -fsS --proto '=https' --max-time 15 --header @- --get \
      --data-urlencode audience=tdo-k3s "${ACTIONS_ID_TOKEN_REQUEST_URL:?}" |
    jq -erj '.value | strings | select(length > 0)' > "$tmp/token"
fi
unset K3S_READ_TOKEN ACTIONS_ID_TOKEN_REQUEST_TOKEN ACTIONS_ID_TOKEN_REQUEST_URL
printf '%s' "$K3S_CA_B64" | base64 -d > "$tmp/ca.crt"
kubectl config set-cluster k3s --server="$K3S_API_SERVER" --certificate-authority="$tmp/ca.crt" >/dev/null
kubectl config set users.ci.tokenFile "$tmp/token" >/dev/null
kubectl config set-context lab --cluster=k3s --user=ci --namespace="$K3S_NAMESPACE" >/dev/null
kubectl config use-context lab >/dev/null
if [[ $mode == readonly ]]; then "$@"; exit 0; fi

kubectl auth whoami -o 'jsonpath={.status.userInfo.username}{"\n"}'
[[ $(kubectl -n "$K3S_NAMESPACE" auth can-i patch deployments.apps) == yes ]]
[[ $(kubectl -n kube-system auth can-i patch deployments.apps) == no ]]
printf 'patch deployments: %s=yes, kube-system=no\n' "$K3S_NAMESPACE"
# Runner przekazuje tylko ścieżkę. Poświadczenia usuwa ostatni krok z if: always().
printf 'KUBECONFIG=%s\n' "$KUBECONFIG" >> "$GITHUB_ENV"
trap - EXIT
