# sweep: higiena (krok 3) i kwarantanna.
# Moduł wczytywany przez sweep; sam niczego nie uruchamia.
# shellcheck shell=bash
#
# Zasada: co długo nieużywane i nic od tego nie zależy, to wylatuje.
# „Nic nie zależy” sprawdzamy dla każdej kategorii osobno: program, który pisał dane, nie istnieje;
# link prowadzi donikąd; cache odtworzy się sam. „Długo nieużywane” liczymy po czasie modyfikacji,
# bo / i /home są zamontowane z noatime (na btrfs ze snapperem to celowe) i czasu odczytu nie ma.
#
# Dane idą do kwarantanny, nie do kosza: ~/.local/share/cyrber-sweep/kwarantanna/RRRR-MM-DD/ŚCIEŻKA.
# Po KWARANTANNA_DNI dni kolejny przebieg kasuje je na dobre. Przywrócenie: sweep --przywroc.
# Cache też idzie do kwarantanny, bo w ~/.cache trzymają stan także projekty (ich nazwy: WYJATKI_HIGIENY).
# Wiszące linki kasujemy od razu, bo nie ma czego przywracać.

KWARANTANNA_DNI=30
KWARANTANNA="${KWARANTANNA:-$HOME/.local/share/cyrber-sweep/kwarantanna}"
# Nazwy, których higiena nigdy nie rusza sama, nawet gdy wyglądają na pozostałość: klucze, hasła,
# kopie i dane, których utrata boli bardziej niż zajęte miejsce.
CHRONIONE='secret|sekret|key|klucz|pass|hasł|gpg|ssh|wallet|token|cert|cred|backup|kopi|keyring|vault|\.git$'

# do_kwarantanny ŚCIEŻKA POWÓD: przenosi plik albo katalog spod ~ z zachowaniem ścieżki i zapisuje
# go w spisie. Ten sam system plików, więc mv trwa chwilę niezależnie od rozmiaru.
do_kwarantanny() {
    local zrodlo=$1 powod=$2 wzgledna cel rozmiar
    case $zrodlo in "$HOME"/*) ;; *) return 1 ;; esac
    wzgledna=${zrodlo#"$HOME"/}
    cel="$KWARANTANNA/$(date +%F)/$wzgledna"
    rozmiar=$(du -sb "$zrodlo" 2>/dev/null | cut -f1)
    if [ "${PLAN:-0}" -eq 1 ]; then
        PLAN_BAJTY=$((PLAN_BAJTY + ${rozmiar:-0}))
    else
        mkdir -p "$(dirname "$cel")" && mv -- "$zrodlo" "$cel" || return 1
        printf '%s\t%s\t%s\t%s\n' "$(date +%F)" "$wzgledna" "${rozmiar:-0}" "$powod" >>"$KWARANTANNA/spis.tsv"
    fi
    HIGIENA_BAJTY=$((HIGIENA_BAJTY + ${rozmiar:-0}))
    HIGIENA_KWARANTANNA=$((HIGIENA_KWARANTANNA + 1))
    pozycja "↷" "~/$wzgledna" "$(czytelnie "${rozmiar:-0}") · $powod"
}

# swieze KATALOG: czy cokolwiek w środku zmieniło się w ciągu HIGIENA_DNI dni.
swieze() {
    [ -n "$(find "$1" -maxdepth 6 -newermt "-$HIGIENA_DNI days" -print -quit 2>/dev/null)" ]
}

# Lista „ścieżka<TAB>powód” katalogów po programach, których nie ma. Wspólna z raportem kroku 5.
# Pomija przejrzane (~/.config/cyrber-sweep/przejrzane) i chronione nazwy.
# Pusta lista z rpm albo flatpak zrobiłaby sierotę z każdego katalogu, więc wtedy kod wyjścia 1.
# Bez flatpaka w systemie lista flatpaków jest po prostu pusta.
osierocone_katalogi() {
    local zainstalowane rpmy flatpaki="" d n k
    rpmy=$(rpm -qa --qf '%{NAME}\n') && [ -n "$rpmy" ] || return 1
    if command -v flatpak >/dev/null; then flatpaki=$(flatpak list --columns=application) || return 1; fi
    zainstalowane=$({ echo "$rpmy"; echo "$flatpaki"; compgen -c
        ls /usr/share/applications "$HOME/.local/share/applications" | sed 's/\.desktop$//'
        uv tool list | sed -n 's/^\([^ ]*\) v.*/\1/p'; } 2>/dev/null | tr 'A-Z ' 'a-z-' | sort -u)
    for d in "$HOME"/.[!.]*/ "$HOME/.config"/*/ "$HOME/.local/share"/*/; do
        d=${d%/}; n=${d#"$HOME"/}
        [ -d "$d" ] && [ ! -L "$d" ] || continue
        # Własne katalogi skryptu: polecenie to sweep, więc lista programów nie zna nazwy cyrber-sweep.
        [ "${d##*/}" = cyrber-sweep ] && continue
        grep -v '^#' "$PRZEJRZANE" 2>/dev/null | grep -qxF "$n" && continue
        # ~/.local/share odpowiada /usr/share: dbus-1, icons, themes to dane sesji, nie jednego programu.
        [ "${d%/*}" = "$HOME/.local/share" ] && [ -e "/usr/share/${d##*/}" ] && continue
        k=$(basename "$n" | sed 's/^\.//' | tr 'A-Z ' 'a-z-')
        grep -qF -- "$k" <<<"$zainstalowane" && continue
        printf '%s\t%s\n' "$d" "$(t 'no program %s' "$(basename "$n" | sed 's/^\.//')")"
    done
}

# Dane flatpaków, których już nie ma (~/.var/app/ID).
osierocone_flatpaki() {
    local zainstalowane d
    command -v flatpak >/dev/null || return 0
    zainstalowane=$(flatpak list --columns=application) || return 1
    for d in "$HOME"/.var/app/*/; do
        [ -d "$d" ] || continue
        d=${d%/}
        grep -qxF "${d##*/}" <<<"$zainstalowane" || printf '%s\t%s\n' "$d" "$(t 'flatpak uninstalled')"
    done
}

