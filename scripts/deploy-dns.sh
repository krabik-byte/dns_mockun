#!/usr/bin/env bash
set -euo pipefail

: "${OBRAZ:?Podaj repozytorium Docker Hub}"
: "${TAG:?Podaj unikalny tag}"
: "${DIGEST:?Podaj digest obrazu}"
: "${DNS_SERVER_IP:?Brak IP serwera DNS}"
[[ $TAG =~ ^b[0-9]+-[0-9a-f]{7,40}$ && $DIGEST =~ ^sha256:[0-9a-f]{64}$ ]]

image="$OBRAZ:$TAG@$DIGEST"
export DIGEST_SUFFIX="@$DIGEST"
printf 'Wdrożenie %s na %s (%s)\n' "$image" "$(hostname -f)" "$DNS_SERVER_IP"
docker pull "$image"
candidate_id=$(docker image inspect -f '{{.Id}}' "$image")
serials=$(bash scripts/dns-serials.sh "$image")
read -r forward reverse <<< "$serials"
printf 'SOA w obrazie: mockun.lan=%s 20.0.10.in-addr.arpa=%s\n' "$forward" "$reverse"

project=dns_mockun
previous=$(docker ps -a --filter 'name=^/serwer-dns$' --format '{{.ID}}')
if [[ -n $previous ]]; then
    project=$(docker inspect -f '{{index .Config.Labels "com.docker.compose.project"}}' "$previous")
    service=$(docker inspect -f '{{index .Config.Labels "com.docker.compose.service"}}' "$previous")
    previous_image=$(docker inspect -f '{{.Config.Image}}' "$previous")
    previous_running=$(docker inspect -f '{{.State.Running}}' "$previous")
    if [[ -z $project || $service != dns || $previous_image != "$OBRAZ:"* ]]; then
        echo 'Istniejący kontener serwer-dns nie należy do oczekiwanej usługi Compose.' >&2
        exit 1
    fi
fi
compose=(docker compose --project-name "$project")

restore() {
    printf 'Test nie przeszedł. Przywracanie poprzedniego stanu DNS.\n' >&2
    if [[ -z $previous ]]; then
        "${compose[@]}" rm --stop --force dns
        return
    fi

    local ref=${previous_image#"$OBRAZ:"}
    local suffix=${ref#"${ref%%@*}"}
    if [[ $previous_running == true ]]; then
        TAG="${ref%%@*}" DIGEST_SUFFIX="$suffix" "${compose[@]}" up -d --no-build --pull never dns
    else
        "${compose[@]}" stop dns &&
            TAG="${ref%%@*}" DIGEST_SUFFIX="$suffix" "${compose[@]}" create --no-build --pull never dns
    fi
}

answer() {
    local expected=$1 type=$2 name=$3 transport=${4:-+notcp}
    local result record
    printf '\n$ dig @%s %s %s %s\n' "$DNS_SERVER_IP" "$name" "$type" "$transport"
    result=$(dig "@$DNS_SERVER_IP" "$name" "$type" "$transport" \
        +norecurse +time=2 +tries=1 +noall +comments +answer)
    printf '%s\n' "$result"
    grep -q 'status: NOERROR,' <<< "$result"
    grep -q 'flags:.* aa[ ;]' <<< "$result"
    record=$(awk -v type="$type" '$4 == type { if (type == "SOA") print $7; else print $5 }' <<< "$result")
    if [[ $record != "$expected" ]]; then
        printf 'Oczekiwano %s, otrzymano %s\n' "$expected" "$record" >&2
        return 1
    fi
}

trap 'status=$?; if (( status != 0 )); then restore || echo "::error::Przywrócenie poprzedniego stanu DNS nie powiodło się."; fi' EXIT
"${compose[@]}" up -d --no-build --pull never dns
[[ $(docker inspect -f '{{.Image}}' serwer-dns) == "$candidate_id" ]]
for attempt in {1..15}; do
    if dig "@$DNS_SERVER_IP" mockun.lan SOA +short +norecurse +time=1 +tries=1 2>/dev/null |
        grep -q 'ns1\.mockun\.lan\.'; then
        break
    fi
    sleep 2
done
answer 10.0.20.14 A www.mockun.lan
answer 10.0.20.13 A www-test.mockun.lan
answer prod.mockun.lan. PTR 14.20.0.10.in-addr.arpa.
answer "$forward" SOA mockun.lan
answer "$reverse" SOA 20.0.10.in-addr.arpa.
answer 10.0.20.14 A www.mockun.lan +tcp
trap - EXIT
printf '\nOdbiór DNS: OK | %s\n' "$image"
