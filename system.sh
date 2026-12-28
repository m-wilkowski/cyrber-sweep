# sweep: aktualizacje systemu (krok 1) i aktualizacje do zrobienia ręcznie.
# Moduł wczytywany przez sweep; sam niczego nie uruchamia.
# shellcheck shell=bash

# Wtyczki: ~/.config/cyrber-sweep/wtyczki.d/*.sh, po jednej na program spoza repozytoriów dnf
# (przykład: wtyczki/przyklad.sh w repo). Wtyczka ustawia NAZWA i co najmniej jedno z poniższych:
#   wtyczka_wersje        wypisuje „ZAINSTALOWANA NAJNOWSZA” (nic, gdy programu nie ma); krok 1
#                         aktualizuje przez wtyczka_aktualizuj ZAINSTALOWANA NAJNOWSZA, krok 4 zgłasza
#   wtyczka_narzedzia     krok 2, np. aktualizuj NARZĘDZIE POLECENIE...
#   wtyczka_sprzatanie    krok 3, np. usun_stare_wersje albo usun_nieuruchomione
#   ZNANE_PLIKI           wzorce nazw albo celów plików w ~/.local/bin, ~/bin i ~/.cargo/bin, które
#                         aktualizuje wtyczka, więc krok 5 ich nie zgłasza
# Opcjonalnie PAKIET (RPM, którego krok 5 nie zgłasza jako obcego) i WSKAZOWKA (co zrobić ręcznie,
# gdy wtyczka nie ma wtyczka_aktualizuj). Root nie wczytuje kodu z ~.
KATALOG_WTYCZEK="${XDG_CONFIG_HOME:-$HOME/.config}/cyrber-sweep/wtyczki.d"
# Wersje sprawdzone w kroku 1, żeby krok 4 nie pytał drugi raz.
declare -A SPRAWDZONE_WTYCZKI=()

# wtyczki POLECENIE: wczytuje po kolei każdą wtyczkę i wywołuje POLECENIE.
wtyczki() {
    [ "$(id -u)" -eq 0 ] && return 0
    local plik
    for plik in "$KATALOG_WTYCZEK"/*.sh; do
        [ -f "$plik" ] || continue
        unset -f wtyczka_wersje wtyczka_aktualizuj wtyczka_narzedzia wtyczka_sprzatanie
        NAZWA="" PAKIET="" WSKAZOWKA="" ZNANE_PLIKI=()
        # shellcheck source=/dev/null
        if ! . "$plik" || [ -z "$NAZWA" ] || { ! declare -F wtyczka_wersje wtyczka_narzedzia wtyczka_sprzatanie |
                grep -q . && [ ${#ZNANE_PLIKI[@]} -eq 0 ]; }; then
            blad "$(t 'plugin %s: no NAZWA, or no wtyczka_* functions and ZNANE_PLIKI' "${plik##*/}")"
            continue
        fi
        "$@"
    done
}

# hak_wtyczki FUNKCJA: wywołuje FUNKCJA wtyczki, gdy ją ma; kod różny od 0 to błąd w podsumowaniu.
hak_wtyczki() {
    declare -F "$1" >/dev/null || return 0
    "$1" || blad "$NAZWA ($1)"
}

# Krok 1: instalacja nowszej wersji przez wtyczka_aktualizuj.
aktualizuj_wtyczke() {
    declare -F wtyczka_wersje >/dev/null && declare -F wtyczka_aktualizuj >/dev/null || return 0
    local start=$EPOCHREALTIME wersje obecna najnowsza
    if ! wersje=$(wtyczka_wersje); then
        blad "$(t '%s (version check)' "$NAZWA")"
        return 0
    fi
    read -r obecna najnowsza <<<"$wersje"
    [ -n "$obecna" ] || return 0
    SPRAWDZONE_WTYCZKI[$NAZWA]=$obecna
    if [ -z "$najnowsza" ]; then
        blad "$(t '%s (version check)' "$NAZWA")"
    elif nowsza "$obecna" "$najnowsza"; then
        pozycja "↑" "$NAZWA" "$obecna → $najnowsza"
        if [ "${PLAN:-0}" -eq 1 ]; then
            :
        elif wtyczka_aktualizuj "$obecna" "$najnowsza"; then
            SPRAWDZONE_WTYCZKI[$NAZWA]=$najnowsza
        else
            blad "$(t '%s (update to %s)' "$NAZWA" "$najnowsza")"
        fi
    else
        pozycja "✓" "$NAZWA" "$(t '%s, up to date' "$obecna")"
    fi
    odmierz "$NAZWA" "$start"
}

