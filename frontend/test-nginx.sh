#!/bin/sh
# Prawdziwy Nginx i HTTP, tylko loopback. Drugi virtual server udaje Service/backend.
set -eu
lab=${1:-frontend}
tmp=$(mktemp -d)
cleanup() { if [ -n "${pid:-}" ]; then kill "$pid" 2>/dev/null || :; wait "$pid" || :; fi; rm -rf "$tmp"; }
trap cleanup EXIT
mkdir "$tmp/site" "$tmp/origin"
cp "${2:-$lab/index.html}" "$tmp/site/index.html"
cp "${3:-$lab/REVISION}" "$tmp/site/revision.txt"
printf '%s\n' '{"component":"backend","git_sha":"stub"}' > "$tmp/origin/version"
# Zostawiamy oryginalne location, ścieżkę i port backendu. Zmieniamy adresy
# na loopback i katalogi na zapisywalny tmp użytkownika testów.
sed -e "s|/tmp/|$tmp/|g;s|root /site;|root $tmp/site;|" \
    -e 's/listen 8080;/listen 127.0.0.1:18080;/;s/backend@SEARCH@/127.0.0.1/' \
    -e "s|^http {|http { server { listen 127.0.0.1:8080; root $tmp/origin; location / { try_files \$uri =503; } }|" \
    "$lab/nginx.conf" > "$tmp/template"
sh "$lab/start-nginx.sh" "$tmp/template" "$tmp/nginx.conf" &
pid=$!
url=http://127.0.0.1:18080
get() { wget -qO- "$url$1"; }
unavailable() { wget -S -O /dev/null "$url$1" 2>&1 | grep -q 'HTTP/1\.[01] 503'; }
for _ in 1 2 3 4 5; do get /healthz >/dev/null 2>&1 && break; sleep 1; done
[ "$(get /healthz)" = ok ]
[ "$(get /revision.txt)" = "$(cat "$tmp/site/revision.txt")" ]
get / | grep -Fq "$(cat "$tmp/site/revision.txt")"  # SHA jest w HTML nawet bez JS
[ "$(get /api/version)" = "$(cat "$tmp/origin/version")" ]
rm "$tmp/origin/version"
unavailable /api/version
get /readyz >/dev/null
get / >/dev/null
rm "$tmp/site/index.html"
unavailable /readyz
[ "$(get /healthz)" = ok ]
echo 'OK: HTML + SHA, proxy /version, niezależne sondy Nginx'
