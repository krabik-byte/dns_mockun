#!/usr/bin/env bash
set -euo pipefail

repository=${1:?Podaj repozytorium Docker Hub}
reference=${2:?Podaj tag lub digest}
token=$(curl -fsS --retry 3 --get 'https://auth.docker.io/token' \
    --data-urlencode 'service=registry.docker.io' \
    --data-urlencode "scope=repository:$repository:pull" | jq -er .token)

headers=$(mktemp)
trap 'rm -f -- "$headers"' EXIT
status=$(curl -sS --retry 3 --head --output "$headers" --write-out '%{http_code}' \
    -H "Authorization: Bearer $token" \
    -H 'Accept: application/vnd.oci.image.index.v1+json, application/vnd.oci.image.manifest.v1+json, application/vnd.docker.distribution.manifest.list.v2+json, application/vnd.docker.distribution.manifest.v2+json' \
    "https://registry-1.docker.io/v2/$repository/manifests/$reference")

case $status in
    200)
        digest=$(awk 'tolower($1) == "docker-content-digest:" { sub(/\r$/, "", $2); print $2 }' "$headers")
        [[ $digest =~ ^sha256:[0-9a-f]{64}$ ]] || { echo 'Brak poprawnego digestu w rejestrze.' >&2; exit 1; }
        printf '%s\n' "$digest"
        ;;
    404) ;;
    *) printf 'Docker Hub zwrócił HTTP %s dla %s:%s\n' "$status" "$repository" "$reference" >&2; exit 1 ;;
esac