# Krok 4: po pełnym przebiegu tylko potwierdzenie, przy --stan sprawdzenie bez instalacji.
powiadom_wtyczke() {
    declare -F wtyczka_wersje >/dev/null || return 0
    local start=$EPOCHREALTIME wersje obecna najnowsza
    if [ -n "${SPRAWDZONE_WTYCZKI[$NAZWA]:-}" ]; then
        echo "$NAZWA: $(t '%s (checked in step 1).' "${SPRAWDZONE_WTYCZKI[$NAZWA]}")"
        return 0
    fi
    wersje=$(wtyczka_wersje) || wersje="? "
    read -r obecna najnowsza <<<"$wersje"
    [ -n "$obecna" ] || return 0
    if [ -z "$najnowsza" ]; then
        echo "$NAZWA: $(t 'version check failed.')"
    elif ! nowsza "$obecna" "$najnowsza"; then
        echo "$NAZWA: $(t 'up to date (%s).' "$obecna")"
    elif declare -F wtyczka_aktualizuj >/dev/null; then
        RECZNE=$((RECZNE + 1))
        echo "$ZN_UWAGA $NAZWA: $(t 'version %s available (installed %s), a full sweep run will install it.' "$najnowsza" "$obecna")"
    else
        RECZNE=$((RECZNE + 1))
        echo "$ZN_UWAGA $NAZWA: $obecna → $najnowsza${WSKAZOWKA:+, $WSKAZOWKA}"
    fi
    odmierz "$NAZWA" "$start"
}

# github_najnowsza REPOZYTORIUM: „wersja adres sha256” RPM-a x86_64 z ostatniego wydania.
# Sumę podaje API GitHuba (pole digest), więc pobrany plik da się sprawdzić bez podpisu.
github_najnowsza() {
    github_api "repos/$1/releases/latest" 2>/dev/null |
        python3 -I -c '
import json, sys
d = json.load(sys.stdin)
a = next((a for a in d.get("assets", [])
          if a["name"].endswith(".x86_64.rpm") or (a["name"].endswith(".rpm") and "x86_64" in a["name"])), None)
dg = (a or {}).get("digest") or ""
print(d["tag_name"].lstrip("v"), a["browser_download_url"] if a else "-", dg[7:] if dg.startswith("sha256:") else "-")
' 2>/dev/null
}

