#!/bin/bash
# Stara binarka po samoaktualizacji: hak wtyczka_sprzatanie usuwa ją przez usun_nieuruchomione,
# chyba że coś ją jeszcze uruchomiło, a krok 5 pomija pliki z ZNANE_PLIKI wtyczki.
L=$(cd "$(dirname "$0")/.." && pwd); S=$(mktemp -d -t sweep-test.XXXXXX); trap 'rm -rf "$S"' EXIT; wynik=0
. "$L/testy/jezyk.sh"
ok() { echo "OK   $1"; }; zle() { echo "FAIL $1"; wynik=1; }
T=$(mktemp -d "$S/t.XXXX"); export T; mkdir -p "$T/home/.local/bin" "$T/home/.config/cyrber-sweep/wtyczki.d"
cp /usr/bin/sleep "$T/home/.local/bin/narz.111.old"; cp /usr/bin/sleep "$T/home/.local/bin/narz.222.old"
cat >"$T/home/.config/cyrber-sweep/wtyczki.d/narz.sh" <<'W'
NAZWA=narz
ZNANE_PLIKI=("narz.*.old")
wtyczka_sprzatanie() { usun_nieuruchomione narz "$HOME"/.local/bin/narz.*.old; }
W
"$T/home/.local/bin/narz.222.old" 30 & pid=$!
uruchom() { env -u XDG_CONFIG_HOME HOME=$T/home bash -c 'export LOG=$T/log PODSUMOWANIE=$T/pods; BINARKI_GITHUB=""; set -u; for m in '"$L"'/*.sh; do . "$m"; done; '"$1" 2>&1; }
out=$(uruchom 'raport_bez_aktualizacji; wtyczki hak_wtyczki wtyczka_sprzatanie')
[ ! -e "$T/home/.local/bin/narz.111.old" ] && ok "A1 nieuruchomiona stara binarka usunięta" || zle "A1 narz.111.old został: $out"
[ -e "$T/home/.local/bin/narz.222.old" ] && ok "A2 uruchomiona stara binarka zostaje" || zle "A2 usunięto działający plik"
grep -q '^-- Programy w katalogu domowym' <<<"$out" || zle "A3 brak sekcji kroku 5: $out"
grep -q 'narz.222.old: binarka bez źródła' <<<"$out" && zle "A3 krok 5 każe dopisać narz.*.old do BINARKI_GITHUB" || ok "A3 krok 5 pomija ZNANE_PLIKI wtyczki"
kill $pid; exit $wynik
