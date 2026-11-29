#!/bin/bash
# Plik .spec: Version zgadza się z wersją najnowszego wpisu %changelog i najnowszej wersji w CHANGELOG.md,
# bo COPR buduje pakiet z tagu vVERSION, a dnf pokazuje historię zmian z %changelog.
L=$(cd "$(dirname "$0")/.." && pwd); wynik=0
ok() { echo "OK   $1"; }; zle() { echo "FAIL $1"; wynik=1; }

wersja=$(awk '$1 == "Version:" {print $2; exit}' "$L/cyrber-sweep.spec")
wpis=$(awk '/^%changelog/ {c=1; next} c && /^\*/ {sub(/-[^-]*$/, "", $NF); print $NF; exit}' "$L/cyrber-sweep.spec")
[ -n "$wersja" ] && [ "$wersja" = "$wpis" ] && ok "P1 Version $wersja w %changelog" || zle "P1 Version '$wersja', %changelog '$wpis'"
# Sekcja „Nieopublikowane” nad wersjami zbiera zmiany przed następnym wydaniem.
opis=$(sed -n 's/^## \([0-9][0-9.]*\) .*/\1/p' "$L/CHANGELOG.md" | head -1)
[ "$wersja" = "$opis" ] && ok "P2 Version $wersja w CHANGELOG.md" || zle "P2 Version '$wersja', CHANGELOG.md '$opis'"
exit $wynik
