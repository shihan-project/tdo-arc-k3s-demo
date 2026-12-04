#!/usr/bin/env bash
# KUBECONFIG wskazuje już na tożsamość tego stanowiska.
set -o errexit -o nounset -o pipefail
: "${KUBECONFIG:?brak konfiguracji z kroku OIDC}" "${K3S_NAMESPACE:?}" "${GITHUB_REPOSITORY:?}" "${GITHUB_SHA:?}" "${BACKEND_IMAGE:?}" "${FRONTEND_IMAGE:?}"
[[ $GITHUB_SHA =~ ^[0-9a-f]{40}$ ]]
repo=$(printf '%s' "$GITHUB_REPOSITORY" | tr '[:upper:]' '[:lower:]')
check_ref() { [[ ${2%@*} == "ghcr.io/$repo-$1" && ${2##*@} =~ ^sha256:[0-9a-f]{64}$ ]]; }
if ! check_ref backend "$BACKEND_IMAGE" || ! check_ref frontend "$FRONTEND_IMAGE"; then
  echo 'Oczekiwano dwóch adresów tego repo z digestami' >&2; exit 1
fi

k() { kubectl --namespace "$K3S_NAMESPACE" "$@"; }
k apply --filename k8s/backend-service.yaml --filename k8s/frontend-service.yaml
apply_image() {
  local app=$1 image=$2 existing
  existing=$(k get deployment "$app" --ignore-not-found --output name)
  if [[ $existing ]]; then
    kubectl --namespace "$K3S_NAMESPACE" set image "deployment/$app" "$app=$image"
  else
    # Pierwszy deploy w pustej przestrzeni: nigdy nie wysyłaj znacznika example.invalid.
    k set image --local --filename "k8s/$app-deployment.yaml" "$app=$image" --output yaml |
      k apply --filename -
  fi
}
apply_image backend "$BACKEND_IMAGE"
apply_image frontend "$FRONTEND_IMAGE"
for name in backend frontend; do k rollout status "deployment/$name" --timeout=150s; done
check_live() {
  local actual
  actual=$(k get deployment "$1" --output "jsonpath={.spec.template.spec.containers[?(@.name=='$1')].image}")
  printf '%s: %s\n' "$1" "$actual"
  [[ $actual == "$2" ]]
}
check_live backend "$BACKEND_IMAGE"
check_live frontend "$FRONTEND_IMAGE"

http() { k --request-timeout=5s get --raw "/api/v1/namespaces/$K3S_NAMESPACE/services/$1:http/proxy/$2"; }
version() {
  http "$1" "$2" | jq --exit-status --compact-output --arg sha "$GITHUB_SHA" \
    'select(.component == "backend" and .git_sha == $sha and (.hostname | length > 0))'
}
# EndpointSlice/kube-proxy mogą jeszcze propagować zmianę po rollout status.
for _ in {1..8}; do
  if [[ $(http frontend revision.txt) == "$GITHUB_SHA" ]] && version backend version && version frontend api/version; then
    echo "HTTP: oba komponenty serwują $GITHUB_SHA"
    exit 0
  fi
  sleep 2
done
echo 'Brak oczekiwanej wersji przez HTTP' >&2
exit 1
