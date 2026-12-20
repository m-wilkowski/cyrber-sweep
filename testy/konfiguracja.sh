#!/bin/bash
# Plik ~/.config/cyrber-sweep/config: wartości domyślne bez pliku, odczyt bez wykonywania kodu,
# odmowa przy błędnym wierszu i wpływ każdego klucza na zachowanie kroków.
L=$(cd "$(dirname "$0")/.." && pwd); S=$(mktemp -d -t sweep-test.XXXXXX); trap 'rm -rf "$S"' EXIT; wynik=0
. "$L/testy/jezyk.sh"
ok() { echo "OK   $1"; }; zle() { echo "FAIL $1"; wynik=1; }
nowy() { T=$(mktemp -d "$S/t.XXXX"); export T; mkdir -p "$T/home/.config/cyrber-sweep"; }
konfig() { printf '%s\n' "$@" >"$T/home/.config/cyrber-sweep/config"; }
pokaz() { env -u XDG_CONFIG_HOME -u XDG_STATE_HOME HOME="$T/home" bash "$L/sweep" --config 2>&1 </dev/null; }
# uruchom KOD: moduły i plik konfiguracji z $T/home, potem KOD.
uruchom() {
    env -u XDG_CONFIG_HOME HOME="$T/home" KWARANTANNA="$T/kw" bash -c 'export LOG=$T/log PODSUMOWANIE=$T/pods
        set -u; for m in '"$L"'/*.sh; do . "$m"; done; wczytaj_konfiguracje || exit; '"$1" 2>&1
}

# K1. Bez pliku: wartości domyślne.
nowy; rm -r "$T/home/.config"; out=$(pokaz); kod=$?
[ $kod -eq 0 ] && grep -qx "HIGIENA_DNI=90" <<<"$out" && grep -qx "BATERIA_MIN=30" <<<"$out" && grep -qx "SCRUB_DNI=35" <<<"$out" &&
    grep -qx "NPM_PREFIX=$T/home/.npm-global" <<<"$out" && grep -qx "KATALOGI_PROJEKTOW=$T/home" <<<"$out" &&
    grep -qx "WYJATKI_HIGIENY=ms-playwright" <<<"$out" && grep -qx "POMIJANE_OBRAZY=" <<<"$out" && grep -qx "POMIJANE_NPM=" <<<"$out" &&
    ok "K1 bez pliku wartości domyślne" || zle "K1 ($kod): $out"

# K2. Plik z komentarzem, pustym wierszem i ~: --config pokazuje użyte wartości.
nowy; konfig '# progi' '' 'HIGIENA_DNI=120' 'NPM_PREFIX=~/npm' 'KATALOGI_PROJEKTOW=~/kod ~/praca'; out=$(pokaz)
grep -qx "HIGIENA_DNI=120" <<<"$out" && grep -qx "NPM_PREFIX=$T/home/npm" <<<"$out" && grep -qx "KATALOGI_PROJEKTOW=$T/home/kod $T/home/praca" <<<"$out" &&
    grep -qx "SCRUB_DNI=35" <<<"$out" && ok "K2 wartości z pliku" || zle "K2: $out"

# K3. Plik to dane: podstawienie polecenia nie wykonuje się ani w liście, ani w ścieżce.
nowy; konfig 'NPM_PREFIX=$(touch '"$T"'/wykonane)' 'WYJATKI_HIGIENY=`touch '"$T"'/wykonane2`'; out=$(pokaz)
[ ! -e "$T/wykonane" ] && [ ! -e "$T/wykonane2" ] && grep -qF 'NPM_PREFIX=$(touch' <<<"$out" &&
    ok "K3 plik nie wykonuje kodu" || zle "K3 kod z pliku wykonany: $out"

# K4. Próg, który nie jest liczbą, nie trafi do arytmetyki: odmowa.
nowy; konfig 'SCRUB_DNI=a[$(touch '"$T"'/wykonane)]'; out=$(pokaz); kod=$?
[ $kod -eq 2 ] && [ ! -e "$T/wykonane" ] && grep -q "SCRUB_DNI" <<<"$out" && ok "K4 próg nie-liczba odrzucony" || zle "K4 ($kod): $out"

# K5. Nieznany klucz i wiersz bez „=”: odmowa z numerem wiersza.
nowy; konfig 'HIGENA_DNI=10'; out=$(pokaz); kod=$?
[ $kod -eq 2 ] && grep -q "wiersz 1.*HIGENA_DNI" <<<"$out" && ok "K5a nieznany klucz odrzucony" || zle "K5a ($kod): $out"
nowy; konfig 'HIGIENA_DNI=10' 'touch /tmp/x'; out=$(pokaz); kod=$?
[ $kod -eq 2 ] && grep -q "wiersz 2" <<<"$out" && ok "K5b wiersz bez = odrzucony" || zle "K5b ($kod): $out"

# K6. KATALOGI_PROJEKTOW: worktree repozytorium spoza domyślnych katalogów.
nowy; git init -q "$T/home/kod/repo"; git -C "$T/home/kod/repo" -c user.name=t -c user.email=t@t commit -q --allow-empty -m a
git -C "$T/home/kod/repo" worktree add -q "$T/home/wt-zadanie" 2>/dev/null; konfig 'KATALOGI_PROJEKTOW=~/kod'
out=$(uruchom lista_worktree)
grep -qx "$T/home/wt-zadanie" <<<"$out" && ok "K6 worktree z KATALOGI_PROJEKTOW" || zle "K6: $out"

# K7. WYJATKI_HIGIENY i HIGIENA_DNI: stary cache z wyjątku zostaje, a przy wyższym progu nic nie idzie do kwarantanny.
nowy; mkdir -p "$T/home/.cache/moje-dane" "$T/home/.cache/stary"; touch -d '120 days ago' "$T"/home/.cache/*/ "$T/home/.cache"
konfig 'WYJATKI_HIGIENY=moje-*'; uruchom czysc_pozostalosci >/dev/null
[ -d "$T/home/.cache/moje-dane" ] && [ ! -d "$T/home/.cache/stary" ] && ok "K7a WYJATKI_HIGIENY" || zle "K7a wyjątek nie zadziałał"
nowy; mkdir -p "$T/home/.cache/stary"; touch -d '120 days ago' "$T/home/.cache/stary" "$T/home/.cache"
konfig 'HIGIENA_DNI=200'; uruchom czysc_pozostalosci >/dev/null
[ -d "$T/home/.cache/stary" ] && ok "K7b HIGIENA_DNI" || zle "K7b cache młodszy od progu trafił do kwarantanny"

# K8. BATERIA_MIN: 40% bez zasilacza zatrzymuje kroki 1 i 3 przy progu 50.
nowy; mkdir -p "$T/ps/AC" "$T/ps/BAT0"; echo 0 >"$T/ps/AC/online"; echo 40 >"$T/ps/BAT0/capacity"; konfig 'BATERIA_MIN=50'
out=$(uruchom 'sudo() { return 1; }; ZASILANIE=$T/ps; BATERIA_STOP=0; aktualizuj_system >/dev/null 2>&1; echo "STOP=$BATERIA_STOP"')
grep -q "STOP=1" <<<"$out" && ok "K8 BATERIA_MIN" || zle "K8: $out"

# K9. SCRUB_DNI: scrub sprzed 20 dni to uwaga przy progu 10.
nowy; konfig 'SCRUB_DNI=10'
out=$(uruchom 'lsblk() { :; }; sudo() { [ "$2" = scrub ] && printf "Scrub started: %s\nError summary: no errors found\n" "$(date -d "20 days ago" "+%F %T")"; return 0; }; raport_dyskow')
grep -q "UWAGA: btrfs scrub sprzed 20 dni" <<<"$out" && ok "K9 SCRUB_DNI" || zle "K9: $out"

# K10. POMIJANE_OBRAZY: obraz z listy nie trafia do nieużywanych obrazów Podmana.
nowy; konfig 'POMIJANE_OBRAZY=docker.io/library/baza:1'
out=$(uruchom 'podman() { case $1 in ps) ;; images) printf "aaa docker.io/library/baza:1 1GB 2 weeks ago\nbbb docker.io/library/inny:2 1GB 2 weeks ago\n" ;; esac; }
    raport_obrazow_podman; echo "OBRAZY=${NIEUZYWANE_OBRAZY[*]}"')
grep -q "OBRAZY=docker.io/library/inny:2" <<<"$out" && ! grep -q "baza:1" <<<"$out" && ok "K10 POMIJANE_OBRAZY" || zle "K10: $out"

# K11. POMIJANE_NPM: pakiet z listy nie idzie do npm install -g.
nowy; konfig 'POMIJANE_NPM=trzymany'
out=$(uruchom 'NPM_PREFIX=$T/npm; npm() { echo "{\"trzymany\": {\"current\": \"1.0.0\", \"latest\": \"2.0.0\"}, \"zwykly\": {\"current\": \"1.0.0\", \"latest\": \"1.1.0\"}}"; }
    npm_do_aktualizacji')
[ "$out" = "zwykly@1.1.0" ] && ok "K11 POMIJANE_NPM" || zle "K11: $out"

# K12. BINARKA_GITHUB: każdy wiersz dokłada binarkę do kroku 2 i do --config.
nowy; konfig 'BINARKA_GITHUB=narz wlasciciel/narz ^narz-linux$' 'BINARKA_GITHUB=drugie a/b ^b\.tar\.gz$'
out=$(uruchom 'aktualizuj_binarke() { echo "BINARKA $*"; }; aktualizuj_binarki'); pok=$(pokaz)
grep -qxF 'BINARKA narz wlasciciel/narz ^narz-linux$' <<<"$out" && grep -qxF 'BINARKA drugie a/b ^b\.tar\.gz$' <<<"$out" &&
    grep -q '^BINARKA gitleaks gitleaks/gitleaks ' <<<"$out" && grep -qxF 'BINARKA_GITHUB=narz wlasciciel/narz ^narz-linux$' <<<"$pok" &&
    ok "K12 BINARKA_GITHUB" || zle "K12: $out | $pok"

# K13. BINARKA_GITHUB bez trzech pól albo z nazwą spoza [A-Za-z0-9._-]: odmowa.
nowy; konfig 'BINARKA_GITHUB=narz wlasciciel/narz'; out=$(pokaz); kod=$?
[ $kod -eq 2 ] && grep -q "BINARKA_GITHUB" <<<"$out" && ok "K13a dwa pola odrzucone" || zle "K13a ($kod): $out"
nowy; konfig 'BINARKA_GITHUB=../x a/b ^x$'; out=$(pokaz); kod=$?
[ $kod -eq 2 ] && ok "K13b nazwa ze ścieżką odrzucona" || zle "K13b ($kod): $out"

# K14. --config i --quarantine kończą się bez przebiegu, więc nie zostawiają pustego logu, który w rotacji wypchnąłby prawdziwy.
nowy; pokaz >/dev/null; env -u XDG_CONFIG_HOME -u XDG_STATE_HOME HOME="$T/home" bash "$L/sweep" --quarantine >/dev/null 2>&1 </dev/null
logi=$(find "$T/home/.local/state/cyrber-sweep" -name '*.log')
[ -z "$logi" ] && ok "K14 bez pustych logów" || zle "K14 zostały: $logi"

# K15. STRONY: lista adresów https, które krok 4 sprawdza; inny adres albo znaki powłoki to odmowa.
nowy; konfig 'STRONY=https://a.example https://b.example:8443/zdrowie'; out=$(pokaz)
grep -qx "STRONY=https://a.example https://b.example:8443/zdrowie" <<<"$out" && ok "K15a STRONY z pliku" || zle "K15a: $out"
nowy; konfig 'STRONY=http://a.example'; out=$(pokaz); kod=$?
[ $kod -eq 2 ] && grep -q "STRONY" <<<"$out" && ok "K15b adres bez https odrzucony" || zle "K15b ($kod): $out"
nowy; konfig 'STRONY=https://a.example/$(touch '"$T"'/wykonane)'; out=$(pokaz); kod=$?
[ $kod -eq 2 ] && [ ! -e "$T/wykonane" ] && ok "K15c znaki powłoki w adresie odrzucone" || zle "K15c ($kod): $out"

exit $wynik
