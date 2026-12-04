#!/bin/sh
set -o errexit -o nounset
# Nginx pyta DNS dopiero przy /api/version. Jego resolver nie rozwija search
# tak jak libc: w podzie dopisz <namespace>.svc.<cluster-domain> z resolv.conf.
dns=$(awk '$1 == "nameserver" {print ($2 ~ /:/ ? "[" $2 "]" : $2); exit}' /etc/resolv.conf)
suffix=$(awk '$1 == "search" {for (i=2; i<=NF; i++) if ($i ~ /\.svc\./) {print "." $i; exit}}' /etc/resolv.conf)
conf=${2:-/tmp/nginx.conf}
sed "s|@DNS@|${dns:-127.0.0.1}|;s|@SEARCH@|$suffix|" "${1:-/etc/nginx/lab/nginx.conf}" > "$conf"
# Nginx przyjmuje dla tych ustawień tylko krótkie opcje.
exec nginx -e stderr -c "$conf" -g 'daemon off;'
