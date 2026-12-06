# Serwer DNS firmy MockunNet (repozytorium `dns_mockun`)

Autorytatywny serwer DNS (BIND 9) w kontenerze Docker dla strefy `mockun.lan` oraz
strefy odwrotnej `20.0.10.in-addr.arpa`. GitHub Actions sprawdza konfigurację, publikuje obraz i wdraża go na TEST oraz PROD.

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
  `RRRRMMDDNN`). CI zatrzymuje przebieg przy zmianie strefy bez zwiększenia seriala.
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

## Potoki GitHub Actions

`DNS CI/CD` sprawdza konfigurację, obie strefy, wzrost seriali SOA i Dockerfile. Push na `main` publikuje i testuje obraz na TEST, a wdrożenie tej samej wersji na PROD wymaga akceptacji. Tag Git `vMAJOR.MINOR.PATCH` z `main` publikuje obraz i wersję `MAJOR.MINOR.PATCH`. Harmonogram pobiera bazę od nowa, pomija cache budowania i wdraża obraz na TEST.

W `Ręczne wdrożenie DNS` wybierz gałąź `main`, podaj unikalny tag obrazu i wybierz `Testowe` albo `Produkcyjne`. Dla PROD podaj też numer przebiegu, którego zadanie TEST zapisało artefakt `dns-test-<tag>`. Taki numer znajduje się w adresie przebiegu za `/actions/runs/`. Workflow porównuje zapisany digest z rejestrem i kieruje wdrożenie do akceptacji.

Wdrożenia używają pary unikalnego tagu i digestu. Testy po wdrożeniu porównują rekordy A i PTR oraz serial obu stref z wybranego obrazu. Przy wycofaniu zmian podaj tag poprzedniego przetestowanego obrazu. Błąd testu po podmianie uruchamia przywracanie poprzedniego kontenera.
