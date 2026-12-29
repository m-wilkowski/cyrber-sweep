# sweep: wspólne funkcje (wyjście, log, podsumowanie, pomiar czasu).
# Moduł wczytywany przez sweep; sam niczego nie uruchamia.
# shellcheck shell=bash

# Kolory tylko na terminalu; log i przekierowanie dostają czysty tekst.
if [ -t 1 ] && [ -z "${NO_COLOR:-}" ]; then
    NIEBIESKI=$'\033[1;34m' GRUBO=$'\033[1m' ZOLTY=$'\033[1;33m'
    CZERWONY=$'\033[1;31m' SZARY=$'\033[90m' ZWYKLY=$'\033[0m' ZIELONY=$'\033[1;32m' CYJAN=$'\033[36m'
else
    NIEBIESKI='' GRUBO='' ZOLTY='' CZERWONY='' SZARY='' ZWYKLY='' ZIELONY='' CYJAN=''
fi
# Szerokość ramek i nagłówków: terminal, ale nie szerzej niż 78 i nie węziej niż 60 znaków.
SZEROKOSC=$(tput cols 2>/dev/null || echo 78)
[ "$SZEROKOSC" -gt 78 ] && SZEROKOSC=78
[ "$SZEROKOSC" -lt 60 ] && SZEROKOSC=60

# `dnf -C` bez roota czyta ~/.cache/libdnf5, którego nic nie odświeża: 24.11.2026 cache z 17.11 nie znał
# dbip-lite z repo updates i krok 5 meldował je jako pakiety spoza repozytoriów. Krok 1 odświeża cache roota.
# DNF_ZRODLO z kroku 1 wskazuje katalog cache „updates”: bez niego 25.12.2026 krok 4 nie znalazł metadanych.
DNF_ZRODLO=()
dnf() {
    if [ "${1:-}" = -C ]; then shift; command dnf -C --setopt=cachedir=/var/cache/libdnf5 "${DNF_ZRODLO[@]}" "$@"; else command dnf "$@"; fi
}

# Filtr ekranu: pogrubia nagłówki „-- ”, wyróżnia uwagi i błędy.
# Kolor niesie tylko stan (29.11.2026): cała linia z uwagą żółta, błąd czerwony, nagłówki pogrubione,
# a zwykłe szczegóły szare, żeby uwagi same rzucały się w oczy. Linie z własnymi kolorami zostają.
koloruj_linie() {
    sed -u -e "s/^-- .*/$GRUBO&$ZWYKLY/" -e "s/^── .*/$NIEBIESKI&$ZWYKLY/" -e "s/^.*$ZN_UWAGA.*/$ZOLTY&$ZWYKLY/" \
        -e "s/^.*$ZN_BLAD.*/$CZERWONY&$ZWYKLY/" -e "s/$ZN_PROPOZYCJA/$NIEBIESKI&$ZWYKLY/" \
        -e "/\x1b/!s/^   .*/$SZARY&$ZWYKLY/"
}
koloruj() {
    if [ -t 1 ]; then koloruj_linie; else cat; fi
}

# Sekcja z jedną linią ZN_BRAK albo ZN_NIE idzie w linii nagłówka: „-- Usługi z błędami: brak”.
# 16.11.2026 krok 4 miał ok. 80 linii nawet przy pełnym porządku. fflush, bo ekran ma iść na bieżąco.
scal_brak() {
    awk -v brak="   $ZN_BRAK" -v nie="   $ZN_NIE" '
        wstrzymany != "" {
            if ($0 == brak || $0 == nie) {
                s = $0; sub(/^ +/, "", s); sub(/\.$/, "", s)
                print wstrzymany " " tolower(s); fflush(); wstrzymany = ""; next
            }
            print wstrzymany; wstrzymany = ""
        }
        /^-- .*:$/ { wstrzymany = $0; next }
        { print; fflush() }
        END { if (wstrzymany != "") print wstrzymany }'
}

BLEDY=()
blad() { echo "   $ZN_BLAD $*" | koloruj; BLEDY+=("$*"); echo "$(t 'ERROR: %s' "$*")" >>"$LOG"; }
# powtorz ZNAK N: ciąg N znaków (także wielobajtowych, których printf %*s nie liczy dobrze).
powtorz() { local i w=""; for ((i = 0; i < $2; i++)); do w+=$1; done; printf '%s' "$w"; }

