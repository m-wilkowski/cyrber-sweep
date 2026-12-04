#!/bin/bash
L=$(cd "$(dirname "$0")/.." && pwd); S=$(mktemp -d -t sweep-test.XXXXXX); trap 'rm -rf "$S"' EXIT; wynik=0
. "$L/testy/jezyk.sh"
# Konfiguracja i wtyczki z prawdziwego ~ nie mogą trafić do testów.
export XDG_CONFIG_HOME="$S/config"
ok() { echo "OK   $1"; }; zle() { echo "FAIL $1"; wynik=1; }
nowy() { T=$(mktemp -d "$S/t.XXXX"); export T; }
uruchom() { bash -c 'export LOG=$T/log PODSUMOWANIE=$T/pods KATALOG_LOGOW=$T HISTORIA_SIECI=$T/siec.csv TYLKO_STAN=0 TYLKO_SIEC=0
    set -u; for m in '"$L"'/*.sh; do . "$m"; done; BLEDY=(); '"$1" 2>&1; }

# G1. Wykres: spadek do 1/4 widać jako niski słupek.
nowy; out=$(uruchom 'wykres 400 400 380 100')
[ "$out" = "███▃" ] && ok "G1 wykres ($out)" || zle "G1 wykres: „$out”"

# G2. Panel uwag: pozycja z czwartym polem pokazuje poradę, ✓ nie trafia do panelu.
nowy; out=$(uruchom 'wynik ok Kopia "restic 2 h temu"; wynik uwaga Sieć "↓ 92 Mb/s; 1 uwaga" "sprawdź kabel"; BLEDY=("dnf padł"); panel_uwag')
grep -q 'Wymaga uwagi' <<<"$out" && grep -q 'sprawdź kabel' <<<"$out" && grep -q 'dnf padł' <<<"$out" && ! grep -q Kopia <<<"$out" && ok "G2 panel uwag" || zle "G2 panel uwag: $out"
nowy; out=$(uruchom 'wynik ok Kopia "restic 2 h temu"; panel_uwag')
[ "$(grep -c . <<<"$out")" = 1 ] && grep -q 'Nic nie wymaga uwagi' <<<"$out" && ok "G3 bez uwag jedna linia" || zle "G3 bez uwag: $out"

# G4. Czwarte pole nie psuje tekstowego podsumowania.
nowy; out=$(uruchom 'wynik uwaga Sieć "↓ 92 Mb/s" "porada"; wyniki_tekstem')
grep -qP '^! Sieć +↓ 92 Mb/s$' <<<"$out" && ok "G4 podsumowanie tekstem bez porady" || zle "G4 podsumowanie: $out"

# G5. Wiersz Sieć ma wykres prędkości z historii tej samej sieci.
nowy; printf 'nagłówek\n' >"$T/siec.csv"; for v in 400 410 390; do echo "2026-11-2 10:00;wired;1;10;0;5;$v;400;mac" >>"$T/siec.csv"; done
out=$(uruchom 'historia_predkosci wired mac 92')
[ "$out" = "400 410 390 92" ] && ok "G5 historia prędkości" || zle "G5 historia: „$out”"

# G6. Kolor tylko dla stanu: zwykła linia szara, UWAGA cała żółta (ekran = terminal).
nowy; out=$(script -qec "bash -c 'set -u; for m in $L/*.sh; do . \$m; done; printf \"   zwykła\n   UWAGA: coś\n\" | koloruj'" /dev/null 2>/dev/null || true)
[ -z "$out" ] && out=$(uruchom 'SZARY=S ZOLTY=Z ZWYKLY=X; koloruj_linie <<<"$(printf "   zwykła\n   UWAGA: coś")"')
grep -q '^S   zwykłaX' <<<"$out" && grep -q '^Z   UWAGA: cośX' <<<"$out" && ok "G6 kolory stanu" || zle "G6 kolory: $(cat -v <<<"$out")"

# G7. Podsumowanie pokazuje logo Cyrber: 16 wierszy, kolor tekstu terminala (bez kodów ESC).
logo="$L/cyrber-logo.txt"
[ -f "$logo" ] && [ "$(wc -l <"$logo")" = 16 ] && ! grep -q $'\x1b' "$logo" && grep -q 'cyrber-logo.txt' "$L/podsumowanie.sh" \
    && ok "G7 logo Cyrber w podsumowaniu" || zle "G7 brak logo Cyrber w podsumowaniu"

# G8. Czas kroku w logu z jednym ⏱.
nowy; uruchom 'KROK_START=$EPOCHREALTIME KROK_NAZWA=System; zakoncz_krok' >/dev/null
grep -q '⏱ System: [0-9]' "$T/log" && ! grep -q '⏱.*⏱' "$T/log" && ok "G8 jeden ⏱ w logu" || zle "G8 log: $(cat "$T/log")"

# G9. Linie tylko do logu w kroku z do_logu: w logu po nagłówku sekcji, na ekranie ich nie ma.
nowy; out=$(uruchom 'f() { echo "-- Worktree gita:"; for i in $(seq 200); do echo "   otwarty $i"; done | tylko_do_logu; echo "   200 w toku"; }; do_logu f')
kolejnosc=$(grep -nE 'Worktree gita|otwarty 1$|otwarty 200$|200 w toku' "$T/log" | cut -d: -f2- | tr '\n' '|')
[ "$kolejnosc" = "-- Worktree gita:|   otwarty 1|   otwarty 200|   200 w toku|" ] && ! grep -q otwarty <<<"$out" && grep -q '200 w toku' <<<"$out" \
    && ok "G9 linie tylko do logu na swoim miejscu" || zle "G9 kolejność w logu: $kolejnosc; ekran: $(head -3 <<<"$out")"

# G10. Powiadomienie z ikoną Cyrber Sweep tylko wtedy, gdy coś wymaga uwagi (04.12.2026).
nowy; out=$(uruchom 'notify-send() { echo "POWIADOMIENIE $*"; }; wynik ok Kopia "restic"; wynik uwaga Bezpieczeństwo "SELinux"; BLEDY=("dnf padł"); powiadom')
grep -q 'POWIADOMIENIE .*-i cyrber-sweep.*2 .*Bezpieczeństwo' <<<"$out" && ok "G10a powiadomienie z ikoną" || zle "G10a: $out"
nowy; out=$(uruchom 'notify-send() { echo "POWIADOMIENIE $*"; }; wynik ok Kopia "restic"; powiadom')
[ -z "$out" ] && ok "G10b bez uwag bez powiadomienia" || zle "G10b: $out"

rm -rf "$S"/t.*; exit $wynik