# zainstaluj_rpm NAZWA ADRES SUMA: pobiera RPM, sprawdza sumę (SHA-256 albo SHA-512, po długości)
# i instaluje przez dnf. Funkcja pomocnicza dla wtyczek.
zainstaluj_rpm() {
    local katalog kod=1 sprawdz=sha256sum
    [ ${#3} -eq 128 ] && sprawdz=sha512sum
    katalog=$(mktemp -d -t sweep-rpm.XXXXXX)
    if curl -fsSL --max-time 600 -o "$katalog/pakiet.rpm" "$2" &&
        echo "$3  $katalog/pakiet.rpm" | $sprawdz -c --quiet; then
        sudo dnf install -y "$katalog/pakiet.rpm" && kod=0
    else
        echo "   $1: $(t 'download failed or the checksum does not match.')"
    fi
    rm -rf -- "$katalog"
    return $kod
}

powiadom_go() {
    [ -x /usr/local/go/bin/go ] || return 0
    local obecna najnowsza
    obecna=$(/usr/local/go/bin/go version | awk '{print $3}')
    najnowsza=$(curl -fsSL --max-time 20 'https://go.dev/VERSION?m=text' 2>/dev/null | head -1)
    if [ -z "$najnowsza" ]; then
        echo "Go: $(t 'version check failed.')"
    elif nowsza "${obecna#go}" "${najnowsza#go}"; then
        RECZNE=$((RECZNE + 1))
        echo "$ZN_UWAGA Go: $(t 'version %s available (installed %s) in /usr/local/go.' "${najnowsza#go}" "${obecna#go}")"
        echo "   $(t 'Download: %s' "https://go.dev/dl/$najnowsza.linux-amd64.tar.gz")"
    else
        echo "Go: $(t 'up to date (%s).' "${obecna#go}")"
    fi
}
# Pakiety pip --user z poprzedniej wersji Pythona: po upgrade Fedory ich polecenia w ~/.local/bin
# padają z ModuleNotFoundError (17.11.2026: 59 pakietów w python3.14, wykryte tydzień za późno).
raport_pythona() {
    local obecna katalog
    obecna=$(python3 -c 'import sys; print(f"python{sys.version_info[0]}.{sys.version_info[1]}")')
    for katalog in "$HOME"/.local/lib/python3.*/site-packages; do
        [ -d "$katalog" ] || continue
        case $katalog in */"$obecna"/*) continue ;; esac
        compgen -G "$katalog/*.dist-info" >/dev/null || continue
        RECZNE=$((RECZNE + 1))
        echo "$ZN_UWAGA pip --user: $(t 'packages in %s do not work under %s.' "${katalog#"$HOME"/}" "$obecna")"
        echo "   $(t 'Move programs to uv tool install, libraries: python3 -m pip install --user NAME')"
    done
}

raport_rustup() {
    local stare
    stare=$(jako_wlasciciel rustup toolchain list 2>/dev/null | grep -v '^stable' | sed 's/ (.*//')
    [ -n "$stare" ] && RECZNE=$((RECZNE + 1)) && echo "$ZN_UWAGA Rust: $(t 'extra toolchains (%s); remove unneeded ones: rustup toolchain uninstall NAME' "$(tr '\n' ' ' <<<"$stare" | sed 's/ $//')")"
}

raport_fedory() {
    local obecna najnowsza
    # shellcheck source=/dev/null
    obecna=$(. /etc/os-release && echo "$VERSION_ID")
    najnowsza=$(curl -fsSL --max-time 20 https://fedoraproject.org/releases.json 2>/dev/null |
        python3 -c 'import json, sys; print(max(int(r["version"]) for r in json.load(sys.stdin) if r["version"].isdigit()))' 2>/dev/null)
    if [ -z "$najnowsza" ]; then
        echo "Fedora: $(t 'release check failed.')"
    elif [ "$najnowsza" -gt "$obecna" ]; then
        RECZNE=$((RECZNE + 1))
        echo "$ZN_UWAGA Fedora: $(t 'version %s is out (you have %s).' "$najnowsza" "$obecna")"
        echo "   sudo dnf system-upgrade download --releasever=$najnowsza"
    else
        echo "Fedora: $(t '%s is the latest release.' "$obecna")"
    fi
}

# Serwer lustrzany Fedory bywa o dobę w tyle. 17.11.2026 8:09 `dnf upgrade --refresh` dostał
# metadane „updates” z 16.11 1:49, choć 17.11 1:21 były już nowsze (jądro 7.3.4, 3 poprawki
# bezpieczeństwa): dnf uczciwie uznał „nic do zrobienia”, a krok 4 z cache użytkownika pokazał
# czekające poprawki. Metalink przyjmuje też poprzednie wydania repomd.xml, więc dnf nie odróżni
# zaległego serwera. Pierwszy hash sha256 w metalinku to bieżące wydanie Fedory: inna suma
# pobranego repomd.xml znaczy nieaktualny serwer, więc czyścimy metadane i pobieramy jeszcze raz.
# Sam wiek rewizji nie wystarcza, bo Fedora czasem przez ponad dobę nic nie wydaje (29.11.2026).
# Metalink podaje zwykle ten sam zaległy serwer (21.12.2026 trzy razy z rzędu), więc trzecia próba
# idzie do serwera głównego Fedory, a DNF_ZRODLO trzyma to źródło dla dnf upgrade w kroku 1,
# bo inne źródło to inny katalog cache.
DNF_OPCJE=(--setopt=optional_metadata_types=comps,updateinfo,filelists)
swieze_metadane_dnf() {
    local proba katalog wzorzec
    for proba in 1 2 3; do
        [ "$proba" -eq 3 ] && DNF_ZRODLO=(--setopt=updates.metalink= "--setopt=updates.baseurl=https://dl.fedoraproject.org/pub/fedora/linux/updates/$(rpm -E %fedora)/Everything/$(uname -m)/")
        sudo dnf makecache --refresh -q "${DNF_OPCJE[@]}" "${DNF_ZRODLO[@]}" >/dev/null 2>&1
        wzorzec=$(curl -fsS --max-time 20 "https://mirrors.fedoraproject.org/metalink?repo=updates-released-f$(rpm -E %fedora)&arch=$(uname -m)" |
            sed -n 's/.*<hash type="sha256">\([0-9a-f]*\)<.*/\1/p' | head -1)
        [ -n "$wzorzec" ] || { blad "$(t 'the Fedora metalink does not respond, metadata freshness not checked')"; return 0; }
        katalog=$(ls -td /var/cache/libdnf5/updates-[0-9a-f]*/ | head -1)
        if [ "$(sha256sum <"${katalog}repodata/repomd.xml" | cut -d' ' -f1)" = "$wzorzec" ]; then
            [ "$proba" -eq 2 ] && pozycja "✓" "$(t 'Fedora metadata')" "$(t 'current on attempt %s' "$proba")"
            [ "$proba" -eq 3 ] && pozycja "✓" "$(t 'Fedora metadata')" "$(t 'current from the Fedora main server, the mirror was behind')"
            return 0
        fi
        # Tylko updates: `dnf clean metadata` kasuje też resztę repozytoriów, a ich ponowne pobranie trwało
        # 49 s (26.12.2026). Pobrane pakiety zostają.
        sudo find /var/cache/libdnf5 -mindepth 2 -path '/var/cache/libdnf5/updates-*' ! -path '*/packages*' -delete >/dev/null 2>&1
    done
    blad "$(t 'updates repository metadata older than the current Fedora release after 3 attempts; updates may be incomplete')"
}

# Bez sieci albo przy awarii Flathuba remote-ls kończy się błędem, a pusty wynik dawał „bez zmian”.
# Ten sam błąd daje każde zepsute zdalne repo (06.12.2026 lokalne debug-origin po buildzie Nuntio),
# więc błąd podaje przyczynę od flatpaka. Chwilowe awarie (07.12.2026 rejestr Fedory) mijają po kilku
# sekundach, więc błąd zostaje dopiero po trzech próbach.
aktualizuj_flatpaki() {
    local flatpaki przyczyna start=$EPOCHREALTIME plik proba kod ref przed nowe n
    command -v flatpak >/dev/null || return 0
    if [ "${PLAN:-0}" -eq 1 ]; then pokaz "-- flatpak remote-ls --updates"; else pokaz "-- flatpak update"; fi
    plik=$(mktemp -t sweep-flatpak.XXXXXX)
    for proba in 1 2 3; do
        [ "$proba" -gt 1 ] && sleep 10
        flatpaki=$(flatpak remote-ls --updates --columns=ref 2>"$plik"); kod=$?
        [ "$kod" -eq 0 ] && break
    done
    if [ "$kod" -ne 0 ]; then
        przyczyna=$(grep . "$plik" | tail -1 | sed 's/^[^ :]*: //')
        blad "flatpak remote-ls --updates: ${przyczyna:-$(t '(no network or Flathub does not respond)')}"
        SYSTEM_OPIS="$SYSTEM_OPIS, $(t 'flatpak not checked')"
    elif [ -n "$flatpaki" ] && [ "${PLAN:-0}" -eq 1 ]; then
        while read -r ref; do pozycja "↑" "${ref%%/*}" flatpak; done <<<"$flatpaki"
        SYSTEM_OPIS="$SYSTEM_OPIS, flatpak: $(tn "$(grep -c . <<<"$flatpaki")" '%d to update' '%d to update' "$(grep -c . <<<"$flatpaki")")"
    elif [ -n "$flatpaki" ]; then
        # Update doinstalowuje powiązane rozszerzenia (GL, kodeki), których remote-ls nie wymienia,
        # a pobranie ich potrafi zająć minuty, więc podsumowanie i log liczą je osobno.
        przed=$(flatpak list --columns=ref | sort)
        flatpak update -y || blad "flatpak update"
        nowe=$(comm -13 <(echo "$przed") <(flatpak list --columns=ref | sort))
        # Wynik flatpaka widać tylko na ekranie, więc log dostaje listę, jak przy dnf.
        { echo "-- flatpak update"; sed 's/^/   /' <<<"$flatpaki"; [ -z "$nowe" ] || sed 's/^/   + /' <<<"$nowe"; } | tylko_do_logu
        n=$(grep -c . <<<"$flatpaki")
        SYSTEM_OPIS="$SYSTEM_OPIS, flatpak: $(tn "$n" '%d update' '%d updates' "$n")"
        n=$(grep -c . <<<"$nowe")
        [ "$n" -eq 0 ] || SYSTEM_OPIS="$SYSTEM_OPIS, $(tn "$n" '%d new install' '%d new installs' "$n")"
    else
        echo "   $(t 'No updates.')"
        SYSTEM_OPIS="$SYSTEM_OPIS, $(t 'flatpak unchanged')"
    fi
    rm -f "$plik"
    odmierz flatpak "$start"
}

aktualizuj_firmware() {
    local start=$EPOCHREALTIME kod_fwupd=0 aktualizacje nazwa obecna nowa
    command -v fwupdmgr >/dev/null || return 0
    # Bez --force fwupd odświeża metadane tylko wtedy, gdy są starsze niż doba.
    if [ "${PLAN:-0}" -eq 1 ]; then pokaz "-- fwupdmgr get-updates"; else pokaz "-- fwupdmgr update"; fi
    fwupdmgr refresh >/dev/null 2>&1
    # Kod 2 = brak aktualizacji. Wcześniej `|| true` połykało także prawdziwe błędy.
    if [ "${PLAN:-0}" -eq 1 ]; then
        # Tekstowy wynik wymienia wszystkie urządzenia; z JSON-a plan bierze tylko te z aktualizacją.
        aktualizacje=$(fwupdmgr get-updates --json --no-unreported-check </dev/null) || kod_fwupd=$?
        if [ "$kod_fwupd" -eq 0 ]; then
            while IFS=$'\t' read -r nazwa obecna nowa; do
                pozycja "↑" "$nazwa" "$obecna → $nowa"
            done < <(python3 -c 'import json, sys
for d in json.load(sys.stdin).get("Devices", []):
    print(d["Name"], d.get("Version", "?"), d["Releases"][0]["Version"], sep="\t")' <<<"$aktualizacje")
            grep -q '"Releases"' <<<"$aktualizacje" || echo "   $(t 'No updates.')"
        fi
    else
        fwupdmgr update --no-reboot-check "${TAK[@]}" || kod_fwupd=$?
    fi
    case $kod_fwupd in
        0|2) ;;
        *) blad "fwupdmgr $(t '(code %s; the same after refusing the installation)' "$kod_fwupd")" ;;
    esac
    odmierz fwupd "$start"
}

# plan_dnf: sweep --plan pokazuje transakcję z `dnf upgrade --assumeno`, które ją przerywa kodem 1,
# a liczbę pakietów daje check-upgrade (kod 100) z metadanych roota, bo tekst dnf jest w języku
# interfejsu, a dnf użytkownika ma własny, starszy cache.
plan_dnf() {
    local lista kod ile
    sudo dnf upgrade --assumeno "${DNF_OPCJE[@]}" "${DNF_ZRODLO[@]}"
    lista=$(sudo dnf -q -C check-upgrade "${DNF_OPCJE[@]}" "${DNF_ZRODLO[@]}" 2>>"$LOG"); kod=$?
    case $kod in
        100) ile=$(awk 'NF >= 3' <<<"$lista" | grep -c .)
             SYSTEM_OPIS="dnf: $(tn "$ile" '%d package to upgrade' '%d packages to upgrade' "$ile")" ;;
        0)   SYSTEM_OPIS="$(t 'dnf unchanged')" ;;
        *)   blad "dnf check-upgrade $(t '(code %s)' "$kod")"; SYSTEM_OPIS="$(t 'dnf not checked')" ;;
    esac
}

