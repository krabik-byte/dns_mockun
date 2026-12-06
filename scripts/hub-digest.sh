#!/usr/bin/env bash
set -euo pipefail

repository=${1:?Podaj repozytorium Docker Hub}
reference=${2:?Podaj tag lub digest}
expected=${3:-}
token=$(curl -fsS --retry 3 --get 'https://auth.docker.io/token' \
    --data-urlencode 'service=registry.docker.io' \
    --data-urlencode "scope=repository:$repository:pull" | python3 -c 'import json, sys; print(json.load(sys.stdin)["token"])')

headers=$(mktemp)
trap 'rm -f -- "$headers"' EXIT

# Po zapisie manifestu rejestr może przez chwilę zwracać poprzedni digest lub 404.
for delay in 1 2 4 8 0; do
    status=$(curl -sS --retry 3 --head --output "$headers" --write-out '%{http_code}' \
        -H "Authorization: Bearer $token" \
        -H 'Accept: application/vnd.oci.image.index.v1+json, application/vnd.oci.image.manifest.v1+json, application/vnd.docker.distribution.manifest.list.v2+json, application/vnd.docker.distribution.manifest.v2+json' \
        "https://registry-1.docker.io/v2/$repository/manifests/$reference")

    case $status in
        200)
            digest=$(awk 'tolower($1) == "docker-content-digest:" { sub(/\r$/, "", $2); print $2 }' "$headers")
            [[ $digest =~ ^sha256:[0-9a-f]{64}$ ]] ||
                { echo 'Brak poprawnego digestu w rejestrze.' >&2; exit 1; }
            ;;
        404) digest='' ;;
        *) printf 'Docker Hub zwrócił HTTP %s dla %s:%s\n' "$status" "$repository" "$reference" >&2; exit 1 ;;
    esac
    if [[ -z $expected || $digest == "$expected" ]]; then
        printf '%s\n' "$digest"
        exit 0
    fi
    if (( delay > 0 )); then
        printf 'Czekam na digest %s dla %s:%s.\n' "$expected" "$repository" "$reference" >&2
        sleep "$delay"
    fi
done

printf 'Docker Hub: %s:%s oczekiwano %s, odczytano %s.\n' \
    "$repository" "$reference" "$expected" "${digest:-brak}" >&2
exit 1