# Czas poprzedniego kroku pod jego treścią, żeby od razu było widać, co trwało.
KROK_START="" KROK_NAZWA=""
zakoncz_krok() {
    [ -n "$KROK_START" ] || return 0
    local t=$(( (${EPOCHREALTIME//[.,]/} - ${KROK_START//[.,]/}) / 100000 )) czas
    if [ "$t" -ge 600 ]; then czas="$((t / 600)) min $(( (t % 600) / 10 )) s"; else czas="$((t / 10))$PRZECINEK$((t % 10)) s"; fi
    printf '%s%*s⏱ %s%s\n' "$SZARY" $((SZEROKOSC - ${#czas} - 2)) '' "$czas" "$ZWYKLY" | na_ekran
    printf '   ⏱ %s: %s\n' "$KROK_NAZWA" "$czas" | tylko_do_logu
    KROK_START=""
}

# krok "N/M Nazwa" [OPIS] albo krok "Nazwa" [OPIS]: nagłówek z kropkami postępu i godziną, pod nim
# krótki opis kroku (co się dzieje, bez zaglądania w kod).
#   ━━ Sprzątanie ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━  ●●●○○○  07:02:30
krok() {
    zakoncz_krok
    local nazwa=$1 numer=0 razem=0 postep="" teraz linia
    if [[ $1 =~ ^([0-9]+)/([0-9]+)\ (.*)$ ]]; then
        numer=${BASH_REMATCH[1]} razem=${BASH_REMATCH[2]} nazwa=${BASH_REMATCH[3]}
        postep="$(powtorz ● "$numer")$(powtorz ○ $((razem - numer)))  "
    fi
    teraz=$(date +%T)
    linia=$(( SZEROKOSC - 4 - ${#nazwa} - ${#postep} - ${#teraz} - 1 ))
    {
        printf '\n%s━━ %s%s%s %s %s%s%s%s\n' "$NIEBIESKI" "$GRUBO" "$nazwa" "$NIEBIESKI" "$(powtorz ━ "$linia")" \
            "$CYJAN" "$postep" "$SZARY$teraz" "$ZWYKLY"
        [ -n "${2:-}" ] && printf '%s   %s%s\n' "$SZARY" "$2" "$ZWYKLY"
    } | na_ekran
    printf '\n━━ %s  %s\n' "$1" "$teraz" | tylko_do_logu
    KROK_START=$EPOCHREALTIME KROK_NAZWA=$nazwa
}

# Baner na starcie: data, tryb i plan przebiegu w zaokrąglonej ramce.
baner() {
    local tryb=$1 plan=$2 wew=$((SZEROKOSC - 4)) l1 l2
    l1="Sweep · $(data "$(t '%%A, %%F, %%H:%%M')")"
    l2="$tryb · $plan"
    printf '%s╭%s╮%s\n' "$NIEBIESKI" "$(powtorz ─ $((SZEROKOSC - 2)))" "$ZWYKLY"
    printf '%s│%s %s%s%s%*s %s│%s\n' "$NIEBIESKI" "$ZWYKLY" "$GRUBO" "$l1" "$ZWYKLY" $((wew - ${#l1})) '' "$NIEBIESKI" "$ZWYKLY"
    printf '%s│%s %s%s%s%*s %s│%s\n' "$NIEBIESKI" "$ZWYKLY" "$SZARY" "$l2" "$ZWYKLY" $((wew - ${#l2})) '' "$NIEBIESKI" "$ZWYKLY"
    printf '%s╰%s╯%s\n' "$NIEBIESKI" "$(powtorz ─ $((SZEROKOSC - 2)))" "$ZWYKLY"
}

# pozycja ZNAK NAZWA OPIS: wyrównany wiersz wyniku na ekran i do logu.
#   ✓ udana operacja   ↑ aktualizacja   ↷ do kwarantanny   ✕ usunięte   ! uwaga
# Długa nazwa (ścieżka) przenosi opis do następnej linii, żeby kolumna opisów się nie rozjeżdżała.
POZYCJA_SZER=30
ZMIANY=()
pozycja() {
    local znak=$1 nazwa=$2 opis=$3 kolor=""
    [ -n "${NAGLOWEK:-}" ] && pokaz "$NAGLOWEK"
    [ "$znak" = "↑" ] && ZMIANY+=("$nazwa")
    local kolor_nazwy=""
    [ "$znak" = "✓" ] && kolor_nazwy=$SZARY
    case $znak in
        ✓) kolor=$ZIELONY ;; ↑) kolor=$CYJAN ;; ↷) kolor=$ZOLTY ;; !) kolor=$ZOLTY ;; ✕) kolor=$SZARY ;;
    esac
    if [ ${#nazwa} -gt "$POZYCJA_SZER" ]; then
        printf '   %s%s%s %s\n   %*s %s%s%s\n' "$kolor" "$znak" "$ZWYKLY$kolor_nazwy" "$nazwa$ZWYKLY" 1 '' "$SZARY" "$(powtorz ' ' "$POZYCJA_SZER") $opis" "$ZWYKLY"
    else
        printf '   %s%s%s %s%*s %s%s%s\n' "$kolor" "$znak" "$ZWYKLY$kolor_nazwy" "$nazwa$ZWYKLY" $((POZYCJA_SZER - ${#nazwa})) '' "$SZARY" "$opis" "$ZWYKLY"
    fi
    [ -n "${W_DO_LOGU:-}" ] || printf '   %s %s  %s\n' "$znak" "$nazwa" "$opis" >>"$LOG"
}
# pokaz: tylko na ekran. zapisz: na ekran i do logu, żeby po przebiegu było widać, co ruszyło.
# naglowek TEKST: nagłówek sekcji, który pokazuje dopiero pierwsza pozycja, więc sekcja bez pozycji
# znika; każdy następny wiersz z pokaz go porzuca.
naglowek() { NAGLOWEK=$1; }
pokaz() { NAGLOWEK=; echo "$*" | koloruj; }

# do_logu POLECENIE...: wyjście na ekran (z kolorami) i do logu (czyste). Polecenie działa
# w bieżącej powłoce, więc zmienne ustawione w krokach 5 i 6 widzi podsumowanie. Jeden awk pisze
# log po kolei: linie z tylko_do_logu (znacznik \x1e) idą do logu bez znacznika, a na ekran nie,
# a linie z na_ekran (znacznik \x1d) odwrotnie.
do_logu() {
    local W_DO_LOGU=1
    "$@" > >(scal_brak | awk -v plik="$LOG" '{ t = sub(/^\x1e/, ""); e = sub(/^\x1d/, "")
        if (!e) { print >>plik; fflush(plik) }; if (!t) { print; fflush() } }' | koloruj) 2>&1
    wait $!
}
# tylko_do_logu < LINIE: szczegóły tylko do logu, w kolejności z resztą kroku.
tylko_do_logu() {
    if [ -n "${W_DO_LOGU:-}" ]; then sed $'s/^/\x1e/'; else cat >>"$LOG"; fi
}
# na_ekran < LINIE: tylko na ekran (znacznik \x1d), np. nagłówek kroku, którego log dostaje własną wersję.
na_ekran() {
    if [ -n "${W_DO_LOGU:-}" ]; then sed $'s/^/\x1d/'; else cat; fi
}
zapisz() { pokaz "$*"; echo "$*" >>"$LOG"; }

# wynik STAN ETYKIETA TEKST: linia podsumowania; STAN to ok, uwaga, blad albo info.
# Kontrola i sieć działają w potoku z tee (podpowłoka), więc linie idą przez plik.
# Czwarte, opcjonalne pole to pełna treść uwagi albo porada dla panelu „Wymaga uwagi”.
# wynik STAN KLUCZ TEKST [PORADA] [POLECENIE]: POLECENIE naprawia sprawę, okno uwag uruchamia je przyciskiem Napraw.
wynik() { printf '%s\t%s\t%s\t%s\t%s\n' "$1" "$2" "$3" "${4:-}" "${5:-}" >>"$PODSUMOWANIE"; }

# wykres LICZBY...: mini-wykres ▁▂▃▄▅▆▇█ od zera do największej wartości, więc spadek widać jako
# niski słupek obok wysokich.
wykres() {
    awk '{ n = split("▁ ▂ ▃ ▄ ▅ ▆ ▇ █", z, " "); for (i = 1; i <= NF; i++) if ($i > m) m = $i
           for (i = 1; i <= NF; i++) printf "%s", z[(m ? int($i * 7 / m + 0.5) : 0) + 1] }' <<<"$*"
}

# github_api ŚCIEŻKA: zapytanie do api.github.com. Bez logowania GitHub daje 60 zapytań na godzinę
# z jednego IP, a przebieg robi ich kilkanaście (17.11.2026 testy wyczerpały limit, 403). Token z gh
# podnosi limit do 5000 i idzie tylko do api.github.com. Bez export, bo token ma uprawnienia repo
# i workflow, a dziedziczyłyby go skrypty postinstall z npm i programy uruchamiane przez wtyczki.
# Root (timer) nie pyta gh: gh szuka tokenu w keyringu przez sesyjną magistralę dbus, a bez niej
# autostart uruchamia dbus-daemon roota, którego SELinux blokuje na plikach usług flatpaków.
if [ -z "${GITHUB_TOKEN:-}" ] && [ "$(id -u)" -ne 0 ] && command -v gh >/dev/null; then
    GITHUB_TOKEN=$(gh auth token 2>/dev/null)
fi
github_api() {
    if [ -n "${GITHUB_TOKEN:-}" ]; then
        curl -fsSL --max-time 20 -H "Authorization: Bearer $GITHUB_TOKEN" "https://api.github.com/$1"
    else
        curl -fsSL --max-time 20 "https://api.github.com/$1"
    fi
}

ostatnia_transakcja_dnf() { dnf history list 2>/dev/null | awk 'NR == 2 {print $1}'; }
nowsza() { [ "$1" != "$2" ] && [ "$(printf '%s\n%s\n' "$1" "$2" | sort -V | tail -1)" = "$2" ]; }
wolne_miejsce() { df --output=avail -B1 / | tail -1; }

# gb BAJTY MIEJSC: gigabajty binarne, jak w df -h i GNOME, ze znakiem dziesiętnym języka.
gb() { awk -v b="$1" -v m="$2" -v p="$PRZECINEK" 'BEGIN { s = sprintf("%." m "f", b / 1073741824); sub(/\./, p, s); print s }'; }

# czytelnie BAJTY: „12 kB” poniżej megabajta, „15 MB” poniżej gigabajta, wyżej „1,2 GB”.
czytelnie() {
    if [ "$1" -lt 1048576 ]; then echo "$(( ($1 + 1023) / 1024 )) kB"
    elif [ "$1" -lt 1073741824 ]; then echo "$(( $1 / 1048576 )) MB"; else echo "$(gb "$1" 1) GB"; fi
}

# Czas od znacznika $EPOCHREALTIME w sekundach z jednym miejscem po przecinku (kropce po angielsku).
# 06.10.2026 krok 5 trwał 69 s zamiast 21 s i log nie mówił, które sprawdzenie zwlekało.
odmierz() {
    local teraz=${EPOCHREALTIME//[.,]/} od=${2//[.,]/}
    od=$((od + CZEKANIE * 1000000))
    CZASY+=("$1 $(( (teraz - od) / 1000000 ))$PRZECINEK$(( (teraz - od) / 100000 % 10 )) s")
    [ "$CZEKANIE" -eq 0 ] || CZASY+=("$(t 'waiting for an answer') $CZEKANIE s")
    CZEKANIE=0
}

# sudo_z_pytaniem POLECENIE...: sudo na terminalu, z pomiarem czekania na odpowiedź. 28.12.2026 dnf stał 65 min
# na pytaniu [y/N], a raport podał „dnf 4059,7 s”. Pytanie widać z jądra: ostatni proces potomny stoi w read
# (numer 0 na x86_64, 63 na aarch64) z deskryptora 0. Procesy roota podejrzy tylko root, więc strażnik ma własne
# sudo; podwójny fork wyłącza go z drzewa, które sprawdza.
CZEKANIE=0 PROG_CZEKANIA=60
sudo_z_pytaniem() {
    local ile kod straznik='while [ -d "/proc/$1" ]; do
            p=$1; while n=; read -r n _ <"/proc/$p/task/$p/children"; [ -n "$n" ]; do p=$n; done
            read -r nr fd _ <"/proc/$p/syscall" && [[ "$nr $fd" =~ ^(0|63)\ 0x0$ ]] && echo czeka
            sleep 1
        done'
    {
        ile=$(powloka=$BASHPID
            ( sudo -n bash -c "$straznik" _ "$powloka" </dev/null 2>/dev/null 3>&- | licz_czekanie "$1" & )
            sudo "$@" >&3)
        kod=$?
    } 3>&1
    CZEKANIE=$ile SECONDS=$((SECONDS - ile))
    [ -z "$KROK_START" ] || KROK_START=$((${KROK_START%%[.,]*} + ile)).${KROK_START##*[.,]}
    return "$kod"
}
licz_czekanie() {
    local linia ile=0
    while read -r linia; do
        if [ "$linia" = czeka ] && [ $((++ile)) -eq "$PROG_CZEKANIA" ] && command -v notify-send >/dev/null; then
            notify-send -a Sweep -i cyrber-sweep -h string:desktop-entry:cyrber-sweep \
                "$(t 'Sweep is waiting for an answer')" "$(t '%s asks a question in the terminal' "$1")" >/dev/null
        fi
    done
    echo "$ile"
}

# Konto właściciela: przy `--stan` przez pkexec skrypt działa jako root, a usługi użytkownika,
# jego dziennik i pliki należą do PKEXEC_UID.
UID_WLASCICIELA=${PKEXEC_UID:-$(id -u)}
systemctl_uz() {
    if [ "$(id -u)" -eq 0 ] && [ -n "${PKEXEC_UID:-}" ]; then
        # Nie -M UŻYTKOWNIK@: systemd uruchamia wtedy jednostkę pośredniczącą, a w usłudze timera SELinux
        # nie pozwala mu pisać do jej potoku (init_t → initrc_t) i polecenie kończy się „Bad message”.
        XDG_RUNTIME_DIR="/run/user/$PKEXEC_UID" DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/$PKEXEC_UID/bus" \
            jako_wlasciciel systemctl --user "$@"
    else
        systemctl --user "$@"
    fi
}
# pip i npm jako root czytają cudzy cache (fałszywe ostrzeżenie pip) i zostawiają w ~ pliki roota.
# Pod pkexec root ma tylko systemowy PATH (sweep), a programy z ~ uruchamia przez to konto
# z PATH właściciela: kod z ~ (git config, skrypty, .pth Pythona) nie może działać jako root.
# Konfiguracja: ~/.config/cyrber-sweep/config, wiersze KLUCZ=wartość, # zaczyna komentarz, ~ na początku
# ścieżki to katalog domowy, elementy list rozdzielają spacje. sweep czyta plik jako dane, bez source,
# a pod pkexec przez właściciela, bo dowiązanie w ~ pokazałoby rootowi dowolny plik.
# Bez pliku obowiązują wartości poniżej.
PLIK_KONFIGURACJI="${XDG_CONFIG_HOME:-$HOME/.config}/cyrber-sweep/config"
KATALOGI_PROJEKTOW=("$HOME")      # worktree repozytoriów KATALOG/*/.git
WYJATKI_HIGIENY=(ms-playwright)   # wzorce nazw w ~/.cache, których higiena nie rusza
NPM_PREFIX="$HOME/.npm-global"
HIGIENA_DNI=90   # pozostałości i cache bez zmian dłużej idą do kwarantanny
BATERIA_MIN=30   # poniżej tylu procent bez zasilacza kroki 1 i 3 czekają
SCRUB_DNI=35     # starszy wynik btrfs scrub to uwaga
POMIJANE_SPOZA_REPO=()  # RPM-y spoza repozytoriów, których krok 5 nie zgłasza (poza pakietami wtyczek)
POMIJANE_OBRAZY=()      # obrazy Podmana (REPOZYTORIUM:TAG), których krok 5 nie zgłasza jako nieużywanych
POMIJANE_NPM=()         # globalne pakiety npm, których krok 2 nie aktualizuje
STRONY=()               # adresy https, których dostępność i certyfikat TLS sprawdza krok 4
# JEZYK (pl, en) czyta ustaw_jezyk na końcu modułu; --config pokazuje język, który obowiązuje.
KLUCZE_KONFIGURACJI=(JEZYK KATALOGI_PROJEKTOW WYJATKI_HIGIENY NPM_PREFIX HIGIENA_DNI BATERIA_MIN SCRUB_DNI
    POMIJANE_SPOZA_REPO POMIJANE_OBRAZY POMIJANE_NPM ANALIZA_AI STRONY)

# wczytaj_konfiguracje: wartości z pliku; błędny wiersz to komunikat i kod 2.
wczytaj_konfiguracje() {
    [ -f "$PLIK_KONFIGURACJI" ] || return 0
    local wiersz klucz wartosc nr=0
    while IFS= read -r wiersz || [ -n "$wiersz" ]; do
        nr=$((nr + 1))
        [[ $wiersz =~ ^[[:space:]]*(#|$) ]] && continue
        klucz=${wiersz%%=*} wartosc=${wiersz#*=}
        [[ $wiersz == *=* ]] || klucz=""
        case $klucz in
            HIGIENA_DNI|BATERIA_MIN|SCRUB_DNI)
                [[ $wartosc =~ ^[0-9]+$ ]] || { echo "$(t 'sweep: %s, line %s: %s must be a number' "$PLIK_KONFIGURACJI" "$nr" "$klucz")" >&2; return 2; }
                printf -v "$klucz" %s "$wartosc" ;;
            JEZYK)
                [[ $wartosc =~ ^[a-z]{2,3}$ ]] || { echo "$(t 'sweep: %s, line %s: JEZYK is a language code, e.g. pl or en' "$PLIK_KONFIGURACJI" "$nr")" >&2; return 2; } ;;
            NPM_PREFIX) NPM_PREFIX=${wartosc/#\~/$HOME} ;;
            ANALIZA_AI)
                [[ $wartosc =~ ^(claude)?$ ]] || { echo "$(t 'sweep: %s, line %s: ANALIZA_AI is claude or empty' "$PLIK_KONFIGURACJI" "$nr")" >&2; return 2; }
                ANALIZA_AI=$wartosc ;;
            BINARKA_GITHUB)
                # Polecenie i repozytorium trafiają do ścieżek i adresów, więc tylko bezpieczne znaki.
                local polecenie repo wzorzec reszta
                read -r polecenie repo wzorzec reszta <<<"$wartosc"
                if ! [[ $polecenie =~ ^[A-Za-z0-9_][A-Za-z0-9._-]*$ && $repo =~ ^[A-Za-z0-9._-]+/[A-Za-z0-9._-]+$ ]] ||
                    [ -z "$wzorzec" ] || [ -n "$reszta" ]; then
                    echo "$(t 'sweep: %s, line %s: BINARKA_GITHUB is COMMAND OWNER/REPO PATTERN' "$PLIK_KONFIGURACJI" "$nr")" >&2
                    return 2
                fi
                BINARKI_GITHUB+="$polecenie $repo $wzorzec"$'\n' ;;
            KATALOGI_PROJEKTOW)
                read -ra KATALOGI_PROJEKTOW <<<"$wartosc"
                KATALOGI_PROJEKTOW=("${KATALOGI_PROJEKTOW[@]/#\~/$HOME}") ;;
            STRONY)
                # Adres trafia do curl i openssl, więc tylko https i znaki adresu bez znaków powłoki.
                read -ra STRONY <<<"$wartosc"
                local adres
                for adres in "${STRONY[@]}"; do
                    [[ $adres =~ ^https://[A-Za-z0-9.-]+(:[0-9]+)?(/[A-Za-z0-9._~/%?=\&-]*)?$ ]] ||
                        { echo "$(t 'sweep: %s, line %s: STRONY is a list of https:// addresses' "$PLIK_KONFIGURACJI" "$nr")" >&2; return 2; }
                done ;;
            WYJATKI_HIGIENY|POMIJANE_SPOZA_REPO|POMIJANE_OBRAZY|POMIJANE_NPM)
                # shellcheck disable=SC2229 # read do zmiennej o nazwie z klucza
                read -ra "$klucz" <<<"$wartosc" ;;
            *) echo "$(t 'sweep: %s, line %s: unknown key or no = sign: %s' "$PLIK_KONFIGURACJI" "$nr" "${wiersz:0:40}")" >&2; return 2 ;;
        esac
    done < <(jako_wlasciciel cat -- "$PLIK_KONFIGURACJI")
}
pokaz_konfiguracje() {
    local k w
    echo "# $PLIK_KONFIGURACJI$([ -f "$PLIK_KONFIGURACJI" ] || t ': no file, default values')"
    for k in "${KLUCZE_KONFIGURACJI[@]}"; do w="${k}[*]"; echo "$k=${!w-}"; done
    awk 'NF { print "BINARKA_GITHUB=" $1 " " $2 " " $3 }' <<<"$BINARKI_GITHUB"
}

jako_wlasciciel() {
    if [ "$(id -u)" -eq 0 ] && [ -n "${PKEXEC_UID:-}" ]; then
        runuser -u "$(id -nu "$PKEXEC_UID")" -- env PATH="${PATH_WLASCICIELA:-$PATH}" "$@" 9<&-
    else
        "$@"
    fi
}

# do_pliku_wlasciciela [-a] PLIK: zapisuje wejście jako właściciel. Root pod pkexec nie pisze w ~,
# bo dowiązanie podrzucone w ~/.local/state przekierowałoby jego zapis na dowolny plik systemu.
do_pliku_wlasciciela() { jako_wlasciciel tee "$@" >/dev/null; }

# nowy_log PLIK: pod pkexec root pisze log do własnego pliku w /tmp, a zakoncz_log przepisuje go
# jako właściciel do PLIK; plik w ~ dałoby się w trakcie przebiegu podmienić na dowiązanie.
nowy_log() {
    LOG_CEL=$1
    if [ "$(id -u)" -eq 0 ] && [ -n "${PKEXEC_UID:-}" ]; then
        LOG=$(mktemp -t sweep-log.XXXXXX)
    else
        LOG=$1
        : >>"$LOG"
    fi
}
zakoncz_log() {
    # Wyjście przed przebiegiem (--config, kwarantanna, brak terminala) zostawiłoby pusty plik w rotacji.
    [ -s "$LOG" ] || { rm -f -- "$LOG"; return 0; }
    [ "$LOG" = "$LOG_CEL" ] && return 0
    do_pliku_wlasciciela "$LOG_CEL" <"$LOG" && rm -f -- "$LOG"
}

# zablokuj KATALOG: drugi przebieg naraz uruchomiłby drugi dnf i drugą migawkę pre bez pary.
# Root blokuje ten moduł, otwarty tylko do odczytu: sweep sprawdził już, że należy do roota i nikt
# inny go nie zmieni, a w ~ dowiązanie podmienione między sprawdzeniem a otwarciem dałoby rootowi
# deskryptor dowolnego pliku. --stan pod pkexec nie wyklucza się wtedy z przebiegiem użytkownika,
# ale niczego w systemie nie zmienia. Użytkownik zakłada blokadę w KATALOGU.
PLIK_BLOKADY_ROOTA=${BASH_SOURCE[0]}
zablokuj() {
    if [ "$(id -u)" -eq 0 ]; then
        exec 9<"$PLIK_BLOKADY_ROOTA" && flock -n 9
        return
    fi
    [ ! -L "$1/.blokada" ] && jako_wlasciciel touch "$1/.blokada" && [ ! -L "$1/.blokada" ] ||
        { echo "sweep: $(t '%s/.blokada is a symlink or cannot be created, stopping' "$1")" >&2; return 1; }
    exec 9<"$1/.blokada" && flock -n 9
}

# Język interfejsu: tekst źródłowy po angielsku w kodzie, tłumaczenia z komunikaty/JĘZYK.po, które
# install.sh kompiluje do $PREFIX/share/locale. Tłumaczenie idzie do printf jako format, a nie przez
# $"...", bo bash rozwija w nim $(...) i plik tłumaczenia wykonywałby kod.
TEXTDOMAIN=cyrber-sweep
TEXTDOMAINDIR=${TEXTDOMAINDIR:-$(dirname "${BASH_SOURCE[0]}")/../../share/locale}

# ustaw_jezyk: JEZYK z otoczenia, potem z pliku konfiguracji, potem z locale; bez tłumaczenia angielski.
# gettext bierze LANGUAGE pod uwagę tylko przy locale innym niż C, więc tłumaczenie idzie przez
# zainstalowane locale tego języka (pl_PL.utf8 z glibc-langpack-pl).
ustaw_jezyk() {
    local j=${JEZYK:-} jawny=1
    [ -n "$j" ] || [ ! -f "$PLIK_KONFIGURACJI" ] || j=$(jako_wlasciciel sed -n 's/^JEZYK=//p' -- "$PLIK_KONFIGURACJI" | tail -1)
    [ -n "$j" ] || { jawny=0; j=${LC_ALL:-${LC_MESSAGES:-${LANG:-en}}}; }
    JEZYK=${j%%[_.@]*} LOCALE_JEZYKA=""
    if [ "$JEZYK" != en ]; then
        [[ $JEZYK =~ ^[a-z]{2,3}$ ]] && [ -f "$TEXTDOMAINDIR/$JEZYK/LC_MESSAGES/$TEXTDOMAIN.mo" ] &&
            LOCALE_JEZYKA=$(locale -a | grep -m1 -E "^${JEZYK}_[A-Z]+\.utf-?8$")
        if [ -z "$LOCALE_JEZYKA" ]; then
            [ "$jawny" -eq 0 ] || echo "sweep: no translation or ${JEZYK}_* locale for language $JEZYK, using English" >&2
            JEZYK=en
        fi
    fi
    # Znak dziesiętny i nazwy dni z locale języka: po angielsku kropka i C.
    PRZECINEK=$(LC_ALL=${LOCALE_JEZYKA:-C} locale decimal_point)
    # Krótka data bez roku dla date i strftime: „28.11” po polsku, „11-28” po angielsku.
    FORMAT_DNIA=$(t '%%m-%%d')
    # Znaczniki, po których logika rozpoznaje linie (uwagi do podsumowania, „brak” w nagłówku, kolory).
    ZN_UWAGA=$(t 'WARNING:') ZN_BLAD=$(t 'Failed:') ZN_PROPOZYCJA=$(t 'SUGGESTION:') ZN_BRAK=$(t 'None.') ZN_NIE=$(t 'No.')
}
# data FORMAT: date z nazwami dni i miesięcy w języku interfejsu; FORMAT z t z %% zamiast %.
data() { LC_ALL=${LOCALE_JEZYKA:-C} date "+$1"; }
# t FORMAT [ARG...]: przetłumaczony FORMAT przez printf, bez nowej linii.
t() {
    local f=$1; shift
    [ "$JEZYK" = en ] || f=$(LC_ALL=$LOCALE_JEZYKA LANGUAGE=$JEZYK TEXTDOMAINDIR=$TEXTDOMAINDIR gettext -d "$TEXTDOMAIN" -- "$f")
    printf -- "$f" "$@"
}
# tn N POJEDYNCZA MNOGA [ARG...]: jak t, z formą liczebnika dla N według Plural-Forms języka.
tn() {
    local n=$1 f=$2
    [ "$n" -eq 1 ] || f=$3
    [ "$JEZYK" = en ] || f=$(LC_ALL=$LOCALE_JEZYKA LANGUAGE=$JEZYK TEXTDOMAINDIR=$TEXTDOMAINDIR ngettext -d "$TEXTDOMAIN" -- "$2" "$3" "$n")
    shift 3
    printf -- "$f" "$@"
}
ustaw_jezyk

# --pomin=LISTA (--skip=): kroki 1-3 do pominięcia, nazwy po polsku albo po angielsku, jak opcje.
POMIN=()
# dodaj_pominiete LISTA: nazwy po przecinku; nieznana nazwa kończy się kodem 2.
dodaj_pominiete() {
    local k
    for k in ${1//,/ }; do
        case $k in
            system) POMIN+=(system) ;;
            narzedzia|tools) POMIN+=(narzedzia) ;;
            sprzatanie|cleanup) POMIN+=(sprzatanie) ;;
            *) return 2 ;;
        esac
    done
}
pominiety() { [[ " ${POMIN[*]} " == *" $1 "* ]]; }