czysc_pozostalosci() {
    HIGIENA_BAJTY=0; HIGIENA_KWARANTANNA=0
    local sciezka powod ile=0 lista wzorzec
    # 1. Dane po programach i flatpakach, których nie ma, nieruszane od HIGIENA_DNI dni.
    lista=$(osierocone_katalogi && osierocone_flatpaki) ||
        { blad "$(t 'rpm or flatpak gave no program list, skipping program data')"; lista=""; }
    while IFS=$'\t' read -r sciezka powod; do
        [ -e "$sciezka" ] || continue
        grep -qiE "$CHRONIONE" <<<"${sciezka##*/}" && continue
        swieze "$sciezka" && continue
        do_kwarantanny "$sciezka" "$(t '%s, unchanged for %s days' "$powod" "$HIGIENA_DNI")"
    done <<<"$lista"
    # 2. Kopie plików konfiguracji: .bak, .orig, .rej, ~ i katalogi *-backup-RRRR.
    while IFS= read -r sciezka; do
        grep -qiE "$CHRONIONE" <<<"$(dirname "$sciezka")" && continue
        do_kwarantanny "$sciezka" "$(t 'old copy, unchanged for %s days' "$HIGIENA_DNI")"
    done < <(find "$HOME/.config" "$HOME/.local/share" "$HOME/bin" "$HOME/.bashrc.d" -maxdepth 4 \
        \( -name '*.bak' -o -name '*.bak-*' -o -name '*.bak.*' -o -name '*.orig' -o -name '*.rej' -o -name '*~' \
           -o -name '*-backup-20[0-9][0-9]*' \) -mtime +"$HIGIENA_DNI" \
        -not -path "$KWARANTANNA/*" -not -path '*/node_modules/*' -not -path '*/site-packages/*' \
        -not -path '*/chromium/*' -not -path '*/Session Storage/*' -not -path '*/cyrber-sweep/kopie/*' -prune 2>/dev/null)
    # 3. Cache programów, z którego nic nie korzystało od HIGIENA_DNI dni: odtworzy się, gdy będzie potrzebny.
    #    Wzorce z WYJATKI_HIGIENY (domyślnie przeglądarki ms-playwright do testów) zostają zawsze.
    for sciezka in "$HOME"/.cache/*/; do
        [ -d "$sciezka" ] || continue
        sciezka=${sciezka%/}
        for wzorzec in "${WYJATKI_HIGIENY[@]}"; do
            # shellcheck disable=SC2254 # wzorzec z konfiguracji, celowo bez cudzysłowu
            case ${sciezka##*/} in $wzorzec) continue 2 ;; esac
        done
        swieze "$sciezka" && continue
        do_kwarantanny "$sciezka" "$(t 'cache unused for %s days' "$HIGIENA_DNI")" || blad "$(t 'quarantine %s' "~/.cache/${sciezka##*/}")"
    done
    # 4. Wiszące linki w katalogach programów i skrótów: cel zniknął, link niczego nie uruchomi.
    while IFS= read -r sciezka; do
        { [ "${PLAN:-0}" -eq 1 ] || rm -f -- "$sciezka"; } && pozycja "✕" "${sciezka/#$HOME/\~}" "$(t 'link to %s' "$(readlink "$sciezka" 2>/dev/null || t 'a missing file')")"
    done < <(find "$HOME/.local/bin" "$HOME/bin" "$HOME/.local/share/applications" "$HOME/.config/autostart" "$HOME" \
        -maxdepth 1 -xtype l 2>/dev/null)
    oproznij_kwarantanne
    if [ "$HIGIENA_KWARANTANNA" -eq 0 ] && [ "$ile" -eq 0 ]; then
        pozycja "✓" "$(t leftovers)" "$(t 'none unused for %s days' "$HIGIENA_DNI")"
    fi
}

