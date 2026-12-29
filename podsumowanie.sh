# sweep: podsumowanie przebiegu z logo Fedory (fastfetch) albo czystym tekstem.
# Moduł wczytywany przez sweep; sam niczego nie uruchamia.
# shellcheck shell=bash

# Linie wyników w stałej kolejności, niezależnie od tego, który krok je zapisał.
KOLEJNOSC_WYNIKOW="System Poprawki Narzędzia Sprzątanie Higiena Kopia Bezpieczeństwo Restart Zdrowie Zależności Sieć Strony Do_ręcznej Nieużywane Propozycje Błędy"

# Moduły zapisują etykietę jako klucz z KOLEJNOSC_WYNIKOW, a ekran i log dostają ją w języku interfejsu.
etykieta() {
    case $1 in
        System) t System ;; Poprawki) t 'Security fixes' ;; Narzędzia) t Tools ;; Sprzątanie) t Cleanup ;;
        Higiena) t Hygiene ;; Kopia) t Backup ;; Bezpieczeństwo) t Security ;; Restart) t Restart ;;
        Zdrowie) t Health ;; Zależności) t Dependencies ;; Sieć) t Network ;; Strony) t Websites ;; "Do ręcznej") t Manual ;;
        Nieużywane) t Unused ;; Propozycje) t Suggestions ;; Błędy) t Errors ;; *) printf '%s' "$1" ;;
    esac
}

posortowane_wyniki() {
    local stan klucz reszta
    awk -F'\t' -v kolejnosc="$KOLEJNOSC_WYNIKOW" '
        BEGIN { n = split(kolejnosc, k, " "); for (i = 1; i <= n; i++) { gsub("_", " ", k[i]); poz[k[i]] = i } }
        { print (($2 in poz) ? poz[$2] : 99) "\t" $0 }' "$PODSUMOWANIE" | sort -n -s -k1,1 | cut -f2- |
        while IFS=$'\t' read -r stan klucz reszta; do printf '%s\t%s\t%s\n' "$stan" "$(etykieta "$klucz")" "$reszta"; done
}

# Obraz maszyny w pięciu liniach „etykieta<TAB>tekst”.
obraz_maszyny() {
    local wersja jadro gnome mesa cpu ram zajete uzyte calosc procent pasek bat siec pomiar pob wys png
    wersja=$(. /etc/os-release && echo "$VERSION_ID")
    jadro=$(uname -r | cut -d- -f1)
    gnome=$(gnome-shell --version 2>/dev/null | awk '{ print $3 }')
    mesa=$(rpm -q --qf '%{VERSION}' mesa-dri-drivers.x86_64 2>/dev/null)
    printf 'Fedora\t%s · %s %s%s%s\n' "$wersja" "$(t kernel)" "$jadro" "${gnome:+ · GNOME $gnome}" "${mesa:+ · Mesa $mesa}"

    cpu=$(lscpu | sed -n 's/^Model name: *//p' | sed -E 's/^(AMD|Intel\(R\) Core\(TM\)) //; s/ w\/ .*//; s/ with .*//')
    read -r ram zajete < <(free -b | awk '/^Mem:/ { print $2, $2 - $7 }')
    printf '%s\t%s · RAM %s / %s GB\n' "$(t Hardware)" "$cpu" "$(gb "$zajete" 1)" "$(gb "$ram" 0)"

    read -r uzyte calosc < <(df -B1 --output=used,size / | tail -1)
    procent=$((uzyte * 100 / calosc))
    pasek=$(awk -v p="$procent" 'BEGIN { z = int(p * 12 / 100 + 0.5); for (i = 0; i < 12; i++) printf (i < z ? "■" : "·") }')
    printf '%s\t%s  %s / %s GB (%d%%)\n' "$(t Disk)" "$pasek" "$(gb "$uzyte" 0)" "$(gb "$calosc" 0)" "$procent"

    bat=/sys/class/power_supply/BAT0
    if [ -d "$bat" ]; then
        printf '%s\t%s\n' "$(t Battery)" "$(awk -v c="$(cat $bat/capacity)" -v f="$(cat $bat/energy_full)" -v d="$(cat $bat/energy_full_design)" \
            -v n="$(cat $bat/cycle_count)" -v p="$(cat $bat/charge_control_end_threshold 2>/dev/null || echo 100)" -v s="$(cat $bat/status)" \
            -v przecinek="$PRZECINEK" -v laduje="$(t ', charging')" -v na_baterii="$(t ', on battery')" -v zdrowie="$(t health)" \
            -v cykle="$(tn "$(cat $bat/cycle_count)" '%d cycle' '%d cycles' "$(cat $bat/cycle_count)")" '
            BEGIN { z = sprintf("%.1f", f * 100 / d); sub(/\./, przecinek, z)
                    stan = (s == "Charging" ? laduje : (s == "Discharging" ? na_baterii : ""))
                    printf "%d%%%s · %s %s%% · %s%s", c, stan, zdrowie, z, cykle, (p < 100 ? " · limit " p "%" : "") }')"
    fi

    siec=$(nmcli -t -f NAME,TYPE,DEVICE connection show --active 2>/dev/null |
        while IFS=: read -r nazwa typ urz; do
            case $typ in
                *wireless*) echo "$nazwa, Wi-Fi"; break ;;
                *ethernet*)
                    if [ "$(basename "$(readlink "/sys/class/net/$urz/device/driver" 2>/dev/null)")" = ipheth ]; then
                        echo "$nazwa, $(t 'iPhone over USB')"
                    else
                        echo "$nazwa, $(t cable)"
                    fi
                    break ;;
            esac
        done)
    # Pomiar z tego przebiegu jasnym tekstem: wiersz ✓ Sieć jest szary i liczby w nim ginęły (04.12.2026).
    pomiar=$([ -f "$HISTORIA_SIECI" ] && tail -1 "$HISTORIA_SIECI" |
        awk -F';' -v od="$(date -d "-$SECONDS sec" '+%F %H:%M')" '$1 >= od && $7 ~ /^[0-9]+$/ { print $7, $8, $4 }')
    [ -n "$pomiar" ] && read -r pob wys png <<<"$pomiar" && siec="$siec · ↓ $pob ↑ $wys Mb/s · ping $(liczba "$png") ms"
    printf '%s\t%s\n' "$(t Network)" "${siec:-$(t 'no connection')}"
}

