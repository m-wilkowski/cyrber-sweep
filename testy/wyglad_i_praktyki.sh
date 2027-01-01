#!/bin/bash
# Testy rundy „wygląd wyniku i dobre praktyki”.
L=$(cd "$(dirname "$0")/.." && pwd); S=$(mktemp -d -t sweep-test.XXXXXX); trap 'rm -rf "$S"' EXIT; wynik=0
. "$L/testy/jezyk.sh"
# Konfiguracja i wtyczki z prawdziwego ~ nie mogą trafić do testów.
export XDG_CONFIG_HOME="$S/config"
ok() { echo "OK   $1"; }; zle() { echo "FAIL $1"; wynik=1; }
nowy() { T=$(mktemp -d "$S/t.XXXX"); export T; }
uruchom() {
    bash -c 'unset GITHUB_TOKEN; export LOG=$T/log PODSUMOWANIE=$T/pods KATALOG_LOGOW=$T HISTORIA_SIECI=$T/siec.csv
        TAK=(); OFFLINE=${OFFLINE:-0}; set -u; for m in '"$L"'/*.sh; do . "$m"; done; '"$1" 2>&1
}

# W1. Krok 2: zmiana wersji jako ↑, narzędzia bez zmian w jednej linii, wyjście polecenia w logu.
nowy; mkdir "$T/bin"; printf '#!/bin/sh\n[ "$1" = --version ] && cat %s/wer || { echo "pobieram..."; echo 2.0.1 > %s/wer; }\n' "$T" "$T" >"$T/bin/narz"
printf '#!/bin/sh\n[ "$1" = --version ] && echo "stale 1.0" || echo "nic nowego"\n' >"$T/bin/stale"; chmod +x "$T"/bin/*; echo 2.0.0 >"$T/wer"
out=$(PATH=$T/bin:$PATH uruchom 'aktualizuj narz narz update; aktualizuj stale stale update; podsumuj_narzedzia')
grep -q '↑ narz.*2.0.0 → 2.0.1' <<<"$out" && ok "W1a zmiana wersji pokazana" || zle "W1a brak „2.0.0 → 2.0.1”"
grep -q 'bez zmian.*stale' <<<"$out" && ! grep -q -- '-- stale update' <<<"$out" && ok "W1b bez zmian w jednej linii" || zle "W1b nagłówki zamiast jednej linii"
grep -q 'pobieram' <<<"$out" && zle "W1c wyjście polecenia na ekranie" || { grep -q pobieram "$T/log" && ok "W1c wyjście w logu" || zle "W1c wyjście zginęło"; }

# W2. Worktree z otwartym PR: jedna linia zbiorcza zamiast listy.
nowy; out=$(uruchom 'lista_worktree() { printf "%s\n" /tmp /var; }; stan_worktree() { WT_STAN=w_toku; WT_GALAZ=g; WT_OPIS="#1 open"; }; du() { echo "1 x"; }; raport_worktree')
[ "$(grep -c 'open)' <<<"$out")" = 0 ] && grep -q '2 w toku' <<<"$out" && ok "W2 worktree zwinięte" || zle "W2 worktree wypisane pojedynczo"

# W3. Znane odmowy SELinux w jednej linii.
nowy; out=$(uruchom 'getenforce() { echo Enforcing; }; journalctl() { echo "audit: avc:  denied { sigkill } comm=\"pasta.avx2\" scontext=u:r:pasta_t:s0 tcontext=u:r:unconfined_t:s0"; }; kontrola_selinux')
[ "$(grep -c . <<<"$out")" -le 3 ] && grep -q 'znanych' <<<"$out" && ok "W3 SELinux zwinięty" || zle "W3 SELinux: $(grep -c . <<<"$out") linii"

# W4. Lista błędów w logu, bez zbędnej linii „Czas:”.
nowy; uruchom 'BLEDY=("coś padło"); TYLKO_STAN=0; TYLKO_SIEC=0; pokaz_podsumowanie' >/dev/null
grep -q 'coś padło' "$T/log" && ! grep -q '^Czas:' "$T/log" && ok "W4 błędy w logu" || zle "W4 log bez listy błędów"

# W5. Spóźniony serwer: jedna linia zamiast trzech.
nowy; out=$(uruchom 'sudo() { :; }; curl() { echo "<hash type=\"sha256\">$(printf "a%.0s" {1..64})</hash>"; }; swieze_metadane_dnf')
[ "$(grep -c 'metadane' <<<"$out")" = 1 ] && ok "W5 metadane jedną linią" || zle "W5 metadane: $(grep -c metadane <<<"$out") linii"

# W6. Do ręcznej bez zadań: jedna linia.
nowy; out=$(uruchom 'raport_fedory() { echo "Fedora: 45 to najnowsze wydanie."; }; raport_pythona() { :; }; raport_rustup() { :; }
    powiadom_go() { :; }; CZASY=(); raport_recznych')
[ "$(grep -c . <<<"$out")" = 1 ] && ok "W6 do ręcznej jedną linią" || zle "W6 do ręcznej: $(grep -c . <<<"$out") linii"

# P1. Bateria poniżej 30% bez zasilacza: krok 1 pominięty przed migawką.
nowy; mkdir -p "$T/AC" "$T/BAT0"; echo 0 >"$T/AC/online"; echo 12 >"$T/BAT0/capacity"
out=$(uruchom 'ZASILANIE=$T; sudo() { echo "SUDO $*"; }; swieze_metadane_dnf() { :; }; aktualizuj_flatpaki() { :; }; fwupdmgr() { :; }; flatpak() { :; }; dnf() { :; }; aktualizuj_system')
grep -q 'SUDO snapper' <<<"$out" && zle "P1 krok 1 ruszył na baterii 12%" || { grep -q 'bateria 12%' <<<"$out" && ok "P1 bateria chroni krok 1" || zle "P1 brak komunikatu o baterii"; }

# P2. --offline: dnf upgrade --offline zamiast na żywo.
nowy; mkdir -p "$T/AC"; echo 1 >"$T/AC/online"
out=$(OFFLINE=1 uruchom 'ZASILANIE=$T; sudo() { echo "SUDO $*"; }; swieze_metadane_dnf() { :; }; aktualizuj_flatpaki() { :; }; fwupdmgr() { :; }; flatpak() { :; }; dnf() { :; }; aktualizuj_system')
grep -q 'SUDO dnf upgrade --offline' <<<"$out" && ok "P2 --offline" || zle "P2 brak dnf upgrade --offline"

# P3. Scrub btrfs: stary albo z błędami to uwaga. Datę atrapa podaje po angielsku jak prawdziwy btrfs,
#     bo date -d nie czyta nazw dni i miesięcy z polskiego locale.
nowy; out=$(uruchom 'lsblk() { :; }; sudo() { "$@"; }; btrfs() { case "$1" in device) ;; scrub) printf "Scrub started:    %s\nStatus:           finished\nError summary:    csum=2\n" "$(LC_ALL=C date -d "-50 days" "+%a %b %e %T %Y")" ;; esac; }; raport_dyskow')
grep -q 'UWAGA: btrfs scrub' <<<"$out" && grep -qP '^uwaga\tZdrowie\t.*scrub' "$T/pods" && ok "P3 scrub z błędami zgłoszony" || zle "P3 scrub nie sprawdzony"

# P4. HSI: uwaga tylko przy zmianie poziomu.
nowy; echo 'HSI:1' >"$T/hsi.ostatnio"
out=$(uruchom 'fwupdmgr() { echo "Host Security ID: HSI:1! (v2.0)"; }; kontrola_hsi')
grep -q 'HSI:1' <<<"$out" || zle "P4a brak poziomu HSI: $out"
grep -q UWAGA <<<"$out" && zle "P4a HSI bez zmiany daje uwagę" || ok "P4a HSI bez zmiany cicho"
out=$(uruchom 'fwupdmgr() { echo "Host Security ID: HSI:0! (v2.0)"; }; kontrola_hsi')
grep -q 'UWAGA.*HSI:1.*HSI:0' <<<"$out" && ok "P4b zmiana HSI zgłoszona" || zle "P4b zmiana HSI bez uwagi"

# P5. restic check: błąd sprawdzenia i brak sprawdzenia od 2 tygodni to uwaga.
nowy; mkdir -p "$T/home/.config/systemd/user" "$T/home/.local/state"; touch "$T/home/.config/systemd/user/backup-restic.service"
echo "$(date -d '-20 days' +%s) 0" >"$T/home/.local/state/restic-check"
out=$(HOME=$T/home uruchom 'UID_WLASCICIELA=1000; journalctl() { echo "$(date +%s).0 host backup: Kopia zakończona (kod 0)"; }; systemctl_uz() { :; }; kontrola_kopii')
grep -q 'UWAGA.*sprawdzenie' <<<"$out" && grep -qP '^uwaga\tKopia\t' "$T/pods" && ok "P5a stare sprawdzenie restic zgłoszone" || zle "P5a stare sprawdzenie restic ciche"
nowy; mkdir -p "$T/home/.config/systemd/user" "$T/home/.local/state"; touch "$T/home/.config/systemd/user/backup-restic.service"
echo "$(date +%s) 1" >"$T/home/.local/state/restic-check"
out=$(HOME=$T/home uruchom 'UID_WLASCICIELA=1000; journalctl() { echo "$(date +%s).0 host backup: Kopia zakończona (kod 0)"; }; systemctl_uz() { :; }; kontrola_kopii')
grep -qP '^uwaga\tKopia' "$T/pods" && ok "P5b błąd restic check w podsumowaniu" || zle "P5b błąd restic check bez uwagi"

# P6. Bez snappera z konfiguracją root krok 1 idzie dalej bez migawki, z informacją w kroku.
nowy; mkdir -p "$T/AC"; echo 1 >"$T/AC/online"
out=$(uruchom 'ZASILANIE=$T; sudo() { [ "$1" = snapper ] && return 1; echo "SUDO $*"; }; swieze_metadane_dnf() { :; }; aktualizuj_flatpaki() { :; }; fwupdmgr() { :; }; flatpak() { :; }; dnf() { :; }; aktualizuj_system; echo "PRE=${MIGAWKA_PRE:-brak}"')
grep -q 'SUDO dnf upgrade' <<<"$out" && grep -q 'bez migawek' <<<"$out" && grep -qx 'PRE=brak' <<<"$out" &&
    ok "P6 krok 1 bez snappera" || zle "P6 krok 1 bez snappera: $out"

# P7. Bez migawki pre krok 3 nie zakłada migawki post i nie zgłasza błędu.
nowy; out=$(uruchom 'sudo() { echo "SUDO $*"; }; BLEDY=(); MIGAWKA_PRE=""; migawka_post; echo "BLEDY=${#BLEDY[@]}"')
! grep -q 'SUDO snapper' <<<"$out" && grep -qx 'BLEDY=0' <<<"$out" && ok "P7 bez migawki post" || zle "P7: $out"
nowy; out=$(uruchom 'sudo() { echo 42; }; BLEDY=(); MIGAWKA_PRE=41; migawka_post; echo "POST=$MIGAWKA_POST"')
grep -qx 'POST=42' <<<"$out" && ok "P7b migawka post po pre" || zle "P7b: $out"

# P8. Krok 4: brak snappera to uwaga z przyczyną, a nie „brak migawek”.
nowy; out=$(uruchom 'sudo() { [ "$1" = snapper ] && return 1; }; kontrola_migawek')
grep -q 'UWAGA: brak snappera z konfiguracją root' <<<"$out" && grep -qP '^uwaga\tBezpieczeństwo' "$T/pods" &&
    ok "P8 krok 4 zgłasza brak snappera" || zle "P8: $out"

# W20. Wygląd na świeżej Fedorze (VM 29.11.2026).
# a) Nagłówek migawek w języku interfejsu.
nowy; out=$(JEZYK=en uruchom 'ma_snappera() { false; }; kontrola_migawek')
grep -q -- '-- Snapshots:' <<<"$out" && ! grep -q Migawki <<<"$out" && ok "W20a migawki po angielsku" || zle "W20a: $out"
# b) Karta wirtualna podaje prędkość -1 i duplex unknown: to brak danych, nie „-1 Mb/s”.
nowy; out=$(uruchom 'cat() { case $1 in */speed) echo -1 ;; */duplex) echo unknown ;; esac; }; opis_kabla ens3; echo "$krotko|$opis"')
[ "$out" = "kabel|kabel" ] && ok "W20b karta wirtualna bez -1 Mb/s" || zle "W20b: $out"
# c) Bez worktree i bez cache nagłówek mówi „brak”, a nie zostaje pusty.
nowy; mkdir -p "$T/dom"; out=$(HOME=$T/dom uruchom 'lista_worktree() { :; }; raport_worktree; raport_pamieci_podrecznej')
[ "$out" = "$(printf -- '-- Worktree gita: brak\n-- Największa pamięć podręczna: brak')" ] && ok "W20c puste sekcje z „brak”" || zle "W20c: $out"
# d) Etykieta dłuższa niż 12 znaków („Bezpieczeństwo”) poszerza kolumnę w tekście i w fastfetch,
#    zamiast rozjeżdżać ją albo sklejać z treścią.
nowy; printf 'uwaga\tBezpieczeństwo\tzapora\nok\tSystem\tdnf\n' >"$T/pods"
out=$(uruchom 'wyniki_tekstem')
kolumny=$(LC_ALL=C.UTF-8 awk '{ print index($0, "zapora") + index($0, "dnf") }' <<<"$out" | sort -u | wc -l)
ff=$(uruchom 'fastfetch() { command cat "$2"; }; obraz_maszyny() { printf "Dysk\t1 GB\n"; }; podsumowanie_fastfetch')
[ "$kolumny" = 1 ] && grep -q 'Bezpieczeństwo zapora' <<<"$ff" && grep -q 'System         dnf' <<<"$ff" &&
    grep -q '  Dysk           {#}1 GB' <<<"$ff" && ok "W20d długa etykieta wyrównana" || zle "W20d: $out $(grep -E 'zapora|dnf|Dysk' <<<"$ff")"

