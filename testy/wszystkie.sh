#!/bin/bash
# Uruchamia wszystkie testy sweep: atrapy poleceń systemowych, bez sudo i bez zmian w systemie.
cd "$(dirname "$0")" || exit 1
wynik=0
for t in metadane ochrona_danych falszywe_alarmy wyglad_i_praktyki grafika bezpieczenstwo instalacja konfiguracja wtyczki stare_binarki tlumaczenia brak_programow pakiet; do
    out=$(bash "$t.sh" 2>/dev/null); kod=$?
    printf '%-20s %s/%s%s\n' "$t" "$(grep -c '^OK' <<<"$out")" "$(grep -cE '^(OK|FAIL)' <<<"$out")" "$([ $kod -ne 0 ] && echo '  ← FAIL')"
    [ $kod -ne 0 ] && { grep '^FAIL' <<<"$out"; wynik=1; }
done
exit $wynik
