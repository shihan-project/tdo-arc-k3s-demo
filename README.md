# Dwa obrazy: od GitHub Actions do K3s

Po pushu na `main` joby `frontend` i `backend` równolegle testują aplikacje i publikują dwa obrazy do GHCR. Zapisz SHA commita i oba adresy `ghcr.io/…@sha256:…` z logów. **SHA mówi, z jakiego kodu powstał obraz; digest wskazuje konkretny opublikowany obraz.** Katalog `k8s/` jest miejscem na pierwsze własne manifesty. Pilot z gotowymi manifestami zawiera także `SOLUTION.md`.

## Co odpowiada na porcie 8080?

| Komponent | GET | Wynik |
|---|---|---|
| Frontend (Nginx, UID 101) | `/` i `/revision.txt` | Strona z własnym SHA już w HTML (SSI) oraz ten sam SHA jako zwykły tekst. JS uzupełnia stronę o odpowiedź backendu. |
| Frontend | `/api/version` | Nginx wywołuje `http://backend:8080/version` w **swoim** namespace. Przeglądarka korzysta tylko z adresu frontendu. |
| Frontend | `/healthz`, `/readyz` | Działający lokalny Nginx / możliwość podania lokalnego `index.html`. Brak backendu nie wyłącza frontendu. |
| Backend (Python stdlib, UID 65532) | `/version` | JSON: `{"component":"backend","git_sha":"…","hostname":"backend-…"}`. `hostname` to domyślnie nazwa poda. Opcjonalne `MESSAGE` dodaje pole `message`. |
| Backend | `/healthz`, `/readyz` | Działający serwer HTTP / dostępna niepusta `REVISION`. |

Oba Dockerfile deklarują `ARG GIT_SHA=local-dev`. Build przekazuje `--build-arg "GIT_SHA=$GITHUB_SHA"`: backend zapisuje argument do `/app/REVISION`, frontend do `/site/revision.txt`. Strona pyta o względne `api/version`, więc działa zarówno na `/`, jak i pod prefiksem `kubectl proxy`. Nginx rozwiązuje nazwę Service przy żądaniu `/api/version`.

`STARTUP_DELAY_SECONDS` (domyślnie `0`) opóźnia **otwarcie portu backendu**. Po starcie można utworzyć wewnątrz jego kontenera `/tmp/fail-readyz` lub `/tmp/fail-healthz`: tylko odpowiednia sonda zacznie zwracać `503`. Usunięcie pliku przywraca `200`. Proces przy starcie sam usuwa `fail-healthz`, także gdy zapisywalny `/tmp` jest wolumenem `emptyDir` zachowanym po restarcie. Nie ma HTTP do włączania awarii.

## Pierwszy przebieg i zmiana runnera

1. Użyj szablonu jako oddzielnego repozytorium (nie forka). Włącz Actions i pozwól repo publikować pakiety GHCR. `.github/workflows/ci.yml` uruchamia się po pushu na `main` lub przez **Run workflow → main**. Oba joby wywołują `.github/workflows/build-image.yml`. Bez zmiennych wystarczy runner `ubuntu-latest` i jego builder `default`.
2. W każdym buildzie log zawiera ID runu, `RUNNER_NAME`, pod (lub `hosted`), builder i SHA. Dockerfile uruchamia testy przez loopback jeszcze przed `--push`. Obraz `linux/amd64` dostaje tag równy **pełnemu** `$GITHUB_SHA`; wyjście `image` każdego joba to `ghcr.io/<owner>/<repo>-<frontend|backend>@sha256:…` (małe litery).
3. **Po pierwszej publikacji właściciel ustawia oba pakiety GHCR jako Public**: Packages → pakiet → Package settings → Change visibility. Publiczne repo nie gwarantuje publicznego pakietu. Sprawdź anonimowy pull po obu digestach z klienta bez logowania. Węzły nie potrzebują `imagePullSecrets`, PAT ani tokena workflow. Pilot `shihan-project/tdo-arc-k3s-starter` tworzy pakiety `tdo-arc-k3s-starter-frontend` i `tdo-arc-k3s-starter-backend`.
4. Po udostępnieniu puli zabezpiecz `main` regułą ochrony i ustaw **repository variable** `CI_RUNNER=tdo-arc` (Settings → Secrets and variables → Actions → Variables). Uruchom CI dla tego samego SHA. Na ARC `docker buildx create --driver remote` korzysta wyłącznie z uniksowego `BUILDKIT_HOST` prywatnego sidecara BuildKit rootless. Runner wymaga Bash, Git, `jq`, klienta Docker z **systemowo** zainstalowaną wtyczką Buildx oraz `POD_NAME` z Downward API (`metadata.name`). Nie potrzebuje silnika Docker ani gniazda węzła. Dostęp do puli ogranicza prowadzący do zaufanych repozytoriów/workflowów.
5. Obserwuj pody w `arc-runners`. Uruchom `observe-runner.yml` z zatwierdzonego `main`. Job wybiera wprost `tdo-arc`, wypisuje nazwę runnera i poda, a potem czeka 75 s. Dostęp ogranicza grupa runnerów do wskazanych workflowów i gałęzi.

Jeśli masz `skopeo`, do sprawdzenia widoczności obu manifestów bez poświadczeń wystarczy `skopeo inspect --no-creds --raw "docker://$BACKEND_IMAGE" >/dev/null` i to samo z `$FRONTEND_IMAGE`; zmienne oznaczają pełne adresy po digestach z CI.

**Runner group → Selected workflows** dla pilota starter (ID repo `1483740563`):

```text
shihan-project/tdo-arc-k3s-starter/.github/workflows/build-image.yml@refs/heads/main
shihan-project/tdo-arc-k3s-starter/.github/workflows/observe-runner.yml@refs/heads/main
```

To te pliki bezpośrednio definiują joby z `runs-on`. Starterowy `ci.yml` jest tylko wywołującym. Dla kolejnej kopii zmień repo w refach i dopuść w grupie wyłącznie przydzielone repozytoria.

## Testy i lokalny start

Z katalogu głównego kopii, bez klastra:

```bash
PYTHONDONTWRITEBYTECODE=1 python3 -m unittest discover --start-directory backend --verbose
# Z Nginx, sh, awk, sed i wget w PATH; wolne porty loopback 8080 i 18080:
sh frontend/test-nginx.sh
```

Alternatywnie oba pełne buildy wykonują te same testy jako docelowy użytkownik obrazu, bez dodatkowych instalacji (BuildKit; przy pierwszym buildzie potrzebne są publiczne obrazy bazowe). Aby zobaczyć aplikację lokalnie:

```bash
docker buildx build --load --build-arg "GIT_SHA=$(git rev-parse HEAD)" --tag arc-backend:local backend
docker buildx build --load --build-arg "GIT_SHA=$(git rev-parse HEAD)" --tag arc-frontend:local frontend
docker network create arc-lab
docker run --detach --name backend --network arc-lab --read-only --tmpfs /tmp arc-backend:local
docker run --detach --name frontend --network arc-lab --read-only --tmpfs /tmp \
  --publish 127.0.0.1:18080:8080 arc-frontend:local
curl --fail --silent --show-error http://127.0.0.1:18080/revision.txt
curl --fail --silent --show-error http://127.0.0.1:18080/api/version
# Otwórz http://127.0.0.1:18080/ w przeglądarce.
docker rm --force frontend backend
docker network rm arc-lab
```