# Wpisy kwarantanny starsze niż KWARANTANNA_DNI dni znikają na dobre.
oproznij_kwarantanne() {
    [ -d "$KWARANTANNA" ] || return 0
    local d ile=0
    for d in "$KWARANTANNA"/20*/; do
        [ -d "$d" ] || continue
        [ "$(date -d "$(basename "$d")" +%s 2>/dev/null || echo 0)" -lt "$(date -d "-$KWARANTANNA_DNI days" +%s)" ] || continue
        if [ "${PLAN:-0}" -eq 1 ]; then dolicz "$d"; ile=$((ile + 1)); continue; fi
        rm -rf -- "$d" && ile=$((ile + 1))
        sed -i "/^$(basename "$d")\t/d" "$KWARANTANNA/spis.tsv"
    done
    if [ "$ile" -gt 0 ] && [ "${PLAN:-0}" -eq 1 ]; then
        pozycja "✕" "$(t quarantine)" "$(tn "$ile" '%d day older than %s days would go for good' '%d days older than %s days would go for good' "$ile" "$KWARANTANNA_DNI")"
    elif [ "$ile" -gt 0 ]; then
        pozycja "✕" "$(t quarantine)" "$(tn "$ile" '%d day older than %s days removed for good' '%d days older than %s days removed for good' "$ile" "$KWARANTANNA_DNI")"
    fi
    return 0
}

# Stan kwarantanny do podsumowania: „3 pozycje, 120 MB, najstarsza znika 17.12”.
stan_kwarantanny() {
    [ -s "$KWARANTANNA/spis.tsv" ] || return 1
    awk -F'\t' -v dni="$KWARANTANNA_DNI" '
        { n++; b += $3; if (min == "" || $1 < min) min = $1 }
        END { printf "%d\t%d\t%s\n", n, b, min }' "$KWARANTANNA/spis.tsv"
}

# sweep --kwarantanna: spis z poleceniami przywrócenia.
pokaz_kwarantanne() {
    if [ ! -s "$KWARANTANNA/spis.tsv" ]; then
        echo "$(t 'The quarantine is empty.')"
        return 0
    fi
    printf '%s%s%s  %s\n\n' "$GRUBO" "$(t Quarantine)" "$ZWYKLY" "${KWARANTANNA/#$HOME/\~}"
    local data sciezka bajty powod
    while IFS=$'\t' read -r data sciezka bajty powod; do
        printf '  %s  %8s  ~/%s\n' "$data" "$(czytelnie "$bajty")" "$sciezka"
        printf '  %s%s%s\n' "$SZARY" "            $powod · $(t 'goes away %s' "$(date -d "$data +$KWARANTANNA_DNI days" "+$(t '%%F')")")" "$ZWYKLY"
    done <"$KWARANTANNA/spis.tsv"
    printf '\n%s\n' "$(t 'Restore: sweep --restore ~/PATH')"
}

# sweep --przywroc ŚCIEŻKA: wraca na miejsce, jeśli tam nic nie ma.
przywroc_z_kwarantanny() {
    local wzgledna=${1#"$HOME"/} data
    wzgledna=${wzgledna#\~/}
    data=$(awk -F'\t' -v s="$wzgledna" '$2 == s { d = $1 } END { print d }' "$KWARANTANNA/spis.tsv" 2>/dev/null)
    if [ -z "$data" ]; then
        echo "$(t 'Not in quarantine: %s (list: sweep --quarantine)' "~/$wzgledna")" >&2
        return 1
    fi
    if [ -e "$HOME/$wzgledna" ]; then
        echo "$(t '%s already exists, not overwriting.' "~/$wzgledna")" >&2
        return 1
    fi
    mkdir -p "$(dirname "$HOME/$wzgledna")" && mv -- "$KWARANTANNA/$data/$wzgledna" "$HOME/$wzgledna" &&
        awk -F'\t' -v s="$wzgledna" '$2 != s' "$KWARANTANNA/spis.tsv" >"$KWARANTANNA/spis.tsv.nowy" &&
        mv "$KWARANTANNA/spis.tsv.nowy" "$KWARANTANNA/spis.tsv" &&
        echo "$(t 'Restored %s' "~/$wzgledna")"
}
