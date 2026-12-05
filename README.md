# Serwer DNS firmy MockunNet (repozytorium `dns_mockun`)

Autorytatywny serwer DNS (BIND 9) w kontenerze Docker dla strefy `mockun.lan` oraz
strefy odwrotnej `20.0.10.in-addr.arpa`. Przepływy GitHub Actions są częścią
projektu do samodzielnego wykonania.

## Zawartość

| Plik / katalog | Przeznaczenie |
|---|---|
| `Dockerfile` | Obraz serwera BIND (Debian stable-slim + bind9 + narzędzia dig) |
| `bind-config/named.conf*` | Konfiguracja BIND (serwer autorytatywny, bez rekurencji) |
| `bind-config/db.mockun.lan` | Strefa wewnętrzna (rekordy A) |
| `bind-config/db.20.0.10` | Strefa odwrotna (rekordy PTR) |
| `docker-compose.yml` | Uruchomienie kontenera na TEST/PROD (obraz i tag ze zmiennych `OBRAZ` i `TAG`) |
| `.dockerignore` | Pliki pomijane przy budowaniu obrazu |

## Zasady pracy ze strefami

- Przy **każdej** zmianie pliku strefy należy zwiększyć numer seryjny SOA (format
  `RRRRMMDDNN`). Przepływ CI ma wykrywać zmianę strefy bez zwiększenia numeru (Część 3, pkt 4).
- Czasy TTL są celowo krótkie, aby zmiany szybko docierały do klientów przez AdGuard Home.
- Strefa odwrotna zawiera **jeden** rekord PTR na adres, wskazujący nazwę kanoniczną serwera
  (`prod`, `test`, `jenkins`, `agent`, `agh`, `gitlab`). Nazwy pomocnicze wskazujące ten sam adres
  (`ns1`, `www`, `www-test`) nie mają własnych rekordów PTR.

## Testy lokalne (np. na AGENT lub TEST z zainstalowanym Dockerem)

```bash
docker build -t dns-test .
docker run --rm dns-test named-checkconf /etc/bind/named.conf
docker run --rm dns-test named-checkzone mockun.lan /etc/bind/db.mockun.lan
docker run --rm dns-test named-checkzone 20.0.10.in-addr.arpa /etc/bind/db.20.0.10
```

Test działającego serwera (np. po wdrożeniu na TEST):

```bash
dig @127.0.0.1 www.mockun.lan +short          # oczekiwany adres PROD
dig @127.0.0.1 -x 10.0.20.14 +short               # oczekiwana nazwa prod.mockun.lan.
dig @127.0.0.1 mockun.lan SOA +short          # trzecie pole = numer seryjny strefy
```

Numer seryjny SOA pozwala sprawdzić, że serwer działa z właściwą wersją strefy. Wartość
oczekiwaną można odczytać z pliku strefy w obrazie, który miał zostać wdrożony, np.:

```bash
docker run --rm "$OBRAZ:$TAG" named-checkzone mockun.lan /etc/bind/db.mockun.lan
# wynik zawiera: "loaded serial <numer>"
```

Jeżeli na serwerze nie ma polecenia `dig`, można użyć narzędzi z obrazu, np.
`docker exec serwer-dns dig @127.0.0.1 www.mockun.lan +short`.

## Wdrożenie (kontrakt dla przepływu)

```bash
OBRAZ=login_docker_hub/dns_mockun TAG=b57-1a2b3c4 docker compose pull
OBRAZ=login_docker_hub/dns_mockun TAG=b57-1a2b3c4 docker compose up -d
```

Zmienne `OBRAZ` i `TAG` są wymagane - brak któregokolwiek przerywa polecenie. Dzięki temu na
TEST i PROD zawsze trafia jawnie wskazany, przetestowany obraz.

## Do wykonania samodzielnie (nie ma w tym repozytorium)

- przepływy w katalogu `.github/workflows/` (CI, CD, wycofanie zmian) - Część 3 projektu.