ma_snappera() { sudo snapper -c root get-config >/dev/null 2>&1; }

# Krok 1. Para migawek pre/post obejmuje cały przebieg: `sudo snapper status PRE..POST` pokazuje,
# co się zmieniło. Algorytm number podpina migawki pod NUMBER_LIMIT, inaczej zostają na zawsze.
ZASILANIE=/sys/class/power_supply
# bateria_ponizej_minimum: bez zasilacza i z baterią poniżej BATERIA_MIN; poziom baterii w BATERIA.
bateria_ponizej_minimum() {
    local zasilacz
    zasilacz=$(cat "$ZASILANIE/AC/online" 2>/dev/null)
    BATERIA=$(cat "$ZASILANIE/BAT0/capacity" 2>/dev/null)
    [ "$zasilacz" = 0 ] && [ "${BATERIA:-100}" -lt "$BATERIA_MIN" ]
}
aktualizuj_system() {
    # Rozładowana bateria w środku transakcji dnf albo zapisu firmware zostawia system w połowie.
    if [ "${PLAN:-0}" -eq 0 ] && bateria_ponizej_minimum; then
        blad "$(t 'battery %s%% without a charger: steps 1 and 3 skipped, plug in the charger and run again' "$BATERIA")"
        wynik blad System "$(t 'skipped, battery %s%% without a charger' "$BATERIA")"
        BATERIA_STOP=1
        return 0
    fi
    # Bez snappera z konfiguracją root (domyślna Fedora Workstation) aktualizacje idą bez migawek,
    # a krok 4 zgłasza to jako uwagę. Gdy snapper jest, a migawka nie powstaje, przebieg staje.
    if [ "${PLAN:-0}" -eq 1 ]; then
        :
    elif ma_snappera; then
        MIGAWKA_PRE=$(sudo snapper -c root create -t pre -p --cleanup-algorithm number -d "sweep $(date '+%F %H:%M')") || {
            echo "$(t 'The snapshot was not created, stopping before dnf.')" >&2
            exit 1
        }
        pokaz "-- $(t 'pre snapshot no. %s' "$MIGAWKA_PRE")"
    else
        pokaz "-- $(t 'no snapshots: no snapper with a root configuration')"
    fi
    # 27.10.2026 krok trwał 8 min i log nie mówił, czy zwlekał dnf, flatpak czy fwupd.
    local przed po zmiany start CZASY=()
    start=$EPOCHREALTIME
    przed=$(ostatnia_transakcja_dnf)
    # filelists: needs-restarting w kroku 4 ich wymaga, a dnf5 domyślnie ich nie pobiera. Bez nich
    # `dnf -C needs-restarting` po każdej zmianie repo „updates” pobierał metadane od nowa
    # (08, 09 i 11.10.2026, do 19 s).
    if [ "${PLAN:-0}" -eq 1 ]; then pokaz "-- dnf upgrade --assumeno $(t '(dnf stops before the transaction)')"; else pokaz "-- dnf upgrade"; fi
    swieze_metadane_dnf
    # Bez --refresh: metadane są świeże z kroku wyżej, a ponowne odświeżenie mogło trafić na
    # spóźniony serwer jeszcze raz.
    if [ "${PLAN:-0}" -eq 1 ]; then
        plan_dnf
    elif [ "$OFFLINE" -eq 1 ]; then
        # --offline: dnf pobiera i zapisuje transakcję, a instaluje ją restart, bez podmiany
        # glibc, dbus i gnome-shell pod działającą sesją.
        if sudo_z_pytaniem dnf upgrade --offline "${DNF_OPCJE[@]}" "${DNF_ZRODLO[@]}" "${TAK[@]}"; then
            SYSTEM_OPIS="dnf: $(t 'prepared offline, a reboot will install it (sudo dnf offline reboot)')"
        else
            blad "dnf upgrade --offline $(t '(error or refusal, details in /var/log/dnf5.log)')"
            SYSTEM_OPIS="$(t 'dnf offline not prepared')"
        fi
    else
        sudo_z_pytaniem dnf upgrade "${DNF_OPCJE[@]}" "${DNF_ZRODLO[@]}" "${TAK[@]}" ||
            blad "dnf upgrade $(t '(error or refusal, details in /var/log/dnf5.log)')"
    fi
    odmierz dnf "$start"
    po=$(ostatnia_transakcja_dnf)
    if [ "$OFFLINE" -eq 1 ] || [ "${PLAN:-0}" -eq 1 ]; then
        :
    elif [ -n "$po" ] && [ "$po" != "$przed" ]; then
        zmiany=$(dnf history info "$po" 2>/dev/null |
            awk '$1 ~ /^(Install|Upgrade|Downgrade|Remove|Reinstall)$/ {print "   " $1, $2}')
        { echo "-- dnf: $(t 'transaction %s' "$po")"; echo "$zmiany"; } >>"$LOG"
        SYSTEM_OPIS="dnf: $(tn "$(grep -c . <<<"$zmiany")" '%d package' '%d packages' "$(grep -c . <<<"$zmiany")")"
    else
        SYSTEM_OPIS="$(t 'dnf unchanged')"
    fi
    aktualizuj_flatpaki
    wtyczki aktualizuj_wtyczke
    aktualizuj_firmware
    zapisz "-- $(t 'Step time: %s' "$(printf '%s, ' "${CZASY[@]}" | sed 's/, $//')")"
    wynik ok System "$SYSTEM_OPIS"
}

