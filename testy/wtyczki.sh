#!/bin/bash
# Wtyczki z ~/.config/cyrber-sweep/wtyczki.d: krok 1 aktualizuje, krok 4 tylko zgłasza, krok 5 nie
# liczy ich pakietów jako obcych, a root nie wczytuje ich wcale.
L=$(cd "$(dirname "$0")/.." && pwd); S=$(mktemp -d -t sweep-test.XXXXXX); trap 'rm -rf "$S"' EXIT; wynik=0
. "$L/testy/jezyk.sh"
ok() { echo "OK   $1"; }; zle() { echo "FAIL $1"; wynik=1; }
nowy() { T=$(mktemp -d "$S/t.XXXX"); export T; mkdir -p "$T/home/.config/cyrber-sweep/wtyczki.d"; }
# wtyczka PLIK NAZWA WERSJE [AKTUALIZUJ]: wtyczka wypisująca WERSJE; z AKTUALIZUJ=tak zapisuje wywołanie.
wtyczka() {
    { echo "NAZWA='$2'"; echo "touch \"\$T/wczytana-$1\""
      echo "wtyczka_wersje() { echo '$3'; }"
      [ "${4:-}" = tak ] && echo "wtyczka_aktualizuj() { echo \"\$NAZWA \$*\" >>\"\$T/aktualizacje\"; }"
    } >"$T/home/.config/cyrber-sweep/wtyczki.d/$1.sh"
}
uruchom() {
    env -u XDG_CONFIG_HOME HOME="$T/home" bash -c 'export LOG=$T/log PODSUMOWANIE=$T/pods
        set -u; for m in '"$L"'/*.sh; do . "$m"; done; wczytaj_konfiguracje || exit; BLEDY=(); CZASY=(); RECZNE=0; '"$1" 2>&1
}

# W1. Krok 1: nowsza wersja → aktualizacja z wersjami w argumentach; aktualna → bez wywołania;
#     brak programu (puste wyjście) → nic.
nowy; wtyczka a Alfa "1.0 1.2" tak; wtyczka b Beta "2.0 2.0" tak; wtyczka c Gamma "" tak
out=$(uruchom 'wtyczki aktualizuj_wtyczke')
[ "$(cat "$T/aktualizacje" 2>/dev/null)" = "Alfa 1.0 1.2" ] && grep -q "Alfa.*1.0 → 1.2" <<<"$out" && grep -q "Beta.*2.0, aktualny" <<<"$out" &&
    ! grep -q Gamma <<<"$out" && ok "W1 krok 1 aktualizuje tylko nowsze" || zle "W1: $out | $(cat "$T/aktualizacje" 2>/dev/null)"

# W2. Krok 1 bez sprawdzenia wersji (wtyczka_wersje pada) → błąd z nazwą, kolejne wtyczki działają.
nowy; printf 'NAZWA=Psuja\nwtyczka_wersje() { return 3; }\nwtyczka_aktualizuj() { :; }\n' >"$T/home/.config/cyrber-sweep/wtyczki.d/a.sh"
wtyczka b Beta "1 2" tak
out=$(uruchom 'wtyczki aktualizuj_wtyczke; printf "BLAD:%s\n" "${BLEDY[@]}"')
grep -q "BLAD:Psuja" <<<"$out" && [ "$(cat "$T/aktualizacje" 2>/dev/null)" = "Beta 1 2" ] && ok "W2 błąd jednej wtyczki nie zatrzymuje reszty" || zle "W2: $out"

# W3. Krok 4: po kroku 1 tylko potwierdzenie; bez kroku 1 nowsza wersja to uwaga, przy wtyczce bez
#     aktualizacji z WSKAZOWKA; aktualna to jedna linia.
nowy; wtyczka a Alfa "1.0 1.0" tak
out=$(uruchom 'wtyczki aktualizuj_wtyczke >/dev/null; wtyczki powiadom_wtyczke')
grep -qx "Alfa: 1.0 (sprawdzony w kroku 1)." <<<"$out" && ok "W3a krok 4 po kroku 1" || zle "W3a: $out"
nowy; wtyczka a Alfa "1.0 1.1" tak; wtyczka b Beta "6.9 6.10"; echo "WSKAZOWKA='przebuduj: beta-build'" >>"$T/home/.config/cyrber-sweep/wtyczki.d/b.sh"
wtyczka c Gamma "3 3"
out=$(uruchom 'wtyczki powiadom_wtyczke; echo "RECZNE=$RECZNE"')
grep -qx "UWAGA: Alfa: dostępna wersja 1.1 (zainstalowana 1.0), zainstaluje ją pełny przebieg sweep." <<<"$out" &&
    grep -qx "UWAGA: Beta: 6.9 → 6.10, przebuduj: beta-build" <<<"$out" && grep -qx "Gamma: aktualny (3)." <<<"$out" &&
    grep -qx "RECZNE=2" <<<"$out" && [ ! -e "$T/aktualizacje" ] && ok "W3b krok 4 zgłasza bez instalacji" || zle "W3b: $out"

# W4. Root nie wczytuje wtyczek z ~.
nowy; wtyczka a Alfa "1 2" tak
out=$(uruchom 'id() { if [ "$*" = -u ]; then echo 0; else command id "$@"; fi; }; wtyczki aktualizuj_wtyczke; wtyczki powiadom_wtyczke')
[ ! -e "$T/wczytana-a" ] && [ ! -e "$T/aktualizacje" ] && ok "W4 root bez wtyczek" || zle "W4 root wczytał wtyczkę: $out"

# W5. Plik bez NAZWA albo bez wtyczka_wersje: błąd, bez wywołań.
nowy; echo 'wtyczka_wersje() { echo "1 2"; }' >"$T/home/.config/cyrber-sweep/wtyczki.d/a.sh"
out=$(uruchom 'wtyczki aktualizuj_wtyczke; printf "BLAD:%s\n" "${BLEDY[@]}"')
grep -q "BLAD:wtyczka a.sh" <<<"$out" && ok "W5 niepełna wtyczka zgłoszona" || zle "W5: $out"

# W6. Krok 5: pakiety wtyczek i POMIJANE_SPOZA_REPO nie są obce, reszta tak.
nowy; wtyczka a Alfa "1 1"; echo "PAKIET=alfa" >>"$T/home/.config/cyrber-sweep/wtyczki.d/a.sh"
echo "POMIJANE_SPOZA_REPO=czcionki" >"$T/home/.config/cyrber-sweep/config"
out=$(uruchom 'dnf() { printf "Extra packages\nalfa.x86_64 1 @c\nczcionki.noarch 1 @c\nobcy.x86_64 1 @c\n"; }; rpm() { echo 1; }
    raport_pakietow_spoza_repo; echo "OBCE=${OBCE_PAKIETY[*]}"')
grep -qx "OBCE=obcy" <<<"$out" && ok "W6 pakiety wtyczek i POMIJANE_SPOZA_REPO pominięte" || zle "W6: $out"

# W7. zainstaluj_rpm: suma się nie zgadza → bez dnf install i z kodem błędu; zgadza się → dnf install.
nowy; out=$(uruchom 'curl() { while [ "$1" != -o ]; do shift; done; echo rpm >"$2"; }; sudo() { echo "SUDO $*"; }
    zainstaluj_rpm Alfa https://x/alfa.rpm "$(printf "0%.0s" {1..64})"; echo "KOD=$?"
    zainstaluj_rpm Alfa https://x/alfa.rpm "$(echo rpm | sha256sum | cut -d" " -f1)"; echo "KOD=$?"')
[ "$(grep -c '^SUDO dnf install' <<<"$out")" = 1 ] && grep -qx "KOD=1" <<<"$out" && grep -qx "KOD=0" <<<"$out" &&
    ok "W7 zainstaluj_rpm sprawdza sumę" || zle "W7: $out"

# W8. Przykład z repo wczytuje się i ma NAZWA oraz wtyczka_wersje.
out=$(bash -c '. "$1"; [ -n "$NAZWA" ] && declare -F wtyczka_wersje >/dev/null && echo DOBRY' _ "$L/wtyczki/przyklad.sh" 2>&1)
[ "$out" = DOBRY ] && ok "W8 przykład wtyczki" || zle "W8: $out"

# W9. Wtyczka z samym hakiem kroku 2: hak działa, a kroki 1 i 4 ją pomijają bez błędu;
#     błąd haka trafia do podsumowania z nazwą wtyczki.
nowy; printf 'NAZWA=Narz\nwtyczka_narzedzia() { echo hak >>"$T/haki"; return 1; }\n' >"$T/home/.config/cyrber-sweep/wtyczki.d/a.sh"
out=$(uruchom 'wtyczki hak_wtyczki wtyczka_narzedzia; wtyczki aktualizuj_wtyczke; wtyczki powiadom_wtyczke; printf "BLAD:%s\n" "${BLEDY[@]}"')
[ "$(cat "$T/haki" 2>/dev/null)" = hak ] && [ "$(grep -c '^BLAD:.' <<<"$out")" = 1 ] && grep -q "BLAD:Narz (wtyczka_narzedzia)" <<<"$out" &&
    ok "W9 hak kroku 2" || zle "W9: $out"

exit $wynik