# Tekstowa wersja wyników: log, przekierowanie i terminal bez fastfetch. Kolumna ma 12 znaków,
# a dłuższa etykieta („Bezpieczeństwo”, „Security fixes”) poszerza ją dla wszystkich wierszy.
wyniki_tekstem() {
    local stan etykieta tekst znak wyniki szer=12
    wyniki=$(posortowane_wyniki)
    # ${#etykieta} liczy znaki tylko w locale UTF-8; przy LANG=C „Bezpieczeństwo” miałoby 15.
    local LC_ALL=C.UTF-8
    while IFS=$'\t' read -r _ etykieta _; do [ ${#etykieta} -lt "$szer" ] || szer=$((${#etykieta} + 1)); done <<<"$wyniki"
    while IFS=$'\t' read -r stan etykieta tekst _; do
        case $stan in ok) znak="✓" ;; uwaga) znak="!" ;; blad) znak="✗" ;; *) znak="·" ;; esac
        # printf liczy bajty, więc „Narzędzia” i „Sieć” wypadały o kolumnę w lewo.
        printf '%s %s%*s %s\n' "$znak" "$etykieta" $((szer - ${#etykieta})) '' "$tekst"
    done <<<"$wyniki"
}

# trend_przebiegow: czas 7 poprzednich pełnych przebiegów z logów i bieżącego jako mini-wykres.
trend_przebiegow() {
    local czasy
    czasy=$(ls -1t "$KATALOG_LOGOW"/*.log 2>/dev/null | head -30 | xargs -r -d '\n' grep -h "^$(t 'Run:').*$(t 'full run')" 2>/dev/null |
        sed -nE 's/.* ([0-9]+) min ([0-9]+) s .*/\1 \2/p' | awk '{ print $1 * 60 + $2 }' | head -7 | tac | paste -sd' ')
    [ "$(wc -w <<<"$czasy")" -ge 3 ] && wykres "$czasy $SECONDS"
}

# panel_uwag: nad podsumowaniem tylko to, co wymaga reakcji, z pełną treścią albo poradą; bez uwag
# jedna linia. 29.11.2026 jedyna uwaga (wolne łącze) ginęła wśród 10 linii ✓.
panel_uwag() {
    local stan etykieta tekst porada znak kolor tresc ile=0 wciecie=17 wiersze bledy blad
    bledy=$(t Errors) blad=$(t Error)
    # zawin PREFIKS KOLOR TEKST: pierwsza linia za prefiksem (17 kolumn), dalsze pod kolumną treści.
    zawin() {
        local l pierwsza=1
        while IFS= read -r l; do
            if [ "$pierwsza" -eq 1 ]; then printf '%s%s%s%s\n' "$1" "$2" "$l" "$ZWYKLY"; pierwsza=0
            else printf '%*s%s%s%s\n' "$wciecie" '' "$2" "$l" "$ZWYKLY"; fi
        done < <(fold -s -w $((SZEROKOSC - wciecie)) <<<"$3")
    }
    wiersze=$(
        while IFS=$'\t' read -r stan etykieta tekst porada _; do
            case $stan in uwaga) znak="!" kolor=$ZOLTY ;; blad) znak="✗" kolor=$CZERWONY ;; *) continue ;; esac
            [ "$etykieta" = "$bledy" ] && continue
            # Pełna treść uwagi mówi więcej niż skrót z podsumowania, więc ma pierwszeństwo.
            zawin "$kolor $znak$ZWYKLY  $etykieta$(printf '%*s' $((13 - ${#etykieta})) '')" "" "${porada:-$tekst}"
        done < <(posortowane_wyniki)
        for tresc in "${BLEDY[@]}"; do zawin "$CZERWONY ✗$ZWYKLY  $blad$(printf '%*s' $((13 - ${#blad})) '')" "" "$tresc"; done)
    ile=$(( $(grep -c '[!✗]' <<<"$(grep -v '^ \{17\}' <<<"$wiersze")") ))
    if [ -z "$wiersze" ]; then
        printf '%s ✓  %s%s\n' "$ZIELONY" "$(t 'Nothing needs attention')" "$ZWYKLY"
        return 0
    fi
    tresc=$(t 'Needs attention')
    printf '%s━━ %s%s%s %s %s ━━%s\n' "$ZOLTY" "$GRUBO" "$tresc" "$ZOLTY" "$(powtorz ━ $((SZEROKOSC - 8 - ${#tresc} - ${#ile})))" "$ile" "$ZWYKLY"
    printf '%s\n' "$wiersze"
    printf '%s%s%s\n' "$ZOLTY" "$(powtorz ━ "$SZEROKOSC")" "$ZWYKLY"
}

