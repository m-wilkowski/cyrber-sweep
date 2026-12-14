#!/bin/bash
# Uruchamia wszystkie testy sweep: atrapy poleceń systemowych, bez sudo i bez zmian w systemie.
cd "$(dirname "$0")" || exit 1
wynik=0; bledy=$(mktemp); trap 'rm -f "$bledy"' EXIT
for t in metadane ochrona_danych falszywe_alarmy uwagi wyglad_i_praktyki grafika ai bezpieczenstwo instalacja konfiguracja wtyczki stare_binarki timer plan blokada tlumaczenia brak_programow pakiet; do
    out=$(bash "$t.sh" 2>"$bledy"); kod=$?
    printf '%-20s %s/%s%s\n' "$t" "$(grep -c '^OK' <<<"$out")" "$(grep -cE '^(OK|FAIL)' <<<"$out")" "$([ $kod -ne 0 ] && echo '  ← FAIL')"
    [ $kod -ne 0 ] && { grep '^FAIL' <<<"$out"; sed 's/^/   stderr: /' "$bledy"; wynik=1; }
done
exit $wynik
