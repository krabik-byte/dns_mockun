#!/usr/bin/env bash
set -euo pipefail

image=${1:?Docker image required}
zone=${2:?Zone required}
file=${3:?Zone file required}

skip() {
    printf 'SOA %s: pominięto (%s).\n' "$zone" "$1"
    exit 0
}

case ${CI_EVENT:?GitHub event required} in
    pull_request)
        base=${PR_BASE:?Missing pull request base}
        ;;
    push)
        [[ ${CI_REF:-} != refs/tags/* ]] || skip 'push taga'
        base=${PUSH_BEFORE:?Missing commit before push}
        [[ ! $base =~ ^0+$ ]] || skip 'pierwszy push gałęzi'
        ;;
    schedule)
        skip 'harmonogram'
        ;;
    *)
        skip "zdarzenie $CI_EVENT bez commita bazowego"
        ;;
esac

if ! git cat-file -e "$base^{commit}" 2>/dev/null; then
    git fetch --no-tags origin "$base"
fi
git cat-file -e "$base^{commit}"
git cat-file -e "$base:$file" 2>/dev/null || skip 'nowa strefa'
if git diff --quiet "$base" HEAD -- "$file"; then
    skip 'plik strefy bez zmian'
fi

previous=$(mktemp)
trap 'rm -f -- "$previous"' EXIT
git show "$base:$file" > "$previous"
# named-checkzone normalizuje format SOA, łącznie z komentarzami i zawijaniem linii.
serial() {
    local source=$1
    docker run --rm --mount "type=bind,src=$source,dst=/tmp/check.zone,readonly" \
        "$image" named-checkzone -q -D -o - "$zone" /tmp/check.zone |
        awk 'toupper($4) == "SOA" { print $7 }'
}

old_serial=$(serial "$previous")
new_serial=$(serial "$PWD/$file")
printf 'SOA %s: %s (%s) -> %s (%s)\n' \
    "$zone" "$old_serial" "${base:0:8}" "$new_serial" "$(git rev-parse --short HEAD)"
if [[ ! $old_serial =~ ^[0-9]+$ || ! $new_serial =~ ^[0-9]+$ ]]; then
    echo "::error file=$file::Nie można odczytać pojedynczego seriala SOA."
    exit 1
fi
if (( 10#$new_serial <= 10#$old_serial )); then
    echo "::error file=$file::Serial SOA musi wzrosnąć przy zmianie pliku strefy."
    exit 1
fi
