# Rozwiązanie: od digestów do odpowiedzi HTTP

**To nakładka na `arc-k3s-starter`, nie samodzielny projekt.** W katalogu docelowym najpierw umieść *zawartość* startera (w tym `.github`), potem zawartość `arc-k3s-solution`. Przykład z `rsync`, uruchamiany z katalogu `projects/` dla istniejącego, pustego `$DEST`:

```bash
rsync --archive arc-k3s-starter/ "${DEST:?}/"
rsync --archive arc-k3s-solution/ "${DEST:?}/"
```

Jedyny zastępowany plik to `.github/workflows/ci.yml`: dalej wywołuje te same dwa buildy, teraz ma też `deploy`. W pilocie `shihan-project/tdo-arc-k3s-demo` nazwy pakietów to `ghcr.io/shihan-project/tdo-arc-k3s-demo-backend` i `ghcr.io/shihan-project/tdo-arc-k3s-demo-frontend`. Każdy student używa obrazów i namespace swojego stanowiska. Nazwy repozytoriów nie są zakodowane w CI.

## Najpierw ręcznie: jeden namespace, cztery obiekty

Z własnym kubeconfigiem ustaw `NS` na pełny indeks (na stanowisku demo wg przydziału). Wyeksportuj `BACKEND_IMAGE` i `FRONTEND_IMAGE`: **całe** referencje z tego samego runu, zakończone `@sha256:<64 cyfry hex>`. Pakiety muszą być Public (zob. `README.md`). Pliki `k8s/*-deployment.yaml` zawierają celowo nieroutowalny znacznik `example.invalid/…`; **nie wykonuj surowego `apply --filename k8s/`**. `kubectl set image --local` wstawia właściwy obraz przed pierwszym zapisem w API:

```bash
kubectl --namespace "$NS" apply --filename k8s/backend-service.yaml
kubectl set image --local --filename k8s/backend-deployment.yaml backend="$BACKEND_IMAGE" --output yaml |
  kubectl --namespace "$NS" apply --filename -
kubectl --namespace "$NS" rollout status deployment/backend --timeout=150s
kubectl --namespace "$NS" get endpointslice --selector kubernetes.io/service-name=backend
kubectl get --raw "/api/v1/namespaces/$NS/services/backend:http/proxy/version"

kubectl --namespace "$NS" apply --filename k8s/frontend-service.yaml
kubectl set image --local --filename k8s/frontend-deployment.yaml frontend="$FRONTEND_IMAGE" --output yaml |
  kubectl --namespace "$NS" apply --filename -
kubectl --namespace "$NS" rollout status deployment/frontend --timeout=150s
kubectl get --raw "/api/v1/namespaces/$NS/services/frontend:http/proxy/revision.txt"
kubectl get --raw "/api/v1/namespaces/$NS/services/frontend:http/proxy/api/version"
```

Jedna replika na komponent, etykiety `app: backend|frontend`, port kontenera i obu `ClusterIP` to `http:8080`. Namespace wskazuje opcja `--namespace`, nie YAML. Kontenery działają bez roota, z systemem plików tylko do odczytu, zapisywalnym `/tmp` i bez tokena ServiceAccount. Węzły pobierają obrazy publicznie; domyślne SA i konfiguracja rejestru węzłów nie powinny wstrzykiwać poświadczeń GHCR. Szablon nie instaluje ani nie zmienia izolacji zapewnianej przez prowadzącego.

**Pomiary sond.** Przed `apply` obserwuj `kubectl --namespace "$NS" get pods --watch`. Backend odczeka `20 s` przed nasłuchem; startup ma budżet ok. `40 s` (20 × 2 s). Jego sondy HTTP pytają o `/healthz` lub `/readyz`. Frontend pokazuje inny mechanizm: kubelet wykonuje `pidof nginx` dla startu i żywotności, a `test -s /site/index.html` dla gotowości. Requests i limits są różne. Przy obu gotowych komponentach wykonaj kolejno z konta uczestnika:

```bash
kubectl --namespace "$NS" get pod --selector app=backend \
  --output 'custom-columns=POD:.metadata.name,UID:.metadata.uid,READY:.status.containerStatuses[0].ready,RESTARTY:.status.containerStatuses[0].restartCount'
kubectl --namespace "$NS" exec deployment/backend -- touch /tmp/fail-readyz
# Oczekuj Ready=False backendu, braku gotowego endpointu i niezmienionych restartów.
# Frontend wciąż zwróci HTML i własny SHA, choć /api/version nie zwróci wersji.
kubectl --namespace "$NS" exec deployment/backend -- rm /tmp/fail-readyz
kubectl --namespace "$NS" wait --for=condition=Ready pod --selector app=backend --timeout=60s
kubectl --namespace "$NS" exec deployment/backend -- touch /tmp/fail-healthz
# Po progu liveness i ponownym starcie: ten sam UID, restartCount +1, znów Ready=True.
```

**RollingUpdate a Recreate.** Domyślnie oba Deploymenty mają `maxUnavailable: 0`, `maxSurge: 1` – zaplanuj w quota miejsce na dodatkowy pod każdego komponentu. W czasie obserwacji ruchu zmień digest backendu na inną **znaną** wersję. Powtórz z Recreate, używając dwóch różnych już opublikowanych digestów:

```bash
kubectl --namespace "$NS" patch deployment/backend --type=merge --patch-file examples/backend-recreate.patch.yaml
kubectl --namespace "$NS" set image deployment/backend backend="$OTHER_BACKEND_IMAGE"
kubectl --namespace "$NS" rollout status deployment/backend --timeout=150s
```