# naglowek_przebiegu: „20.10.2026 08:45 · 1 min 43 s · pełny przebieg”
naglowek_przebiegu() {
    local tryb trend
    if [ "$TYLKO_SIEC" -eq 1 ]; then tryb=$(t 'network only')
    elif [ "${PLAN:-0}" -eq 1 ]; then tryb=$(t 'plan')
    elif [ "$TYLKO_STAN" -eq 1 ]; then tryb=$(t 'status only')
    else tryb=$(t 'full run'); trend=$(trend_przebiegow); fi
    echo "$(data "$(t '%%F %%H:%%M')") · $((SECONDS / 60)) min $((SECONDS % 60)) s${trend:+ $trend} · $tryb"
}

# Logo z lewej, z prawej wyniki przebiegu i obraz maszyny w jednej siatce z kolumną 14 znaków.
podsumowanie_fastfetch() {
    local konfig
    konfig=$(mktemp -t sweep-fastfetch.XXXXXX.jsonc)
    WYNIKI="$(posortowane_wyniki)" MASZYNA="$(obraz_maszyny)" KATALOG_LOGO="${BASH_SOURCE[0]%/*}" \
        KOLUMNY=$(tput cols 2>/dev/null || echo 80) \
        python3 -I - "$konfig" "$(naglowek_przebiegu)" <<'PY'
import json, os, re, sys, textwrap
konfig, naglowek = sys.argv[1], sys.argv[2]
wyniki = [l.split("\t")[:3] for l in os.environ["WYNIKI"].splitlines() if l.count("\t") >= 2]
maszyna = [l.split("\t", 1) for l in os.environ["MASZYNA"].splitlines() if "\t" in l]
czysc = lambda s: s.replace("{", "(").replace("}", ")")
# Kolumna ma 12 znaków, a dłuższa etykieta poszerza ją razem z kolumną obrazu maszyny.
szer = max([12] + [len(e) + 1 for _, e, _ in wyniki])
znaki = {"ok": ("32", "✓"), "uwaga": ("33", "!"), "blad": ("31", "✗"), "info": ("90", "·")}
# Logo Sweep (ikona Monolit) w znakach ósemkowych: strzałka kolorem tekstu terminala, ptaszek niebieski.
# Generator: narzedzia/logo-gen.py z warstwami narzedzia/logo-*.svg. Bez pliku wbudowane logo Fedory.
logo = os.path.join(os.environ["KATALOG_LOGO"], "sweep-logo.txt")
zrodlo, wiersze_logo, szer_logo = {"type": "builtin", "source": "Fedora"}, 18, 38
if os.path.exists(logo):
    linie = re.sub(r"\x1b\[\d*m", "", open(logo, encoding="utf-8").read()).splitlines()
    zrodlo, wiersze_logo, szer_logo = {"type": "file-raw", "source": logo}, len(linie), max(map(len, linie))
LEWY, PRAWY = 2, 4
# fastfetch nie zawija: 29.12.2026 wiersz dłuższy niż okno wszedł na logo. Treść zawija się więc tutaj,
# pod swoją kolumną, a gdy obok logo zostaje na nią mniej niż 40 znaków, logo znika.
kolumny = int(os.environ["KOLUMNY"])
miejsce = kolumny - LEWY - szer_logo - PRAWY - (szer + 2)
if miejsce < 40:
    zrodlo, miejsce = {"type": "none"}, max(20, kolumny - (szer + 2))
miejsce = min(miejsce, 90)
moduly, najdluzszy = [], 0


def wiersz(poczatek, kolor, tekst):
    """Dodaje wiersz siatki; za długą treść dzieli najpierw na częściach po średniku."""
    global najdluzszy
    czesci = [tekst] if len(tekst) <= miejsce else tekst.split("; ")
    for linia in [l for c in czesci for l in textwrap.wrap(c, miejsce, break_on_hyphens=False)] or [""]:
        moduly.append({"type": "custom", "format": poczatek + czysc(linia) + "{#}"})
        poczatek = " " * (szer + 2) + kolor
        najdluzszy = max(najdluzszy, szer + 2 + len(linia))


wiersz("{#1;34}" + "  Sweep".ljust(szer + 2) + "{#}", "", naglowek)
for stan, etykieta, tekst in wyniki:
    kolor, znak = znaki.get(stan, znaki["info"])
    # Kolor tylko dla stanu: wiersze ✓ i · szare, uwagi i błędy zwykłym, jasnym tekstem.
    tlo = "{#90}" if stan in ("ok", "info") else ""
    wiersz("{#" + kolor + "}" + znak + "{#} " + tlo + czysc(etykieta).ljust(szer), tlo, tekst)
ile_wynikow = len(moduly)
for etykieta, tekst in maszyna:
    wiersz("{#34}" + ("  " + etykieta).ljust(szer + 2) + "{#}", "", tekst)
kreska = {"type": "custom", "format": "{#90}" + "─" * najdluzszy}
moduly = ["title", kreska, *moduly[:ile_wynikow], kreska, *moduly[ile_wynikow:],
          kreska, {"type": "colors", "symbol": "circle", "paddingLeft": 0}]
wysokosc = len(moduly) + 1
# Logo wyśrodkowane względem kolumny wyników.
json.dump({"logo": {**zrodlo,
                    "padding": {"top": max(0, (wysokosc - wiersze_logo) // 2), "left": LEWY, "right": PRAWY}},
           "display": {"color": {"title": "blue"}},
           "modules": moduly}, open(konfig, "w"), ensure_ascii=False, indent=1)
PY
    fastfetch -c "$konfig"
    rm -f -- "$konfig"
}

# uwagi_przebiegu: pozycje panelu uwag jako „etykieta<TAB>treść<TAB>polecenie naprawy”; błąd
# przebiegu naprawia ponowny przebieg.
# Tabulator i nowa linia w treści (np. stderr narzędzia) przesunęłyby kolumny, więc stają się spacją.
# Rodzaje, które Michał kazał ignorować w oknie spraw, pomija dymek i okno; panel w terminalu je pokazuje.
uwagi_przebiegu() {
    local tresc etykieta polecenie
    {
        posortowane_wyniki | awk -F'\t' -v bledy="$(t Errors)" -v OFS='\t' '($1 == "uwaga" || $1 == "blad") && $2 != bledy { print $2, ($4 != "" ? $4 : $3), $5 }'
        for tresc in "${BLEDY[@]}"; do printf '%s\t%s\tsweep\n' "$(t Error)" "${tresc//[$'\t\n']/ }"; done
    } | while IFS=$'\t' read -r etykieta tresc polecenie; do
        [ -f "$PLIK_IGNOROWANYCH" ] && grep -qxF -- "$(rodzaj_uwagi "$etykieta" "$tresc")" "$PLIK_IGNOROWANYCH" && continue
        printf '%s\t%s\t%s\n' "$etykieta" "$tresc" "$polecenie"
    done
}

# rodzaj_uwagi ETYKIETA TREŚĆ: rodzaj sprawy do listy ignorowanych; liczby jako #, więc „router 48 ms”
# i „router 52 ms” to ten sam rodzaj.
PLIK_IGNOROWANYCH="${XDG_CONFIG_HOME:-$HOME/.config}/cyrber-sweep/ignorowane"
rodzaj_uwagi() { printf '%s\t%s\n' "$1" "$(sed 's/[0-9]\+/#/g' <<<"$2")"; }

# Napraw uruchamia tylko te polecenia; uwagi.tsv leży w ~ i nie może przemycić innego polecenia.
POLECENIA_NAPRAWY=("systemctl reboot" "sudo dnf upgrade --security" "sweep" "sweep --all"
    "systemctl --user start backup-restic.service" "systemctl --user enable --now backup-restic.timer")
# dozwolona_naprawa POLECENIE: polecenie z listy albo restart usług systemowych o poprawnych nazwach.
dozwolona_naprawa() {
    printf '%s\n' "${POLECENIA_NAPRAWY[@]}" | grep -qxF -- "$1" ||
        LC_ALL=C grep -qxE 'sudo systemctl try-restart( [A-Za-z0-9@_.:-]+\.service)+' <<<"$1"
}

# zapisz_uwagi: uwagi tego przebiegu dla okna uwag (sweep --report), także pusty plik, gdy ich nie ma.
# Analiza AI poprzedniego przebiegu ma inne numery spraw, więc znika razem z jego listą.
zapisz_uwagi() {
    uwagi_przebiegu | do_pliku_wlasciciela "$KATALOG_LOGOW/uwagi.tsv"
    jako_wlasciciel rm -f -- "$KATALOG_LOGOW/uwagi-ai.tsv"
}

# powiadom: dymek z ikoną Sweep, gdy coś wymaga uwagi; przebieg trwa półtorej minuty
# i okno terminala bywa wtedy schowane. Bez uwag nic nie wysyła. Treść to pierwsza pozycja panelu
# uwag, liczba jest liczbą jego pozycji, a kliknięcie otwiera okno uwag (sweep --report).
# Dymek czeka na kliknięcie w osobnej usłudze menedżera użytkownika (systemd-run --user), bo zamknięcie
# okna terminala zabija wszystkie procesy jego jednostki, a przebieg kończy się od razu. Zakres (--scope)
# nie wystarcza przy usłudze timera: proces zostaje w jej cgroup i ginie razem z nią.
# systemd-run wraca po założeniu jednostki, więc działa na pierwszym planie: w tle ginął z usługą timera.
powiadom() {
    local pozycje ile pierwsza
    pozycje=$(uwagi_przebiegu | awk -F'\t' '{ print $1 ": " $2 }')
    ile=$(grep -c . <<<"$pozycje")
    [ "$ile" -gt 0 ] && command -v notify-send >/dev/null || return 0
    pierwsza=$(head -1 <<<"$pozycje")
    [ "$ile" -gt 1 ] && pierwsza+=" $(tn $((ile - 1)) 'and %d more' 'and %d more' $((ile - 1)))"
    DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/$UID_WLASCICIELA/bus" XDG_RUNTIME_DIR="/run/user/$UID_WLASCICIELA" \
        jako_wlasciciel systemd-run --user --quiet --collect -- bash -c '
            case $(notify-send -a Sweep -i cyrber-sweep -h string:desktop-entry:cyrber-sweep \
                    -A default="$1" -A raport="$1" "$2" "$3") in
                default|raport) "$4" --report >/dev/null ;;
            esac' _ "$(t 'Show report')" "$(tn "$ile" '%d item needs attention' '%d items need attention' "$ile")" \
            "$pierwsza" "$MODULY/sweep"
}

# w_terminalu POLECENIE: uruchamia POLECENIE w nowym oknie Ptyxisa, które czeka na Enter po końcu.
w_terminalu() {
    local skrypt="$1; echo; read -rp '$(t 'Enter closes the window')' _"
    # Apostrofy, nie printf %q: Ptyxis rozbiera -x przez g_shell_parse_argv, które nie zna $'...'.
    ptyxis -x "bash -c '${skrypt//\'/\'\\\'\'}'"
}

# napraw_w_terminalu POLECENIE [OSTRZEŻENIE]: jak w_terminalu, ale najpierw pokazuje polecenie
# (i ostrzeżenie) i czeka na Enter, bo Napraw może znaczyć restart komputera.
# Polecenie (także od AI) wchodzi do skryptu tylko jako napis w apostrofach, więc apostrof w nim
# nie wykona niczego przed Enterem, a terminal pokazuje dokładnie to, co uruchomi eval.
napraw_w_terminalu() {
    local p="'${1//\'/\'\\\'\'}'"
    w_terminalu "${2:+echo '$2'; }printf '%s %s\\n' '$(t 'Command:')' $p; read -rp '$(t 'Enter runs it, closing the window cancels: ')' _ && eval $p"
}

# pokaz_raport: sweep --report; na pulpicie okno uwag ostatniego przebiegu, w terminalu jego
# podsumowanie. Root odmawia, bo pliki w ~ mógłby podmienić użytkownik, a okno uruchamia polecenia.
pokaz_raport() {
    local ostatni od
    if [ "$(id -u)" -eq 0 ]; then
        echo "sweep: $(t 'root does not open the report; run sweep --report from your own account')" >&2; return 1
    fi
    # shellcheck disable=SC2012
    ostatni=$(ls -1t "$KATALOG_LOGOW"/*.log 2>/dev/null | head -1)
    [ -n "$ostatni" ] || { echo "sweep: $(t 'no run log yet in %s' "$KATALOG_LOGOW")" >&2; return 1; }
    if [ -n "${WAYLAND_DISPLAY:-}${DISPLAY:-}" ] && command -v zenity >/dev/null && [ -f "$KATALOG_LOGOW/uwagi.tsv" ]; then
        okno_uwag "$KATALOG_LOGOW/uwagi.tsv" "$ostatni"; return 0
    fi
    od=$(grep -n '^━━ ' "$ostatni" | tail -1 | cut -d: -f1)
    if [ -t 1 ]; then less -R "+${od:-1}g" "$ostatni"; return 0; fi
    tail -n "+${od:-1}" "$ostatni"
}

# ignoruj_z_okna PLIK_UWAG: zenity nie podaje zaznaczenia przy dodatkowym przycisku, więc drugie okno
# pyta, które sprawy ukryć; ich rodzaje trafiają do listy ignorowanych z datą.
ignoruj_z_okna() {
    local wybrane nr etykieta tresc _p kolumny=() n=0
    while IFS=$'\t' read -r etykieta tresc _p; do
        n=$((n + 1)); kolumny+=(FALSE "$n" "$etykieta" "$tresc")
    done <"$1"
    wybrane=$(zenity --list --checklist --title Sweep --width 900 --height 400 --text "$(t 'Which items should no longer be reported?')" \
        --column "" --column nr --column "$(t Item)" --column "$(t Details)" --hide-column 2 --print-column 2 --separator ' ' "${kolumny[@]}")
    [ -n "$wybrane" ] || return 0
    mkdir -p "$(dirname "$PLIK_IGNOROWANYCH")"
    {
        echo "# $(date +%d.%m.%Y): $(t 'from the Sweep window')"
        for nr in $wybrane; do
            IFS=$'\t' read -r etykieta tresc _p < <(sed -n "${nr}p" "$1")
            rodzaj_uwagi "$etykieta" "$tresc"
        done
    } >>"$PLIK_IGNOROWANYCH"
    zenity --info --title Sweep --text "$(t 'Hidden. To report them again, delete their lines from %s' "$PLIK_IGNOROWANYCH")"
}

# okno_uwag PLIK_UWAG LOG: lista spraw z ostatniego przebiegu w oknie zenity. Napraw uruchamia
# polecenie sprawy w terminalu (sudo zapyta tam o hasło), a sprawa bez polecenia pokazuje poradę;
# Szczegóły otwierają log od podsumowania.
okno_uwag() {
    local plik=$1 log=$2 wybor nr etykieta tresc polecenie od ai kolumny=()
    while IFS=$'\t' read -r etykieta tresc polecenie; do
        nr=$((${#kolumny[@]} / 6 + 1)) ai=$(polecenie_ai $((${#kolumny[@]} / 6 + 1)))
        kolumny+=("$([ "$nr" = 1 ] && echo TRUE || echo FALSE)" "$nr" "$etykieta" "$tresc" "$(opis_ai "$nr")"
            "${polecenie:-${ai:+AI: $ai}}")
        [ -n "${kolumny[-1]}" ] || kolumny[-1]=$(t 'no ready command')
    done <"$plik"
    if [ ${#kolumny[@]} -eq 0 ]; then
        zenity --info --title Sweep --text "$(t 'Nothing needs attention')"; return 0
    fi
    wybor=$(zenity --list --radiolist --title Sweep --width 900 --height 400 \
        --text "$(tn $((${#kolumny[@]} / 6)) '%d item needs attention' '%d items need attention' $((${#kolumny[@]} / 6)))" \
        --column "" --column nr --column "$(t Item)" --column "$(t Details)" --column AI --column "$(t Fix)" \
        --hide-column 2 --print-column 2 --ok-label "$(t Fix)" --extra-button "$(t Details)" \
        --extra-button "$(t 'Ignore this kind')" --cancel-label "$(t Close)" "${kolumny[@]}")
    if [ "$wybor" = "$(t 'Ignore this kind')" ]; then
        ignoruj_z_okna "$plik"; return 0
    fi
    if [ "$wybor" = "$(t Details)" ]; then
        od=$(grep -n '^━━ ' "$log" | tail -1 | cut -d: -f1)
        w_terminalu "less -R +${od:-1}g $(printf '%q' "$log")"
        return 0
    fi
    [ -n "$wybor" ] || return 0
    IFS=$'\t' read -r etykieta tresc polecenie < <(sed -n "${wybor}p" "$plik")
    ai=$(polecenie_ai "$wybor")
    if [ -n "$polecenie" ] && dozwolona_naprawa "$polecenie"; then
        napraw_w_terminalu "$polecenie"
    elif [ -n "$ai" ]; then
        napraw_w_terminalu "$ai" "$(t 'Command proposed by AI, check it before pressing Enter')"
    else
        zenity --info --title Sweep --text "$etykieta: $tresc"
    fi
}

pokaz_podsumowanie() {
    [ ${#BLEDY[@]} -gt 0 ] && wynik blad Błędy "$(tn ${#BLEDY[@]} '%d error, list in the panel above' '%d errors, list in the panel above' ${#BLEDY[@]})"
    { echo "$(t 'Run:') $(naglowek_przebiegu)"; wyniki_tekstem; [ ${#BLEDY[@]} -gt 0 ] && printf '   %s\n' "${BLEDY[@]}"; } >>"$LOG"
    echo
    panel_uwag
    echo
    if [ -t 1 ] && [ -z "${NO_COLOR:-}" ] && command -v fastfetch >/dev/null; then
        podsumowanie_fastfetch
        echo
    else
        echo "$(t 'Run:') $(naglowek_przebiegu)"
        wyniki_tekstem
    fi
    [ -n "${MIGAWKA_POST:-}" ] && printf '%s%s%s\n' "$SZARY" "$(t 'File changes: sudo snapper -c root status %s..%s' "$MIGAWKA_PRE" "$MIGAWKA_POST")" "$ZWYKLY"
    printf '%sLog: %s%s\n' "$SZARY" "${LOG_CEL:-$LOG}" "$ZWYKLY"
    # Plan niczego nie naprawia, więc okno spraw i dymek zostają przy ostatnim prawdziwym przebiegu.
    [ "${PLAN:-0}" -eq 1 ] && return 0
    zapisz_uwagi
    analiza_ai
    powiadom
}