# Pakiety, które dnf zostawił po kroku 1. Konflikt zależności dnf zgłasza jednym wierszem
# „Skipping packages with conflicts” i kończy z kodem 0 (12.12.2026 logitune z prywatnym API Qt 6.11
# wstrzymał cały stos Qt 6.12). Przy --offline aktualizacje czekają na restart, więc to nie uwaga.
raport_dnf() {
    [ "${OFFLINE:-0}" -eq 1 ] && return 0
    local lista kod
    lista=$(dnf -C -q check-upgrade "${DNF_OPCJE[@]}" 2>>"$LOG"); kod=$?
    if [ "$kod" -eq 100 ]; then
        RECZNE=$((RECZNE + 1))
        lista=$(awk 'NF >= 3 {sub(/\.[^.]*$/, "", $1); print $1}' <<<"$lista" | sort -u)
        echo "$ZN_UWAGA dnf: $(t 'upgrades left after step 1: %s' "$(head -5 <<<"$lista" | paste -sd' ')$([ "$(grep -c . <<<"$lista")" -gt 5 ] && echo …)")"
        echo "   $(t 'conflict details: dnf upgrade --best --assumeno')"
    elif [ "$kod" -ne 0 ]; then
        echo "dnf: $(t 'upgrade check failed.')"
    else
        echo "dnf: $(t 'all packages upgraded.')"
    fi
}

