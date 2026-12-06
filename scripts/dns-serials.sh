#!/usr/bin/env bash
set -euo pipefail

image=${1:?Podaj obraz DNS}
serial() {
    docker run --rm "$image" named-checkzone -q -D -o - "$1" "/etc/bind/$2" |
        awk 'toupper($4) == "SOA" { print $7 }'
}

forward=$(serial mockun.lan db.mockun.lan)
reverse=$(serial 20.0.10.in-addr.arpa db.20.0.10)
if [[ ! $forward =~ ^[0-9]+$ || ! $reverse =~ ^[0-9]+$ ]]; then
    echo 'Nie udało się odczytać obu seriali SOA z obrazu.' >&2
    exit 1
fi
printf '%s %s\n' "$forward" "$reverse"
