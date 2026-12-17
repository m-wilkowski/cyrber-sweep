# sweep: aktualizacja narzędzi użytkownika (krok 2).
# Moduł wczytywany przez sweep; sam niczego nie uruchamia.
# shellcheck shell=bash

# aktualizuj NARZĘDZIE POLECENIE...: uruchamia polecenie tylko wtedy, gdy narzędzie jest
# zainstalowane. Brak narzędzia albo błąd aktualizacji nigdy nie przerywa przebiegu.
# aktualizuj NARZĘDZIE POLECENIE...: wyjście polecenia idzie do logu, na ekran tylko zmiana
# („↑ narzedzie  2.0.1 → 2.0.2”). Narzędzia bez zmian zbiera NARZEDZIA_BEZ_ZMIAN na jedną linię
# (29.11.2026 krok 2 wypisywał 11 nagłówków „-- … update” bez wyniku).
NARZEDZIA_BEZ_ZMIAN=()
stan_narzedzia() {
    case "$*" in
        "uv tool upgrade --all") uv tool list ;;
        "uv python upgrade") uv python list --only-installed ;;
        "rustup update"*) rustc --version ;;
        *) "$1" --version ;;
    esac 2>/dev/null
}
aktualizuj() {
    local narzedzie=$1 opis przed po
    shift
    command -v "$narzedzie" >/dev/null || return 0
    case "$*" in
        "uv tool upgrade --all") opis="uv tool" ;; "uv python upgrade") opis="uv python" ;;
        "rustup update"*) opis="rust stable" ;; *) opis=$narzedzie ;;
    esac
    if [ "${PLAN:-0}" -eq 1 ]; then plan_narzedzia "$opis" "$@"; return 0; fi
    przed=$(stan_narzedzia "$@")
    echo "-- $*" >>"$LOG"
    "$@" </dev/null >>"$LOG" 2>&1 || { blad "$(t '%s (details in the log)' "$*")"; return 0; }
    po=$(stan_narzedzia "$@")
    if [ "$przed" = "$po" ]; then
        NARZEDZIA_BEZ_ZMIAN+=("$opis")
    elif [ "$(grep -c . <<<"$po")" -le 1 ]; then
        pozycja "↑" "$opis" "$(grep -oE '[0-9]+(\.[0-9]+)+' <<<"$przed" | head -1) → $(grep -oE '[0-9]+(\.[0-9]+)+' <<<"$po" | head -1)"
    else
        diff <(echo "$przed") <(echo "$po") | grep '^[<>]' >>"$LOG"
        pozycja "↑" "$opis" "$(t '%s changed, list in the log' "$(diff <(echo "$przed") <(echo "$po") | grep -c '^>')")"
    fi
}
# plan_narzedzia OPIS POLECENIE...: --plan pyta o nowsze wersje bez instalacji tam, gdzie narzędzie
# to umie. bun i uv python nie mają próby na sucho, więc trafiają do NIE_W_PLANIE, a `rustup check`
# obejmuje też samego rustupa.
NIE_W_PLANIE=()
plan_narzedzia() {
    local opis=$1 wersje wiersz nazwa obecna najnowsza
    shift
    case "$*" in
        "uv self update")
            wersje=$(uv self update --dry-run </dev/null 2>&1) || { blad "uv self update --dry-run"; return 0; }
            read -r obecna najnowsza <<<"$(grep -oE '[0-9]+(\.[0-9]+)+' <<<"$wersje" | paste -sd' ')"
            if [ -n "$najnowsza" ]; then pozycja "↑" "$opis" "$obecna → $najnowsza"; else NARZEDZIA_BEZ_ZMIAN+=("$opis"); fi ;;
        "uv tool upgrade --all")
            wersje=$(uv tool list --outdated </dev/null 2>/dev/null) || { blad "uv tool list --outdated"; return 0; }
            grep -q '\[latest: ' <<<"$wersje" || NARZEDZIA_BEZ_ZMIAN+=("$opis")
            while read -r nazwa obecna _ najnowsza; do
                pozycja "↑" "$nazwa" "${obecna#v} → ${najnowsza%]}"
            done < <(grep '\[latest: ' <<<"$wersje") ;;
        "rustup self update") ;;
        "rustup update"*)
            wersje=$(rustup check </dev/null 2>/dev/null) || { blad "rustup check"; return 0; }
            grep -q 'Update available' <<<"$wersje" || NARZEDZIA_BEZ_ZMIAN+=("$opis")
            while read -r wiersz; do
                nazwa=${wiersz%% *}
                read -r obecna najnowsza <<<"$(grep -oE '[0-9]+\.[0-9]+\.[0-9]+' <<<"$wiersz" | sed -n '1p;$p' | paste -sd' ')"
                [[ $nazwa == stable* ]] && nazwa=$opis
                pozycja "↑" "$nazwa" "$obecna → $najnowsza"
            done < <(grep 'Update available' <<<"$wersje") ;;
        *) NIE_W_PLANIE+=("$opis") ;;
    esac
}
podsumuj_narzedzia() {
    [ ${#NARZEDZIA_BEZ_ZMIAN[@]} -gt 0 ] && pozycja "✓" "$(t unchanged)" "$(printf '%s, ' "${NARZEDZIA_BEZ_ZMIAN[@]}" | sed 's/, $//')"
    return 0
}

# cicho NARZĘDZIE POLECENIE...: polecenie sprzątania z wyjściem w logu i błędem na ekranie.
cicho() {
    local narzedzie=$1
    shift
    command -v "$narzedzie" >/dev/null || return 0
    [ "${PLAN:-0}" -eq 1 ] && { NIE_W_PLANIE+=("$*"); return 0; }
    echo "-- $*" >>"$LOG"
    "$@" </dev/null >>"$LOG" 2>&1 || blad "$(t '%s (details in the log)' "$*")"
}

# Globalne pakiety npm z $NPM_PREFIX. Pomija dowiązania (npm link) i POMIJANE_NPM z konfiguracji,
# a pnpm trzyma na obecnej wersji głównej.
npm_do_aktualizacji() {
    NPM_CONFIG_PREFIX="$NPM_PREFIX" npm outdated -g --json 2>/dev/null |
        NPM_CONFIG_PREFIX="$NPM_PREFIX" POMIJANE_NPM="${POMIJANE_NPM[*]}" NIE_JSON="$(t 'npm outdated: output is not JSON')" python3 -c '
import json, os, subprocess, sys

POMIN = set(os.environ.get("POMIJANE_NPM", "").split())  # nigdy przez npm
TRZYMAJ_MAJOR = {"pnpm"}      # tylko w obrębie obecnej wersji głównej

def wersja(v):
    return tuple(int(x) if x.isdigit() else 0 for x in v.split("-")[0].split("."))

# npm outdated kończy się kodem 1 także wtedy, gdy znalazł nowsze wersje, więc błąd poznajemy
# po polu error (brak sieci) albo po wyjściu, które nie jest JSON-em.
try:
    dane = json.loads(sys.stdin.read() or "{}")
except ValueError:
    sys.exit(os.environ["NIE_JSON"])
if "error" in dane:
    sys.exit("npm outdated: " + str(dane["error"].get("summary") or dane["error"].get("code")))
moduly = os.path.join(os.environ["NPM_CONFIG_PREFIX"], "lib", "node_modules")
for nazwa, info in sorted(dane.items()):
    if nazwa in POMIN:
        continue
    miejsce = info.get("location") or os.path.join(moduly, nazwa)
    if os.path.islink(miejsce) or os.path.islink(os.path.join(moduly, nazwa)):
        continue
    obecna, najnowsza = info.get("current"), info.get("latest")
    if not obecna or not najnowsza:
        continue
    if nazwa in TRZYMAJ_MAJOR:
        major = obecna.split(".")[0]
        try:
            wynik = subprocess.run(["npm", "view", f"{nazwa}@{major}", "version", "--json"],
                                   capture_output=True, text=True, timeout=60).stdout
            wersje = json.loads(wynik or "[]")
        except (ValueError, subprocess.SubprocessError, OSError):
            continue
        if isinstance(wersje, str):
            wersje = [wersje]
        wersje = [w for w in wersje if "-" not in w]
        if not wersje:
            continue
        najnowsza = max(wersje, key=wersja)
    if wersja(najnowsza) > wersja(obecna):
        print(f"{nazwa}@{najnowsza}")
'
}

# uv tool upgrade cofa narzędzie do wersji bez extra z instalacji, gdy nowsze się nie rozwiązują, i tylko
# ostrzega w logu (markitdown[all] na Pythonie 3.15 stał na 0.0.2, bo onnxruntime nie ma kół cp315).
# Polecenie z „>WERSJA” instaluje nowszą albo pokazuje, dlaczego się nie rozwiązuje.
uwagi_uv_tool() {
    local pakiet wersja extra
    while read -r pakiet wersja extra; do
        wynik uwaga Narzędzia "$(t '%s %s without extra %s' "$pakiet" "$wersja" "$extra")" \
            "$(t 'uv tool upgrade keeps %s at %s, a version without the extra %s it was installed with' "$pakiet" "$wersja" "$extra")" \
            "uv tool install --force '${pakiet}[$extra]>$wersja'"
    done < <(sed -n '/^-- uv tool upgrade --all$/,/^-- /s/^warning: The package `\([^`=]*\)==\([^`]*\)` does not have an extra named `\([^`]*\)`$/\1 \2 \3/p' "$LOG" | sort -u)
}

aktualizuj_npm() {
    command -v npm >/dev/null && [ -d "$NPM_PREFIX/lib/node_modules" ] || return 0
    local pakiety
    pakiety=$(npm_do_aktualizacji) || { blad "npm outdated -g $(t '(no network or npm registry)')"; return 0; }
    if [ -z "$pakiety" ]; then
        pokaz "-- npm: $(t 'global packages are up to date')"
        return 0
    fi
    [ "${PLAN:-0}" -eq 1 ] && { pozycja "↑" npm "${pakiety//$'\n'/ }"; return 0; }
    zapisz "-- npm install -g ${pakiety//$'\n'/ }"
    # shellcheck disable=SC2086
    if NPM_CONFIG_PREFIX="$NPM_PREFIX" npm install -g $pakiety </dev/null; then
        pozycja "↑" npm "${pakiety//$'\n'/ }"
    else
        blad "npm install -g $pakiety"
    fi
}

# Narzędzia z `cargo install` (tylko z crates.io), które mają nowszą wersję stabilną.
cargo_do_aktualizacji() {
    cargo install --list 2>/dev/null | python3 -c '
import json, re, sys, urllib.request

def wersja(v):
    return tuple(int(x) if x.isdigit() else 0 for x in v.split("-")[0].split("."))

bledy = 0
for linia in sys.stdin:
    m = re.match(r"^(\S+) v(\S+?)(?: \((.+)\))?:$", linia.rstrip())
    if not m or m.group(3):          # git/ścieżka lokalna: pomijamy
        continue
    nazwa, obecna = m.group(1), m.group(2)
    req = urllib.request.Request(f"https://crates.io/api/v1/crates/{nazwa}",
                                 headers={"User-Agent": "sweep (lokalny skrypt aktualizacji)"})
    try:
        with urllib.request.urlopen(req, timeout=20) as r:
            najnowsza = json.load(r)["crate"].get("max_stable_version")
    except (OSError, ValueError, KeyError) as e:
        print(f"crates.io {nazwa}: {e}", file=sys.stderr); bledy = 1
        continue
    if najnowsza and wersja(najnowsza) > wersja(obecna):
        print(nazwa)
sys.exit(bledy)
'
}

aktualizuj_cargo() {
    command -v cargo >/dev/null || return 0
    local skrzynki
    skrzynki=$(cargo_do_aktualizacji) || blad "crates.io: $(t 'some cargo tools were not checked')"
    if [ -z "$skrzynki" ]; then
        pokaz "-- cargo: $(t 'tools are up to date')"
        return 0
    fi
    [ "${PLAN:-0}" -eq 1 ] && { pozycja "↑" cargo "${skrzynki//$'\n'/ }"; return 0; }
    zapisz "-- cargo install --locked ${skrzynki//$'\n'/ }"
    # shellcheck disable=SC2086
    if cargo install --locked $skrzynki </dev/null || cargo install $skrzynki </dev/null; then
        pozycja "↑" cargo "${skrzynki//$'\n'/ }"
    else
        blad "cargo install $skrzynki"
    fi
}

# usun_stare_wersje KATALOG POLECENIE: dla wtyczek narzędzi, które aktualizują się do nowego
# katalogu i zostawiają poprzednie wersje (jedno takie narzędzie trzymało 10 wersji, 4,6 GB).
# Kasuje wszystko w KATALOGU poza bieżącą wersją, na którą wskazuje POLECENIE; gdy polecenie
# prowadzi gdzie indziej, niczego nie rusza.
usun_stare_wersje() {
    local katalog=$1 biezaca wpis
    biezaca=$(readlink -f "$(command -v "$2")" 2>/dev/null) || return 0
    case $biezaca in "$katalog"/*) ;; *) return 0 ;; esac
    for wpis in "$katalog"/*; do
        case $biezaca in "$wpis"|"$wpis"/*) continue ;; esac
        rm -rf -- "$wpis" && pozycja "✕" "$2 $(basename "$wpis")" "$(t 'old version')"
    done
}

# Pakiety `pip install --user` (biblioteki do skryptów, sphinx). Lista bierze pakiety,
# których nic nie wymaga, a nieaktualne zależności dokłada ich rodzicom; edytowalne (-e) zostają.
# Programy CLI siedzą w `uv tool` (krok wyżej), bo pip --user ginie przy zmianie wersji Pythona
# (Fedora 45 przeszła na 3.15 10.11.2026 i ok. 60 poleceń przestało działać).
# Ograniczenia wersji, które trzymają pip --user w zgodzie z pakietami systemowymi (RPM).
# Dopisuje je napraw_pip_check; bez nich eager co przebieg podnosił python-dateutil do 4.0,
# a pip check cofał go do 2.9 (17.11.2026, pełna reinstalacja przy każdym przebiegu).
PIP_OGRANICZENIA="$HOME/.config/cyrber-sweep/pip-ograniczenia.txt"

aktualizuj_pip_user() {
    local glowne zmiany ile ograniczenia=$PIP_OGRANICZENIA
    glowne=$(python3 -m pip list --user --not-required --exclude-editable --format=freeze 2>/dev/null | cut -d= -f1 | tr '\n' ' ')
    [ -n "$glowne" ] || return 0
    if [ "${PLAN:-0}" -eq 1 ]; then
        [ -f "$ograniczenia" ] || ograniczenia=/dev/null
    else
        mkdir -p "${PIP_OGRANICZENIA%/*}" && touch "$PIP_OGRANICZENIA"
    fi
    # Próba na sucho mówi dokładnie, co by się zmieniło; pip rusza tylko wtedy, gdy jest co podnieść.
    # shellcheck disable=SC2086
    # Konflikt zależności albo brak sieci kończy próbę kodem błędu, a pusty raport dawał „aktualne”.
    if ! zmiany=$(python3 -m pip install --user --dry-run --upgrade --upgrade-strategy eager -c "$ograniczenia" \
            --no-input -q --report - $glowne </dev/null); then
        blad "pip --user: $(t 'update attempt failed (%s)' "python3 -m pip install --user --dry-run --upgrade $glowne")"
        return 0
    fi
    zmiany=$(python3 -I -c 'import json, sys; print(" ".join(i["metadata"]["name"] + " " + i["metadata"]["version"] for i in json.load(sys.stdin)["install"]))' <<<"$zmiany")
    if [ -z "$zmiany" ]; then
        pokaz "-- pip --user: $(t 'packages are up to date')"
        return 0
    fi
    ile=$(wc -w <<<"$zmiany" | awk '{print $1 / 2}')
    pozycja "↑" "pip --user" "$(tn "$ile" '%d package' '%d packages' "$ile"): $(awk '{for (i = 1; i < NF; i += 2) printf "%s%s", (i > 1 ? ", " : ""), $i}' <<<"$zmiany")"
    [ "${PLAN:-0}" -eq 1 ] && return 0
    # shellcheck disable=SC2086
    # eager: razem z pakietem podnosi jego zależności (bez tego requests, urllib3 itd. stały).
    python3 -m pip install --user --upgrade --upgrade-strategy eager -c "$PIP_OGRANICZENIA" --no-input -q $glowne </dev/null 2>/dev/null ||
        blad "pip install --user --upgrade $(t '(details: python3 -m pip check)')"
    napraw_pip_check
}

# Pakiety w ~/.local przesłaniają systemowe (/usr/lib/python3.*), a pip przy instalacji nie patrzy
# na ich wymagania. 17.11.2026 eager podniósł python-dateutil do 4.0, a systemowy botocore
# (boto3 z RPM) wymaga < 3. pip check wypisuje „X has requirement Y<3, but you have Y 4.0” (starszy pip: „requires”): cofamy Y
# do zakresu, którego żąda X, i sprawdzamy jeszcze raz.
napraw_pip_check() {
    local wymagania
    wymagania=$(python3 -m pip check 2>/dev/null | sed -n 's/^.* \(requires\|has requirement\) \([^ ,][^ ]*\), but you have .*/\2/p' | sed 's/,$//' | sort -u)
    [ -n "$wymagania" ] || return 0
    pozycja "!" "pip check" "$(t 'restoring compatible versions: %s' "${wymagania//$'\n'/ }")"
    # Zapamiętane ograniczenie zatrzyma eager przy następnym przebiegu (jedna linia na pakiet).
    local w nazwa
    while read -r w; do
        nazwa=$(sed 's/[<>=!~;].*//' <<<"$w")
        grep -v -i "^${nazwa}[<>=!~]" "$PIP_OGRANICZENIA" 2>/dev/null >"$PIP_OGRANICZENIA.nowy"
        echo "$w" >>"$PIP_OGRANICZENIA.nowy" && mv "$PIP_OGRANICZENIA.nowy" "$PIP_OGRANICZENIA"
    done <<<"$wymagania"
    # shellcheck disable=SC2086
    python3 -m pip install --user --no-input -q $wymagania </dev/null 2>/dev/null
    python3 -m pip check >/dev/null 2>&1 || blad "pip check $(t 'after the update (python3 -m pip check)')"
}

# Samodzielne binarki z wydań na GitHubie. Do 17.11.2026 nic ich nie aktualizowało: gitleaks
# miał 8 miesięcy, trufflehog 9 wersji opóźnienia. Krok 2 aktualizuje tylko te, które już leżą w ~,
# a kolejne dopisuje BINARKA_GITHUB w konfiguracji.
# Kolumny: polecenie, repozytorium, wzorzec nazwy pliku w wydaniu (regex). Plik .tar.gz
# rozpakowujemy i bierzemy z niego plik o nazwie polecenia, inny plik to sama binarka.
# Tylko te repozytoria publikują atestacje pochodzenia (sprawdzone przez API 24.11.2026).
Z_ATESTACJA="hadolint/hadolint aquasecurity/trivy"
BINARKI_GITHUB='
gitleaks    gitleaks/gitleaks           ^gitleaks_[0-9.]+_linux_x64\.tar\.gz$
hadolint    hadolint/hadolint           ^hadolint-linux-x86_64$
osv-scanner google/osv-scanner          ^osv-scanner_linux_amd64$
trivy       aquasecurity/trivy          ^trivy_[0-9.]+_Linux-64bit\.tar\.gz$
trufflehog  trufflesecurity/trufflehog  ^trufflehog_[0-9.]+_linux_amd64\.tar\.gz$
scc         boyter/scc                  ^scc_Linux_x86_64\.tar\.gz$
'

# github_wydanie REPOZYTORIUM WZORZEC: „wersja adres sha256” pliku z ostatniego wydania.
github_wydanie() {
    github_api "repos/$1/releases/latest" 2>/dev/null |
        python3 -I -c '
import json, re, sys
d = json.load(sys.stdin)
a = next((a for a in d.get("assets", []) if re.search(sys.argv[1], a["name"])), None)
dg = (a or {}).get("digest") or ""
if a and dg.startswith("sha256:"):
    print(d["tag_name"].lstrip("v"), a["browser_download_url"], dg[7:])
' "$2" 2>/dev/null
}

aktualizuj_binarke() {
    local nazwa=$1 repo=$2 wzorzec=$3 cel obecna dane najnowsza url suma katalog plik nowy
    cel=$(command -v "$nazwa") || return 0
    cel=$(readlink -f "$cel")
    case $cel in "$HOME"/*) ;; *) return 0 ;; esac
    obecna=$("$cel" --version 2>&1 </dev/null | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' | head -1)
    dane=$(github_wydanie "$repo" "$wzorzec")
    [ -n "$dane" ] || { blad "$nazwa $(t '(GitHub release without a file or checksum)')"; return 0; }
    read -r najnowsza url suma <<<"$dane"
    [ -n "$obecna" ] && ! nowsza "$obecna" "$najnowsza" && return 0
    pozycja "↑" "$nazwa" "${obecna:-?} → $najnowsza"
    [ "${PLAN:-0}" -eq 1 ] && return 0
    katalog=$(mktemp -d -t "sweep-$nazwa.XXXXXX")
    plik="$katalog/$(basename "$url")"
    if ! curl -fsSL --max-time 600 -o "$plik" "$url" || ! echo "$suma  $plik" | sha256sum -c --quiet; then
        blad "$nazwa $(t '(download or SHA-256 checksum)')"
        rm -rf -- "$katalog"; return 0
    fi
    # Suma pochodzi z tego samego wydania co plik; atestacja potwierdza, że zbudował go workflow repozytorium.
    case " $Z_ATESTACJA " in *" $repo "*)
        gh attestation verify "$plik" --repo "$repo" >/dev/null 2>&1 ||
            { blad "$nazwa $(t '(GitHub attestation does not match or is unavailable)')"; rm -rf -- "$katalog"; return 0; } ;;
    esac
    if [[ $plik == *.tar.gz ]]; then
        mkdir "$katalog/x" && tar -xzf "$plik" -C "$katalog/x"
        nowy=$(find "$katalog/x" -type f -name "$nazwa" -print -quit)
    else
        nowy=$plik
    fi
    # Podmiana przez mv w tym samym katalogu: działający proces zostaje przy starym pliku.
    if [ -n "$nowy" ] && /usr/bin/install -m 755 "$nowy" "$cel.sweep-nowy" && mv -f "$cel.sweep-nowy" "$cel"; then
        :
    else
        rm -f "$cel.sweep-nowy"
        blad "$nazwa $(t '(replacing %s)' "$cel")"
    fi
    rm -rf -- "$katalog"
}

aktualizuj_binarki() {
    local nazwa repo wzorzec
    while read -r nazwa repo wzorzec; do
        [ -n "$nazwa" ] && aktualizuj_binarke "$nazwa" "$repo" "$wzorzec"
    done <<<"$BINARKI_GITHUB"
}

# Narzędzia (krok 2) wystarczy sprawdzać raz na dobę; sweep bywa odpalane 2-3 razy dziennie
# (15-20.10.2026: 11 pełnych przebiegów w 6 dni), a każde sprawdzenie odpytuje npm, crates.io i
# serwery aktualizacji wszystkich narzędzi. Znacznik powstaje tylko po przebiegu bez błędów.
ZNACZNIK_NARZEDZI="$KATALOG_LOGOW/narzedzia.ostatnio"
narzedzia_swieze() {
    [ "$WSZYSTKO" -eq 0 ] && [ -n "$(find "$ZNACZNIK_NARZEDZI" -mmin -1200 2>/dev/null)" ]
}

aktualizuj_narzedzia() {
    local bledy_przed=${#BLEDY[@]} zmiany_przed=${#ZMIANY[@]}
    if [ "${PLAN:-0}" -eq 1 ]; then
        # Wtyczka aktualizuje własnym kodem, którego nie da się uruchomić na sucho.
        wtyczki eval 'declare -F wtyczka_narzedzia >/dev/null && NIE_W_PLANIE+=("$NAZWA")'
    else
        wtyczki hak_wtyczki wtyczka_narzedzia
    fi
    aktualizuj bun bun upgrade
    aktualizuj uv uv self update
    # Programy CLI instalowane przez uv tool (np. semgrep, yt-dlp, checkov, bandit, pip-audit).
    aktualizuj uv uv tool upgrade --all
    uwagi_uv_tool
    # Pythony pobrane przez uv (3.9, 3.13 dla starszych projektów); bez tego stały na starych łatkach.
    aktualizuj uv uv python upgrade
    aktualizuj rustup rustup self update
    aktualizuj rustup rustup update stable --no-self-update
    aktualizuj_npm
    aktualizuj_cargo
    aktualizuj_pip_user
    aktualizuj_binarki
    podsumuj_narzedzia
    local zmiany=("${ZMIANY[@]:$zmiany_przed}")
    if [ "${PLAN:-0}" -eq 1 ]; then
        [ ${#NIE_W_PLANIE[@]} -gt 0 ] && pokaz "-- $(t 'not in the plan: %s' "$(printf '%s, ' "${NIE_W_PLANIE[@]}" | sed 's/, $//')")"
        if [ ${#zmiany[@]} -gt 0 ]; then
            wynik ok Narzędzia "$(tn ${#zmiany[@]} '%d to update' '%d to update' ${#zmiany[@]}): $(printf '%s, ' "${zmiany[@]}" | sed 's/, $//')"
        else
            wynik ok Narzędzia "$(t 'all up to date')"
        fi
    elif [ ${#BLEDY[@]} -eq "$bledy_przed" ]; then
        touch "$ZNACZNIK_NARZEDZI"
        if [ ${#zmiany[@]} -gt 0 ]; then
            wynik ok Narzędzia "$(tn ${#zmiany[@]} '%d change' '%d changes' ${#zmiany[@]}): $(printf '%s, ' "${zmiany[@]}" | sed 's/, $//')"
        else
            wynik ok Narzędzia "$(t 'all up to date')"
        fi
    else
        wynik blad Narzędzia "$(t 'errors during the update, the next run will try again')" "" "sweep --all"
    fi
}

# Krok 2 w całości: pomija narzędzia sprawdzone w ciągu doby, poza planem, który niczego nie instaluje.
krok_narzedzi() {
    if [ "${PLAN:-0}" -eq 0 ] && narzedzia_swieze; then
        local kiedy
        kiedy=$(date -r "$ZNACZNIK_NARZEDZI" "+$(t '%%F, %%H:%%M')")
        pokaz "-- $(t 'skipped: checked %s (right away: sweep --all)' "$kiedy")"
        wynik ok Narzędzia "$(t 'checked %s, skipped this time' "$kiedy")"
    else
        aktualizuj_narzedzia
    fi
}