# Aktualizacje, których skrypt nie robi sam: nowe wydanie Fedory, Python, Rust, Go spod /usr/local
# i wtyczki bez wtyczka_aktualizuj. Wtyczki z aktualizacją instaluje krok 1, tu tylko potwierdzenie.
raport_recznych() {
    local t plik
    RECZNE=0
    # Wyjście do pliku, bo licznik RECZNE musi zostać w tej powłoce. Bez zadań jedna linia,
    # a szczegóły do logu (29.11.2026 pięć linii „aktualne” co przebieg).
    plik=$(mktemp -t sweep-reczne.XXXXXX)
    exec 3>&1 >"$plik"
    t=$EPOCHREALTIME; raport_fedory; odmierz Fedora "$t"
    t=$EPOCHREALTIME; raport_dnf; odmierz dnf "$t"
    raport_pythona
    raport_rustup
    wtyczki powiadom_wtyczke
    t=$EPOCHREALTIME; powiadom_go; odmierz Go "$t"
    exec 1>&3 3>&-
    if [ "$RECZNE" -eq 0 ]; then
        echo "   $(t 'Nothing to do: %s up to date.' "$(grep -o '^[^:]*' "$plik" | paste -sd, | sed 's/,/, /g')")"
        sed 's/^/   /' "$plik" >>"$LOG"
    else
        sed 's/^/   /' "$plik"
    fi
    rm -f "$plik"
    [ "$(id -u)" -eq 0 ] && [ -d "$KATALOG_WTYCZEK" ] && echo "-- $(t 'plugins from %s skipped: root does not load code from ~' "${KATALOG_WTYCZEK/#$HOME/\~}")" >>"$LOG"
    if [ "$RECZNE" -gt 0 ]; then
        wynik uwaga "Do ręcznej" "$(tn "$RECZNE" '%d update, list in step 4' '%d updates, list in step 4' "$RECZNE")"
    fi
}