Przy Recreate stare pody kończą pracę przed gotowością nowych; w czasie 20 s startu Service może nie mieć gotowego backendu. Sama zmiana strategii nie zmienia wersji poda. Przywróć poprzednią **parę** digestów poleceniami `set image --local | apply` z początku instrukcji; w ten sposób przywrócisz też RollingUpdate. Sprawdź ponownie oba SHA przez HTTP.

## Najpierw smoke z tokenem, potem deploy z OIDC

Oba etapy wymagają zainstalowanej puli `tdo-arc`, `CI_RUNNER=tdo-arc`, chronionego `main` i dostępu runnera do API. Dopóki puli nie ma, pozostaw `CI_RUNNER` nieustawione: buildy wykonają się na hosted. Jeżeli budujesz lab etapami, do samego smoke skopiuj ze solution tylko `.github/workflows/read-pods.yml` i `ci/with-kubeconfig.sh`. Pełną nakładkę włącz, gdy zaufanie OIDC jest gotowe.

| Ustawienie | Gdzie i po co |
|---|---|
| `CI_RUNNER` | Repository **variable**: brak = `ubuntu-latest`; `tdo-arc` dla puli. |
| `K3S_NAMESPACE`, `K3S_API_SERVER`, `K3S_CA_B64` | Repository variables dla obu jobów: przydzielony namespace, adres `https://…` i jednoliniowy base64 **publicznego certyfikatu** CA PEM. Nigdy prywatny klucz. |
| `K3S_READ_TOKEN` | Wyłącznie dla smoke: czasowy token osobnego SA tego namespace, jako sekret Environment `lab-readonly` (workflow może też odczytać sekret repo o tej nazwie). Nie zapisuj kubeconfigu. |
| Environment `lab` | Tylko deploy. Dopuść **wyłącznie `main`** w obu Environments; zabezpiecz `main` regułą i przeglądem zmian. `lab` nie potrzebuje sekretu klastra. |

1. Uruchom ręcznie **Smoke – odczyt podów** (`read-pods.yml`, `main`). Adapter przyjmuje wyłącznie `kubectl --namespace "$K3S_NAMESPACE" get pods`, z opcją i jej wartością jako osobnymi argumentami. Dla tej postaci polecenia RBAC wymaga czasownika **`list`** na `pods` w tym jednym namespace (dla `get pod NAZWA` byłoby `get`). SA nie dostaje `watch`, zapisów, `exec` ani dostępu do Secrets. Po demonstracji usuń sekret; token wygasa zgodnie z TTL. Smoke nie jest zależnością deploya.
2. W API klastra prowadzący musi skonfigurować GitHub OIDC: issuer `https://token.actions.githubusercontent.com`, `aud=tdo-k3s`, zaufane `repository_owner_id` i konkretne `repository_id` (pilot demo: `1483740659`; starter: `1483740563`), `ref=refs/heads/main`, zdarzenie push/manual i `environment=lab`, z mapowaniem do roli **jednego** namespace. Ochrona gałęzi w GitHub i ograniczenia runner group do zaufanych workflowów są częścią tego kontraktu. Samo `id-token: write` nie daje uprawnień w Kubernetes.
3. Deployowa Role obejmuje `get/create/patch` dla Services i Deploymentów oraz `list/watch` dla obserwacji Deploymentów; dodatkowo `get services/proxy` tylko dla portów **`backend:http` i `frontend:http`**. API musi mieć drogę do obu Service. Domyślne uprawnienia `SelfSubjectReview`/`SelfSubjectAccessReview` umożliwiają `auth whoami`/`can-i`. Nie potrzeba uprawnień do Secrets, RBAC, tworzenia namespace, `pods/exec` ani `pods/portforward`. Uprawnienia studenta do ręcznych pomiarów są osobne.
4. Po udanych buildach frontend i backend job `deploy` na chronionym `main` ma dwa kroki. **Logowanie do K3s przez OIDC** (`bash ci/with-kubeconfig.sh oidc`) pobiera JWT, sprawdza `auth whoami` i `auth can-i` (własny namespace: `yes`, `kube-system`: `no`) i zapisuje do `$GITHUB_ENV` tylko ścieżkę `KUBECONFIG`. Token oraz CA pozostają w prywatnym katalogu w `$RUNNER_TEMP`. Gdy logowanie się nie uda, GitHub pomija wdrożenie.
5. **Wdrożenie frontendu i backendu** (`bash ci/deploy.sh`) korzysta z przygotowanego kubeconfigu i digestów z `needs`. Stosuje manifesty, czeka na oba rollouty i sprawdza oba obrazy oraz SHA po HTTP. Końcowy krok `if: always()` usuwa tymczasowy katalog również po błędzie. Uprawnienie `id-token: write` należy do joba `deploy`; joby buildów go nie dostają.

Wymagania obrazu runnera dla tych dwóch jobów: Bash, Git, `kubectl` zgodny z K3s, `curl`, `jq`, `base64`. Poświadczenia GHCR służą tylko buildom. Kontroler/runner nie potrzebuje wspólnego konta klastra z prawem wdrażania.

**Runner group → Selected workflows** dla kompletnego pilota demo (ID repo `1483740659`):

```text
shihan-project/tdo-arc-k3s-demo/.github/workflows/build-image.yml@refs/heads/main
shihan-project/tdo-arc-k3s-demo/.github/workflows/observe-runner.yml@refs/heads/main
shihan-project/tdo-arc-k3s-demo/.github/workflows/read-pods.yml@refs/heads/main
shihan-project/tdo-arc-k3s-demo/.github/workflows/ci.yml@refs/heads/main
```

Ostatni ref wskazuje **bezpośredni** job `deploy` (`workflow_ref` w JWT); `build-image.yml` definiuje joby buildów. Allowlista startera jest w `README.md`.
