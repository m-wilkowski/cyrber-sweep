#!/bin/bash
# Język interfejsu: komplet tłumaczeń w komunikaty/pl.po, wybór języka (JEZYK, konfiguracja, locale)
# i znaczniki, po których logika rozpoznaje linie, w obu językach.
L=$(cd "$(dirname "$0")/.." && pwd); S=$(mktemp -d -t sweep-test.XXXXXX); trap 'rm -rf "$S"' EXIT; wynik=0
. "$L/testy/jezyk.sh"
export XDG_CONFIG_HOME="$S/config" XDG_STATE_HOME="$S/state"
ok() { echo "OK   $1"; }; zle() { echo "FAIL $1"; wynik=1; }
nowy() { T=$(mktemp -d "$S/t.XXXX"); export T; }
# uruchom KOD: moduły z plikami w $T, potem KOD; język z otoczenia wywołania.
uruchom() {
    bash -c 'export LOG=$T/log PODSUMOWANIE=$T/pods; set -u; for m in '"$L"'/*.sh; do . "$m"; done; '"$1" 2>&1
}

# J1. Każdy tekst z kodu ma polskie tłumaczenie, a pl.po nie trzyma tekstów, których w kodzie już nie ma.
# xgettext gubi w kodzie powłoki znaki spoza ASCII (z „a → b” robi „a  b”), więc tekst źródłowy ich nie ma.
xgettext_bledy=$(cd "$L" && xgettext --language=Shell --from-code=UTF-8 --omit-header --keyword --keyword=t:1 --keyword=tn:2,3 \
    --flag=t:1:sh-printf-format --flag=tn:2:sh-printf-format --flag=tn:3:sh-printf-format -o "$S/sweep.pot" sweep ./*.sh 2>&1 | grep -v '^vc-mtime:')
statystyka=$(msgfmt --check --statistics -o /dev/null "$L/komunikaty/pl.po" 2>&1); kod=$?
rozne=$(msgcomm --no-wrap --unique "$L/komunikaty/pl.po" "$S/sweep.pot" | grep '^msgid "..*')
[ $kod -eq 0 ] && [ -s "$S/sweep.pot" ] && [ -z "$xgettext_bledy" ] && ! grep -qE 'untranslated|fuzzy' <<<"$statystyka" && [ -z "$rozne" ] &&
    ok "J1 komplet tłumaczeń ($(grep -o '^[0-9]* translated' <<<"$statystyka"))" || zle "J1 ($kod): $xgettext_bledy $statystyka $rozne"

# J2. JEZYK=en: uwaga z kroku 4 po angielsku na ekranie i w podsumowaniu.
nowy; out=$(JEZYK=en uruchom 'systemctl() { [ "$1" = --failed ] && echo "foo.service loaded failed failed Foo"; }; systemctl_uz() { :; }; kontrola_uslug')
grep -q '^   WARNING: foo\.service' <<<"$out" && ! grep -q UWAGA <<<"$out" && grep -qP '^uwaga\tZdrowie\t.*foo\.service' "$T/pods" &&
    ok "J2 uwaga po angielsku trafia do podsumowania" || zle "J2: $out | $(cat "$T/pods" 2>/dev/null)"

# J3. Sekcja z jedną linią „None.” idzie w linii nagłówka także po angielsku.
nowy; out=$(JEZYK=en uruchom 'printf -- "-- Failed services:\n   %s\n" "$ZN_BRAK" | scal_brak')
[ "$out" = "-- Failed services: none" ] && ok "J3 brak w linii nagłówka po angielsku" || zle "J3: $out"

# J4. Bez JEZYK język idzie z locale: polskie po polsku, każde inne i C po angielsku.
out=$(env -u JEZYK LANG=pl_PL.UTF-8 LC_ALL= LC_MESSAGES= bash -c ". '$L/wspolne.sh'; echo \$JEZYK \$ZN_UWAGA")
[ "$out" = "pl UWAGA:" ] && ok "J4a locale pl_PL" || zle "J4a: $out"
out=$(env -u JEZYK LANG=de_DE.UTF-8 LC_ALL= LC_MESSAGES= bash -c ". '$L/wspolne.sh'; echo \$JEZYK \$ZN_UWAGA" 2>&1)
[ "$out" = "en WARNING:" ] && ok "J4b inne locale po angielsku, bez ostrzeżenia" || zle "J4b: $out"
out=$(env -u JEZYK -u LANG -u LC_ALL -u LC_MESSAGES bash -c ". '$L/wspolne.sh'; echo \$JEZYK")
[ "$out" = en ] && ok "J4c bez locale po angielsku" || zle "J4c: $out"

# J5. JEZYK w pliku konfiguracji wygrywa z locale, a JEZYK z otoczenia z plikiem.
mkdir -p "$S/config/cyrber-sweep"; echo JEZYK=pl >"$S/config/cyrber-sweep/config"
out=$(env -u JEZYK LANG=en_US.UTF-8 bash -c ". '$L/wspolne.sh'; echo \$JEZYK")
out2=$(JEZYK=en bash -c ". '$L/wspolne.sh'; echo \$JEZYK")
[ "$out" = pl ] && [ "$out2" = en ] && ok "J5 kolejność: otoczenie, plik, locale" || zle "J5: $out $out2"
# Język z błędnego wiersza nie obowiązuje, więc komunikat idzie po angielsku.
echo JEZYK=PL1 >"$S/config/cyrber-sweep/config"
out=$(env -u JEZYK bash "$L/sweep" --config 2>&1 </dev/null); kod=$?
[ $kod -eq 2 ] && grep -q "line 1: JEZYK" <<<"$out" && ok "J5b błędny JEZYK w pliku odrzucony" || zle "J5b ($kod): $out"
rm "$S/config/cyrber-sweep/config"

# J6. Jawny JEZYK bez tłumaczenia: ostrzeżenie na stderr i angielski.
out=$(JEZYK=xx bash -c ". '$L/wspolne.sh'; echo \$JEZYK" 2>&1)
grep -q "no translation.*xx" <<<"$out" && [ "$(tail -1 <<<"$out")" = en ] && ok "J6 brak tłumaczenia: ostrzeżenie i angielski" || zle "J6: $out"

# J7. tn odmienia liczebniki według Plural-Forms: trzy formy po polsku, dwie po angielsku.
mkdir -p "$S/odmiana/pl/LC_MESSAGES"
{ sed -n '/^msgid ""/,/^$/p' "$L/komunikaty/pl.po"
  printf 'msgid "%%d package"\nmsgid_plural "%%d packages"\nmsgstr[0] "%%d pakiet"\nmsgstr[1] "%%d pakiety"\nmsgstr[2] "%%d pakietów"\n'
} | msgfmt -o "$S/odmiana/pl/LC_MESSAGES/cyrber-sweep.mo" -
odmiany='for n in 1 2 5 12 22; do tn $n "%d package" "%d packages" $n; echo -n ,; done'
pl=$(TEXTDOMAINDIR=$S/odmiana bash -c ". '$L/wspolne.sh'; $odmiany"); en=$(JEZYK=en bash -c ". '$L/wspolne.sh'; $odmiany")
[ "$pl" = "1 pakiet,2 pakiety,5 pakietów,12 pakietów,22 pakiety," ] && [ "$en" = "1 package,2 packages,5 packages,12 packages,22 packages," ] &&
    ok "J7 odmiana liczebników" || zle "J7: $pl | $en"

# J8. Tłumaczenie to dane: $(...) w tekście z katalogu nie wykonuje się.
mkdir -p "$S/zly/pl/LC_MESSAGES"
{ sed -n '/^msgid ""/,/^$/p' "$L/komunikaty/pl.po"; printf 'msgid "None."\nmsgstr "$(touch %s/wykonane)"\n' "$S"; } |
    msgfmt -o "$S/zly/pl/LC_MESSAGES/cyrber-sweep.mo" -
out=$(TEXTDOMAINDIR=$S/zly bash -c ". '$L/wspolne.sh'; echo \"\$ZN_BRAK\"")
[ ! -e "$S/wykonane" ] && [ "$out" = "\$(touch $S/wykonane)" ] && ok "J8 tłumaczenie nie wykonuje kodu" || zle "J8: $out"

# polskie < TEKST: czy są polskie litery; w locale C grep porównywałby bajty, a te trafiają też w ramki.
polskie() { LC_ALL=C.UTF-8 grep -q '[ąćęłńóśźżĄĆĘŁŃÓŚŹŻ]'; }
# J9. --help w języku interfejsu: po angielsku angielskie opcje bez polskich liter, po polsku polskie.
en=$(JEZYK=en bash "$L/sweep" --help 2>&1); pl=$(bash "$L/sweep" --help 2>&1)
grep -q -- '--status' <<<"$en" && ! grep -q -- '--stan' <<<"$en" && ! polskie <<<"$en" &&
    grep -q '^Użycie:.*--stan' <<<"$pl" && ok "J9 --help w języku interfejsu" || zle "J9: $en | $pl"

# J10. Angielskie aliasy działają jak polskie opcje, nieznana opcja po angielsku.
nowy; a=$(HOME=$T bash "$L/sweep" --kwarantanna 2>&1); b=$(HOME=$T bash "$L/sweep" --quarantine 2>&1)
c=$(JEZYK=en HOME=$T bash "$L/sweep" --cokolwiek 2>&1); kod=$?
[ -n "$a" ] && [ "$a" = "$b" ] && [ $kod -eq 2 ] && [ "$c" = "Unknown option: --cokolwiek (see: sweep --help)" ] &&
    ok "J10 aliasy i nieznana opcja" || zle "J10 ($kod): $a | $b | $c"

# J11. Podsumowanie, baner i nagłówek kroku po angielsku: etykiety, panel, liczebnik, data ISO.
nowy; out=$(JEZYK=en uruchom 'TYLKO_STAN=1 TYLKO_SIEC=0; BLEDY=(x); wynik uwaga Zdrowie "disk full"; wynik ok Sieć "cable"
    baner "$(t "status only")" plan; krok "4/6 $(t Checks)" "$(t "security, health, dependencies, network, manual updates")"; pokaz_podsumowanie')
grep -q 'Health.*disk full' <<<"$out" && grep -q '✓ Network' <<<"$out" && grep -q 'Needs attention' <<<"$out" &&
    grep -q '1 error, list' <<<"$out" && grep -qE 'Sweep · [A-Z][a-z]+day, [0-9]{4}-[0-9]{2}-[0-9]{2}' <<<"$out" &&
    ! grep -q 'Cyrber Sweep' <<<"$out" && grep -qE '^Run: [0-9]{4}-[0-9]{2}-[0-9]{2} ' <<<"$out" && grep -q '━━ Checks' <<<"$out" && ! polskie <<<"$out" &&
    ok "J11 podsumowanie po angielsku" || zle "J11: $out"

# J12. Znak dziesiętny: po polsku przecinek, po angielsku kropka.
pl=$(bash -c ". '$L/wspolne.sh'; gb 1610612736 1"); en=$(JEZYK=en bash -c ". '$L/wspolne.sh'; gb 1610612736 1")
[ "$pl" = "1,5" ] && [ "$en" = "1.5" ] && ok "J12 znak dziesiętny" || zle "J12: $pl $en"

# J13. Kroki 1 i 2 po angielsku: flatpak (z odmianą liczebnika), pominięte narzędzia z datą ISO, wersja wtyczki.
nowy; out=$(JEZYK=en uruchom 'flatpak() { [ "$1" = remote-ls ] && printf "a\nb\n"; return 0; }; SYSTEM_OPIS=dnf; aktualizuj_flatpaki; echo "$SYSTEM_OPIS"
    WSZYSTKO=0 ZNACZNIK_NARZEDZI=$T/znacznik; touch "$ZNACZNIK_NARZEDZI"; krok_narzedzi
    NAZWA=prog; declare -A SPRAWDZONE_WTYCZKI=(); wtyczka_wersje() { echo "1.0 2.0"; }; wtyczka_aktualizuj() { :; }; RECZNE=0; powiadom_wtyczke')
grep -q 'flatpak: 2 updates' <<<"$out" && grep -qE -- '-- skipped: checked [0-9]{4}-[0-9]{2}-[0-9]{2}, ' <<<"$out" &&
    grep -qP '^ok\tNarzędzia\tchecked ' "$T/pods" && grep -q 'WARNING: prog: version 2.0 available (installed 1.0), a full sweep run' <<<"$out" &&
    ! polskie <<<"$out" && ok "J13 kroki 1 i 2 po angielsku" || zle "J13: $out"

# J14. Krok 3 i kwarantanna po angielsku: stary cache idzie do kwarantanny, lista z datą ISO, przywracanie.
nowy; mkdir -p "$T/home/.cache/stary"; touch -d '120 days ago' "$T/home/.cache/stary" "$T/home/.cache"
out=$(JEZYK=en HOME=$T/home KWARANTANNA=$T/home/.local/share/cyrber-sweep/kwarantanna uruchom 'czysc_pozostalosci')
lista=$(env -u XDG_STATE_HOME JEZYK=en HOME=$T/home bash "$L/sweep" --quarantine 2>&1)
brak=$(env -u XDG_STATE_HOME JEZYK=en HOME=$T/home bash "$L/sweep" --restore "$T/home/nic" 2>&1)
grep -q 'cache unused for 90 days' <<<"$out" && grep -q '^Quarantine' <<<"$lista" && grep -qE 'goes away [0-9]{4}-[0-9]{2}-[0-9]{2}' <<<"$lista" &&
    grep -q 'Restore: sweep --restore' <<<"$lista" && grep -q 'Not in quarantine' <<<"$brak" && ! polskie <<<"$out$lista$brak" &&
    ok "J14 krok 3 i kwarantanna po angielsku" || zle "J14: $out | $lista | $brak"

# J15. Krok 4 po angielsku: usługi, SMART i kontenery z liczbą z kropką, uwagi w podsumowaniu.
nowy; out=$(JEZYK=en uruchom 'systemctl() { [ "$1" = --failed ] && echo "foo.service loaded failed failed Foo"; [ "$1" = is-active ] && return 0; }
    systemctl_uz() { :; }; kontrola_uslug
    lsblk() { echo "nvme0n1 disk"; }; sudo() { "$@"; }; btrfs() { :; }
    smartctl() { [ "$1" = -H ] && echo "SMART overall-health self-assessment test result: PASSED"; [ "$1" = -A ] && echo "Percentage Used: 85%"; }; raport_dyskow
    getenforce() { echo Enforcing; }; journalctl() { :; }; kontrola_selinux
    docker() { echo "Images|1.489GB|499.3MB (34%)"; }; podman() { :; }; raport_kontenerow')
grep -q 'WARNING: foo.service failed' <<<"$out" && grep -q 'SMART test PASSED, wear 85%' <<<"$out" && grep -q 'wear 85%, time to plan' <<<"$out" &&
    grep -q 'images 1.489 GB (reclaimable 499.3 MB)' <<<"$out" && grep -qP '^uwaga\tZdrowie\t.*wear 85%, step 4' "$T/pods" && ! polskie <<<"$out" &&
    ok "J15 krok 4 po angielsku" || zle "J15: $out | $(cat "$T/pods")"

# J16. Sieć po angielsku: powód zerwania, liczba z kropką, data zerwań w formacie dnia języka.
nowy; out=$(JEZYK=en uruchom 'opis_powodu carrier-changed; echo; liczba 7.94
    journalctl() { echo "2026-11-27T12:12:00+01:00 host NetworkManager: device (wlp1s0): state change: activated -> failed (reason '"'"'no-secrets'"'"', managed-type: full)"; }; zerwania_sieci')
pl=$(uruchom 'liczba 7.94')
[ "$(sed -n 1p <<<"$out")" = "cable unplugged" ] && [ "$(sed -n 2p <<<"$out")" = 7.9 ] && grep -q '^1 no-secrets 11-27 12:12$' <<<"$out" && [ "$pl" = "7,9" ] &&
    ok "J16 sieć po angielsku" || zle "J16: $out | $pl"

# J17. Kroki 5 i 6 po angielsku: obrazy Podmana, propozycja z dowodem, podsumowanie kroku 5.
nowy; out=$(JEZYK=en uruchom 'podman() { case $1 in ps) ;; images) printf "bbb docker.io/library/inny:2 1GB 2 weeks ago\n" ;; esac; }
    raport_obrazow_podman; PROPOZYCJE=(); propozycja "$(t "empty the trash")" "$(t "the trash takes %s GB" 3)" "gio trash --empty"')
grep -q -- '-- Podman images without a container:' <<<"$out" && grep -q 'Removing one: podman rmi NAME:TAG' <<<"$out" &&
    grep -q '^SUGGESTION: empty the trash' <<<"$out" && grep -q 'Evidence: the trash takes 3 GB' <<<"$out" && grep -q 'How: gio trash' <<<"$out" &&
    ! polskie <<<"$out" && ok "J17 kroki 5 i 6 po angielsku" || zle "J17: $out"

# J18. Stan scalonego PR-a przy worktree z innym HEAD idzie w języku interfejsu, a nie jako „merged” z gh.
nowy; git init -q "$T/repo"; git -C "$T/repo" -c user.name=t -c user.email=t@t commit -q --allow-empty -m a
git -C "$T/repo" remote add origin https://github.com/przyklad/repo.git; git -C "$T/repo" worktree add -q -b zadanie "$T/wt" 2>/dev/null
stan='gh() { printf "merged\tzadanie\t%s\t#7\n" 0000000; }; stan_worktree "$T/wt"; echo "$WT_STAN|$WT_OPIS"'
pl=$(uruchom "$stan"); en=$(JEZYK=en uruchom "$stan")
[ "$pl" = "w_toku|#7 scalony, ale HEAD inny niż w PR" ] && [ "$en" = "w_toku|#7 merged, but HEAD differs from the PR" ] &&
    ok "J18 scalony PR z innym HEAD w języku interfejsu" || zle "J18: $pl | $en"

# J19. --pomin=LISTA (--skip=) wyłącza wybrane kroki 1-3, nazwy po polsku i angielsku, nieznany krok
#      kończy się kodem 2 jeszcze przed sudo.
nowy; out=$(uruchom 'dodaj_pominiete tools,sprzatanie && pominiety narzedzia && pominiety sprzatanie && ! pominiety system && echo TAK')
c=$(JEZYK=en HOME=$T bash "$L/sweep" --skip=kawa 2>&1); kod=$?
p=$(HOME=$T bash "$L/sweep" --help 2>&1)
[ "$out" = TAK ] && [ $kod -eq 2 ] && [ "$c" = "Unknown step: kawa (steps: system, tools, cleanup)" ] && grep -q -- '--pomin=' <<<"$p" &&
    ok "J19 --pomin i --skip" || zle "J19 ($kod): $out | $c | $(grep -c -- --pomin <<<"$p")"

exit $wynik