# W21. Pomiar sieci z bieżącego przebiegu w obrazie maszyny, jasnym tekstem (04.12.2026: szary wiersz ✓ ginął).
nowy; printf 'data;x\n%s;wired;0.6;7.797;0;11;562;302;mac\n' "$(date '+%F %H:%M')" >"$T/siec.csv"
out=$(uruchom 'nmcli() { echo "wired:802-3-ethernet:enp1s0"; }; obraz_maszyny' | grep '^Sieć')
grep -q '↓ 562 ↑ 302 Mb/s · ping 7,8 ms' <<<"$out" && ok "W21a pomiar w obrazie maszyny" || zle "W21a: $out"
nowy; printf 'data;x\n2026-01-01 10:00;wired;0.6;7.797;0;11;562;302;mac\n' >"$T/siec.csv"
out=$(uruchom 'nmcli() { echo "wired:802-3-ethernet:enp1s0"; }; obraz_maszyny' | grep '^Sieć')
grep -q 'wired' <<<"$out" || zle "W21b brak wiersza Sieć: $out"
grep -q '↓' <<<"$out" && zle "W21b stary pomiar w obrazie maszyny: $out" || ok "W21b bez pomiaru z innego przebiegu"

# W22. Krok 3 zapisuje czas swoich części, jak kroki 1 i 4 (05.12.2026: sprzątanie trwało 5 min 36 s
#      zamiast 1 min 25 s i z logu nie dało się odczytać, która część). Atrapa rozmiaru śpi 2 × 0,3 s.
nowy; mkdir -p "$T/dom"; out=$(HOME=$T/dom uruchom 'wolne_miejsce() { echo 0; }; rozmiar_sprzatanych() { sleep 0.3; echo 0; }
    ostatnia_transakcja_dnf() { echo 1; }; sudo() { :; }; usun_nieuzywane_flatpaki() { :; }; migawka_post() { :; }; cicho() { :; }
    w_tle() { :; }; czysc_npx() { :; }; wtyczki() { :; }; czysc_pythony_uv() { :; }; czysc_kopie_sweep() { :; }; czysc_klucze_i_repo() { :; }
    czysc_worktree() { :; }; czysc_pozostalosci() { HIGIENA_KWARANTANNA=0 HIGIENA_BAJTY=0; }; czysc_docker() { DOCKER_ZWOLNIONE=0; }
    sprzatanie')
grep -qE '^-- Czas kroku: .*rozmiary 0,[6-9] s' "$T/log" && grep -qE '^-- Czas kroku: .*higiena [0-9]+,[0-9] s.*docker [0-9]+,[0-9] s' "$T/log" && ok "W22 czasy części kroku 3 w logu" || zle "W22: $(grep 'Czas kroku' "$T/log") | $out"
# W22b. Sprawdzanie worktree ma własny czas: 22.12.2026 „stare wersje 43,3 s” obejmowały też
#       sprawdzanie ponad 80 worktree. Atrapa czysc_worktree śpi 0,5 s.
nowy; mkdir -p "$T/dom"; out=$(HOME=$T/dom uruchom 'wolne_miejsce() { echo 0; }; rozmiar_sprzatanych() { echo 0; }
    ostatnia_transakcja_dnf() { echo 1; }; sudo() { :; }; usun_nieuzywane_flatpaki() { :; }; migawka_post() { :; }; cicho() { :; }
    w_tle() { :; }; czysc_npx() { :; }; wtyczki() { :; }; czysc_pythony_uv() { :; }; czysc_kopie_sweep() { :; }; czysc_klucze_i_repo() { :; }
    czysc_worktree() { sleep 0.5; }; czysc_pozostalosci() { HIGIENA_KWARANTANNA=0 HIGIENA_BAJTY=0; }; czysc_docker() { DOCKER_ZWOLNIONE=0; }
    sprzatanie')
grep -qE '^-- Czas kroku: .*stare wersje 0,[0-4] s, worktree 0,[5-9] s' "$T/log" && ok "W22b czas worktree osobno" || zle "W22b: $(grep 'Czas kroku' "$T/log") | $out"

# W23. Krok 3: wiersz „worktree” stoi w logu przed listą usuniętych katalogów, a ich rozmiar wchodzi
#      do zwolnionego miejsca (17.12.2026: katalog 897 MB nad nagłówkiem i „zwolnione 400 MB” bez niego).
nowy; mkdir -p "$T/dom" "$T/wt-stary"; head -c 3000000 /dev/zero >"$T/wt-stary/plik"
out=$(HOME=$T/dom uruchom 'wolne_miejsce() { echo 0; }; rozmiar_sprzatanych() { echo 0; }
    ostatnia_transakcja_dnf() { echo 1; }; sudo() { :; }; usun_nieuzywane_flatpaki() { :; }; migawka_post() { :; }; cicho() { :; }
    w_tle() { :; }; czysc_npx() { :; }; wtyczki() { :; }; czysc_pythony_uv() { :; }; czysc_kopie_sweep() { :; }; czysc_klucze_i_repo() { :; }
    czysc_pozostalosci() { HIGIENA_KWARANTANNA=0 HIGIENA_BAJTY=0; }; czysc_docker() { DOCKER_ZWOLNIONE=0; }
    lista_worktree() { echo "$T/wt-stary"; }; stan_worktree() { WT_STAN=zbedny WT_OPIS="!413 merged" WT_REPO=$T WT_GALAZ=""; }; git() { :; }
    do_logu sprzatanie')
grep -A1 '✕ worktree' "$T/log" | grep -q 'wt-stary' && ok "W23a lista worktree pod wierszem kroku" || zle "W23a: $(grep -B1 -A1 'wt-stary' "$T/log")"
grep -q 'zwolnione 2 MB' "$T/pods" && ok "W23b worktree w zwolnionym miejscu" || zle "W23b: $(cat "$T/pods")"

# W24. Krok 5: worktree z otwartym PR/MR i samymi plikami ignorowanymi liczy się do „w toku z otwartym PR/MR”
#      (17.12.2026: 67 zamiast 76, bo 9 takich szło osobnymi wierszami).
nowy; mkdir -p "$T/a" "$T/b"
out=$(uruchom 'lista_worktree() { printf "%s\n" "$T/a" "$T/b"; }; du() { echo 1; }
    stan_worktree() { WT_SERWER=""; WT_GALAZ=x; if [ "$1" = "$T/a" ]; then WT_STAN=w_toku WT_OPIS="!1 open"; else WT_STAN=zmiany WT_OPIS="pliki ignorowane: _build/, !2 open"; fi; }
    raport_worktree')
grep -q '2 w toku z otwartym PR/MR' <<<"$out" && ! grep -q '_build' <<<"$out" && ok "W24 pliki ignorowane przy otwartym PR w liczniku" || zle "W24: $out"

# W25. Krok 2: npm install -g i cargo install podają wynik jak inne narzędzia (17.12.2026: po
#      „-- npm install -g wrangler@4.175.0” nie było wiersza ani w „↑”, ani w „bez zmian”).
nowy; mkdir -p "$T/npm/lib/node_modules"
out=$(NPM_PREFIX=$T/npm uruchom 'npm_do_aktualizacji() { echo wrangler@4.175.0; }; npm() { :; }; NPM_PREFIX=$T/npm; aktualizuj_npm
    cargo_do_aktualizacji() { echo ripgrep; }; cargo() { :; }; aktualizuj_cargo')
grep -q '↑ npm.*wrangler@4.175.0' <<<"$out" && ok "W25a wynik npm install" || zle "W25a: $out"
grep -q '↑ cargo.*ripgrep' <<<"$out" && ok "W25b wynik cargo install" || zle "W25b: $out"

# W26. Krok 2: uv tool upgrade zostawia narzędzie na starej wersji bez extra z instalacji i tylko
#      ostrzega w logu (markitdown[all] stał na 0.0.2 w 15 przebiegach), więc podsumowanie ma uwagę z poleceniem.
nowy; out=$(uruchom 'uv() { [ "$*" = "tool upgrade --all" ] && echo "warning: The package \`markitdown==0.0.2\` does not have an extra named \`all\`"; }
    krok_narzedzi() { :; }; aktualizuj uv uv tool upgrade --all; uwagi_uv_tool')
grep -qP "^uwaga\tNarzędzia\t.*markitdown.*0\.0\.2.*all\t.*\tuv tool install --force 'markitdown\[all\]>0\.0\.2'$" "$T/pods" && ok "W26 uwaga o narzędziu uv bez extra" || zle "W26: $out | $(cat "$T/pods" 2>/dev/null)"

# W27. Krok 5: worktree pokazane osobno (bez PR, zmiany, commity tylko lokalnie) mają liczbę w podsumowaniu
#      (17.12.2026 trzy takie stały tylko w kroku 5), a obie liczby sumują się do wszystkich worktree
#      (22.12.2026 „w toku: 83, 4 do sprawdzenia” przy 79 w toku w kroku 5).
nowy; mkdir -p "$T/a" "$T/b"
out=$(uruchom 'lista_worktree() { printf "%s\n" "$T/a" "$T/b"; }; du() { echo 1; }
    stan_worktree() { WT_SERWER=""; WT_GALAZ=x; if [ "$1" = "$T/a" ]; then WT_STAN=w_toku WT_OPIS="!1 open"; else WT_STAN=w_toku WT_OPIS="bez PR"; fi; }
    for f in zapisz_uzycie raport_aplikacji raport_danych_flatpak raport_pakietow_spoza_repo raport_bez_aktualizacji raport_osieroconych \
        raport_starych_kopii raport_martwych_jednostek raport_kluczy_i_repo raport_obrazow_podman raport_pustych_repo raport_wiszacych \
        raport_pamieci_podrecznej; do eval "$f() { :; }"; done
    BEZ_AKTUALIZACJI=() OSIEROCONE=() STARE_KOPIE=() MARTWE_JEDNOSTKI=() STARE_KLUCZE=() STARE_REPO=() NIEUZYWANE_OBRAZY=()
    POZOSTALOSCI_FLATPAK=() PUSTE_REPO=() OBCE_PAKIETY=(); krok_nieuzywanych')
grep -qP '^ok\tNieużywane\t.*worktree: 1 w toku, 1 do sprawdzenia w kroku 5' "$T/pods" && ok "W27 worktree do sprawdzenia w podsumowaniu" || zle "W27: $out | $(cat "$T/pods" 2>/dev/null)"

# W28. Uwaga o pominiętych wtyczkach (przebieg z timera jako root) idzie do logu po wierszach
#      sekcji „Aktualizacje do zrobienia ręcznie”, a nie między nagłówkiem a „Nic do zrobienia”
#      (22.12.2026 rozrywała sekcję co rano).
nowy; mkdir -p "$T/wtyczki"; out=$(uruchom 'KATALOG_WTYCZEK=$T/wtyczki; id() { [ "$*" = -u ] && echo 0 || command id "$@"; }
    raport_fedory() { echo "Fedora: 45 to najnowsze wydanie."; }; raport_dnf() { :; }; raport_pythona() { :; }; raport_rustup() { :; }
    powiadom_go() { :; }; CZASY=(); raport_recznych')
w=$(grep -n 'pominięte' "$T/log" | cut -d: -f1); n=$(grep -n 'Nic do zrobienia' "$T/log" | cut -d: -f1); f=$(grep -n 'Fedora: 45' "$T/log" | cut -d: -f1)
[ -n "$w" ] && [ -n "$f" ] && [ "$w" -gt "$f" ] && ok "W28 pominięte wtyczki po sekcji w logu" || zle "W28 ($w/$n/$f): $(cat "$T/log")"

# W30. Krok 5 liczy pamięć podręczną po cztery katalogi naraz (22.12.2026 ta sekcja zajęła 16 s) i pokazuje
#      największe od góry. Atrapa du śpi 0,5 s na katalog, więc cztery po kolei to ponad 2 s.
nowy; mkdir -p "$T/bin" "$T/dom/.cache"/{a,b,c,d}
printf '%s\n' '#!/bin/bash' 'shift; for k; do [ -d "$k" ] || continue; sleep 0.5; case $k in */b) echo "4194304 $k" ;; *) echo "1048576 $k" ;; esac; done' >"$T/bin/du"; chmod +x "$T/bin/du"
od=${EPOCHREALTIME//[.,]/}; out=$(HOME=$T/dom PATH=$T/bin:$PATH uruchom 'raport_pamieci_podrecznej'); czas=$(( (${EPOCHREALTIME//[.,]/} - od) / 1000 ))
[ "$(grep -c '~/.cache/' <<<"$out")" = 4 ] && sed -n 2p <<<"$out" | grep -q '4,0 GB  ~/.cache/b' && [ "$czas" -lt 1800 ] &&
    ok "W30 pamięć podręczna liczona równolegle" || zle "W30 ($czas ms): $out"

# W31. Krok 5 zapisuje w logu czas swoich najdłuższych części, jak kroki 1, 3 i 4 (22.12.2026 trwał 1 min 9 s
#      i z logu nie dało się odczytać, na czym), a na ekran tego wiersza nie daje.
nowy; mkdir -p "$T/dom"
out=$(HOME=$T/dom uruchom 'for f in zapisz_uzycie raport_aplikacji raport_danych_flatpak raport_pakietow_spoza_repo raport_bez_aktualizacji raport_osieroconych \
        raport_starych_kopii raport_martwych_jednostek raport_kluczy_i_repo raport_obrazow_podman raport_pustych_repo raport_wiszacych \
        raport_pamieci_podrecznej; do eval "$f() { :; }"; done; raport_worktree() { sleep 0.3; }; do_logu krok_nieuzywanych')
grep -qE '^-- Czas kroku: .*worktree 0,[3-9] s, pamięć podręczna 0,[0-9] s$' "$T/log" && ! grep -q 'Czas kroku' <<<"$out" &&
    ok "W31 czasy części kroku 5 w logu" || zle "W31: $(grep 'Czas kroku' "$T/log") | $out"

# W40. Rozmiary Podmana liczą się w tle, a krok 4 czyta gotowy wynik (26.12.2026: 103 s czekania w kroku 4).
nowy; od=${EPOCHREALTIME//[.,]/}
out=$(uruchom 'podman() { echo x >>"$T/podman"; sleep 1; echo "Images|1.5GB|0B (0%)"; }; command() { [ "$2" = podman ] || builtin command "$@"; }
    zmierz_kontenery podman; echo "PO=$(( (${EPOCHREALTIME//[.,]/} - '"$od"') / 1000 ))"; sleep 0.3; [ -s "$T/podman" ] && echo W_TLE; docker() { :; }; systemctl() { return 1; }; do_logu raport_kontenerow')
[ "$(sed -n 's/^PO=//p' <<<"$out")" -lt 900 ] && grep -q W_TLE <<<"$out" && grep -q 'podman: obrazy 1,5 GB' <<<"$out" && [ "$(wc -l <"$T/podman")" = 1 ] &&
    ok "W40 rozmiary kontenerów w tle" || zle "W40: $out"

# W41. dnf check liczy się w tle od końca dnf autoremove, a krok 4 czyta gotowy wynik, także z problemem
#      (01.01.2027: 39,5 s czekania w kroku 4). Plan go nie uruchamia, bo zapisałby znacznik.
krok3_i_4='wolne_miejsce() { echo 0; }; rozmiar_sprzatanych() { echo 0; }; sudo() { :; }
    ostatnia_transakcja_dnf() { echo 1; }; sudo_z_pytaniem() { echo autoremove >>"$T/kolejnosc"; }; usun_nieuzywane_flatpaki() { :; }; migawka_post() { :; }; cicho() { :; }
    czysc_npx() { :; }; wtyczki() { :; }; czysc_pythony_uv() { :; }; czysc_kopie_sweep() { :; }; czysc_klucze_i_repo() { :; }
    czysc_worktree() { sleep 1.5; }; czysc_pozostalosci() { HIGIENA_KWARANTANNA=0 HIGIENA_BAJTY=0; }; czysc_docker() { DOCKER_ZWOLNIONE=0; }
    dnf() { case "$*" in *check*) echo start >>"$T/kolejnosc"; sleep 0.3; echo "$WYNIK_DNF"; echo koniec >>"$T/kolejnosc" ;; esac; }
    sprzatanie; echo krok4 >>"$T/kolejnosc"; [ "${PLAN:-0}" = 1 ] || kontrola_zaleznosci; rm -rf "${POMIARY:-}"'
nowy; mkdir -p "$T/dom"; out=$(HOME=$T/dom WYNIK_DNF="" uruchom "$krok3_i_4")
[ "$(paste -sd' ' "$T/kolejnosc")" = "autoremove start koniec krok4" ] && grep -q 'dnf: zależności kompletne' <<<"$out" &&
    ok "W41a dnf check w tle po autoremove" || zle "W41a: $(paste -sd' ' "$T/kolejnosc")"
nowy; mkdir -p "$T/dom"; out=$(HOME=$T/dom WYNIK_DNF="pakiet-1.0 has missing requires of libbrak.so" uruchom "$krok3_i_4")
[ "$(paste -sd' ' "$T/kolejnosc")" = "autoremove start koniec krok4" ] && grep -q 'libbrak.so' <<<"$out" && [ ! -e "$T/dnf-check.ok" ] &&
    ok "W41b problem z tła w raporcie" || zle "W41b: $(paste -sd' ' "$T/kolejnosc") | $(grep libbrak <<<"$out")"
nowy; mkdir -p "$T/dom"; out=$(HOME=$T/dom WYNIK_DNF="" PLAN=1 uruchom "$krok3_i_4"); sleep 0.5
! grep -q start "$T/kolejnosc" && ok "W41c plan bez dnf check" || zle "W41c: $(paste -sd' ' "$T/kolejnosc")"

rm -rf "$S"/t.*; exit $wynik
