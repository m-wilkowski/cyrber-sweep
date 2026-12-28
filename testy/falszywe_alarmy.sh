#!/bin/bash
# Testy punktów 6-12 przeglądu sweep: atrapy poleceń systemowych, wynik z ekranu i podsumowania.
L=$(cd "$(dirname "$0")/.." && pwd); S=$(mktemp -d -t sweep-test.XXXXXX); trap 'rm -rf "$S"' EXIT; wynik=0
. "$L/testy/jezyk.sh"
# Konfiguracja i wtyczki z prawdziwego ~ nie mogą trafić do testów.
export XDG_CONFIG_HOME="$S/config"
ok() { echo "OK   $1"; }; zle() { echo "FAIL $1"; wynik=1; }
nowy() { T=$(mktemp -d "$S/t.XXXX"); export T; }
uruchom() {  # uruchom KOD: moduły w czystym bash z plikami w $T, potem KOD
    bash -c 'unset GITHUB_TOKEN; export LOG=$T/log PODSUMOWANIE=$T/pods KATALOG_LOGOW=$T HISTORIA_SIECI=$T/siec.csv
        BEZ_PREDKOSCI=${BEZ_PREDKOSCI:-0}; set -u; for m in '"$L"'/*.sh; do . "$m"; done
        blad() { echo "BLAD: $*"; }; '"$1" 2>&1
}
w_pods() { grep -qP "$1" "$T/pods" 2>/dev/null; }

# 6. Uwagi z kroku 4 trafiają do podsumowania.
nowy; uruchom 'systemctl() { [ "$1" = --failed ] && echo "foo.service loaded failed failed Foo"; }; systemctl_uz() { :; }; kontrola_uslug' >/dev/null
w_pods '^uwaga\tZdrowie\t.*foo\.service' && ok "6a usługa z błędem w podsumowaniu" || zle "6a usługa z błędem tylko w kroku 4"
nowy; uruchom 'getenforce() { echo Permissive; }; journalctl() { :; }; kontrola_selinux' >/dev/null
w_pods '^uwaga\tBezpieczeństwo\t.*SELinux' && ok "6b SELinux w podsumowaniu" || zle "6b SELinux permissive tylko w kroku 4"
nowy; uruchom 'lsblk() { echo "nvme0n1 disk"; }; sudo() { "$@"; }; btrfs() { :; }
    smartctl() { [ "$1" = -H ] && echo "SMART overall-health self-assessment test result: FAILED!"; }; raport_dyskow' >/dev/null
w_pods '^uwaga\tZdrowie\t.*SMART' && ok "6c SMART w podsumowaniu" || zle "6c SMART tylko w kroku 4"
nowy; uruchom 'firewall-cmd() { echo "not running"; }; dnf() { echo nagłówek; }; kontrola_zapory' >/dev/null
w_pods '^uwaga\tBezpieczeństwo\t.*firewalld' && ok "6d firewalld w podsumowaniu" || zle "6d firewalld tylko w kroku 4"
nowy; mkdir -p "$T/home/.config/systemd/user"; touch "$T/home/.config/systemd/user/backup-restic.service"
HOME=$T/home uruchom 'UID_WLASCICIELA=1000; journalctl() { echo "$(date +%s).0 host backup: Kopia zakończona (kod 0)"; }; systemctl_uz() { return 1; }; kontrola_kopii' >/dev/null
w_pods '^uwaga\tKopia' && ! w_pods '^ok\tKopia' && ok "6e wyłączony timer kopii w podsumowaniu" || zle "6e wyłączony timer, a podsumowanie ✓ Kopia"
# 6f. Bez usługi backup-restic sprawdzenie kopii to informacja, a nie uwaga (inni nie muszą mieć tej usługi).
nowy; mkdir -p "$T/home"; out=$(HOME=$T/home uruchom 'kontrola_kopii')
w_pods '^info\tKopia' && ! w_pods '^uwaga\tKopia' && ! grep -q UWAGA <<<"$out" && ok "6f brak usługi kopii to informacja" || zle "6f brak usługi kopii to uwaga: $out"

# 7. Błąd sieci w sprawdzaniu aktualizacji to błąd, a nie „aktualne”.
nowy; out=$(uruchom 'sleep() { :; }; flatpak() { [ "$1" = remote-ls ] && return 1; }; SYSTEM_OPIS=""; aktualizuj_flatpaki')
grep -q BLAD <<<"$out" && ok "7a flatpak: awaria remote-ls zgłoszona" || zle "7a flatpak: awaria remote-ls jako brak aktualizacji"
# 7a2. Błąd podaje przyczynę od flatpaka: 06.12.2026 padło lokalne repo debug-origin po Nuntio,
#      a sweep zgłosił „brak sieci albo Flathub nie odpowiada”.
nowy; out=$(uruchom 'sleep() { :; }; flatpak() { echo "Warning: x" >&2; echo "błąd: Nie można wczytać podsumowania z repozytorium debug-origin" >&2; return 1; }; SYSTEM_OPIS=""; aktualizuj_flatpaki')
grep -q 'BLAD: .*debug-origin' <<<"$out" && ! grep -qE 'brak sieci|no network' <<<"$out" && ok "7a2 flatpak: błąd z przyczyną od flatpaka" || zle "7a2: $out"
# 7a3. Chwilowa awaria (07.12.2026 rejestr Fedory nie oddał indeksu) nie jest błędem, gdy kolejna próba
#      się udaje; po trzech nieudanych próbach błąd zostaje. sleep() bez czekania w teście.
atrapa_flatpak='sleep() { :; }; flatpak() { case $1 in
    remote-ls) n=$(($(cat "$T/proby" 2>/dev/null || echo 0) + 1)); echo $n >"$T/proby"; [ $n -ge "$UDANA" ] || { echo "błąd: chwilowy" >&2; return 1; }; echo app/x ;;
    update) touch "$T/zaktualizowane" ;; esac; }'
nowy; out=$(uruchom "UDANA=2; $atrapa_flatpak; SYSTEM_OPIS=''; aktualizuj_flatpaki")
! grep -q BLAD <<<"$out" && [ "$(cat "$T/proby")" = 2 ] && [ -e "$T/zaktualizowane" ] \
    && ok "7a3 flatpak: druga próba po chwilowej awarii" || zle "7a3: $(cat "$T/proby") $out"
nowy; out=$(uruchom "UDANA=9; $atrapa_flatpak; SYSTEM_OPIS=''; aktualizuj_flatpaki")
grep -q 'BLAD: .*chwilowy' <<<"$out" && [ "$(cat "$T/proby")" = 3 ] && ok "7a4 flatpak: błąd po 3 próbach" || zle "7a4: $(cat "$T/proby") $out"
# 7a5. Log wymienia zaktualizowane flatpaki: 14.12.2026 podsumowanie mówiło „flatpak: 1 aktualizacja”,
#      a którą, pokazał dopiero flatpak history.
nowy; out=$(uruchom "UDANA=1; $atrapa_flatpak; SYSTEM_OPIS=''; aktualizuj_flatpaki")
grep -q 'app/x' "$T/log" && ok "7a5 flatpak: zaktualizowane w logu" || zle "7a5: $(cat "$T/log" 2>/dev/null)"
# 7a6. Podsumowanie i log liczą też refy, które flatpak update doinstalował (18.12.2026 wróciło 6 rozszerzeń
#      GL i kodeków, a podsumowanie mówiło tylko „flatpak: 6 aktualizacji”).
nowy; printf 'app/x/x86_64/stable\n' >"$T/lista"
out=$(uruchom 'flatpak() { case $1 in remote-ls) echo app/x ;; list) cat "$T/lista" ;;
    update) printf "runtime/GL/x86_64/26.08\nruntime/GL/x86_64/25.08\n" >>"$T/lista" ;; esac; }; SYSTEM_OPIS=""; aktualizuj_flatpaki; echo "$SYSTEM_OPIS"')
grep -q 'flatpak: 1 aktualizacja, 2 nowe instalacje' <<<"$out" && grep -q '+ runtime/GL/x86_64/25.08' "$T/log" &&
    ok "7a6 flatpak: nowe instalacje w podsumowaniu i logu" || zle "7a6: $out | $(cat "$T/log" 2>/dev/null)"
nowy; mkdir -p "$T/npm/lib/node_modules"
out=$(uruchom 'NPM_PREFIX=$T/npm; npm() { echo "{\"error\": {\"code\": \"ENOTFOUND\"}}"; return 1; }; aktualizuj_npm')
grep -q BLAD <<<"$out" && ok "7b npm: awaria outdated zgłoszona" || zle "7b npm: awaria outdated jako aktualne"
nowy; out=$(https_proxy=http://127.0.0.1:9 HTTPS_PROXY=http://127.0.0.1:9 uruchom 'cargo() { echo "ripgrep v13.0.0:"; }; aktualizuj_cargo')
grep -q BLAD <<<"$out" && ok "7c cargo: awaria crates.io zgłoszona" || zle "7c cargo: awaria crates.io jako aktualne"
nowy; out=$(uruchom 'PIP_OGRANICZENIA=$T/ogr
    python3() { case "$*" in "-m pip list"*) echo "requests==2.0" ;; *--dry-run*) echo "ERROR: ResolutionImpossible" >&2; return 1 ;; *) command python3 "$@" ;; esac; }
    aktualizuj_pip_user')
grep -q BLAD <<<"$out" && ok "7d pip: konflikt zależności zgłoszony" || zle "7d pip: konflikt zależności jako aktualne"

# 8. Niepełny cache dnf: lista usług bez -C, a nie „Brak.”.
nowy; out=$(uruchom 'sudo() { shift 2; "$@"; }
    dnf() { case "$*" in *-C*) echo "Failed to load cache" ;; *"needs-restarting -r") echo "Reboot should not be necessary." ;; *"needs-restarting -s") echo "foo.service" ;; esac; }
    kontrola_restartu')
grep -q 'foo.service' <<<"$out" && ok "8 needs-restarting -s bez cache" || zle "8 lista usług pusta przy niepełnym cache"

# 9. Awaria usługi hosta z dynamicznym UID to nie kontener, a crash w libpod to kontener.
nowy; teraz=$(date +%s)
zrzuty=""; for d in 3 2 1 0; do zrzuty+="{\"COREDUMP_EXE\":\"/usr/bin/bash\",\"COREDUMP_CGROUP\":\"/system.slice/anydesk.service\",\"COREDUMP_UID\":\"60578\",\"COREDUMP_TIMESTAMP\":\"$(( (teraz - d * 86400 - 60) * 1000000 ))\"}"$'\n'; done
for i in 1 2 3; do zrzuty+="{\"COREDUMP_EXE\":\"/usr/bin/demon\",\"COREDUMP_CGROUP\":\"/user.slice/user-1000.slice/user@1000.service/user.slice/libpod-abc.scope/container\",\"COREDUMP_UID\":\"1000\",\"COREDUMP_TIMESTAMP\":\"$(( (teraz - 600) * 1000000 ))\"}"$'\n'; done
printf '%s' "$zrzuty" >"$T/zrzuty.json"
python3 -I -c 'import json,sys; print(json.dumps([{"exe":d["COREDUMP_EXE"],"uid":int(d["COREDUMP_UID"]),"time":int(d["COREDUMP_TIMESTAMP"])} for d in map(json.loads, open(sys.argv[1]))]))' "$T/zrzuty.json" >"$T/lista.json"
out=$(uruchom 'journalctl() { cat "$T/zrzuty.json"; }; coredumpctl() { cat "$T/lista.json"; }; kontrola_awarii')
grep -q 'bash (ostatnio' <<<"$out" && grep -q 'pada regularnie' <<<"$out" && ok "9a usługa hosta pada regularnie" || zle "9a anydesk uznany za kontener"
grep -q 'demon (w kontenerze' <<<"$out" && ok "9b libpod to kontener" || zle "9b crash w libpod nie oznaczony jako kontener"
sed -i 's#/usr/bin/bash#/usr/bin/nie-ma-takiego#' "$T/zrzuty.json"
out=$(uruchom 'journalctl() { cat "$T/zrzuty.json"; }; kontrola_awarii')
grep -q 'demon (w kontenerze' <<<"$out" || zle "9c brak awarii kontenera na liście: $out"
grep -q 'pada regularnie' <<<"$out" && zle "9c usunięty program nadal pada regularnie" || ok "9c awarie usuniętego programu bez uwagi"

# 10. Ostrzeżenie pip na stderr to nie konflikt.
nowy; out=$(uruchom 'dnf() { :; }; ldd() { :; }
    jako_wlasciciel() { case "$*" in *"pip check"*) echo "WARNING: ~/.cache/pip is not writable" >&2; echo "No broken requirements found." ;; esac; }
    kontrola_zaleznosci')
grep -q 'pip --user: zgodny' <<<"$out" || zle "10 brak wyniku pip: $out"
grep -q 'pip --user kłóci' <<<"$out" && zle "10 pip: ostrzeżenie ze stderr jako konflikt" || ok "10 pip: stderr nie jest konfliktem"

# 11 i 12. Sieć: przerwa sprzed roku nie jest świeża; jeden wolny pomiar to jeszcze nie uwaga.
# Atrapy jednego połączenia kablowego, żeby wynik nie zależał od sieci maszyny (w CI nie ma NetworkManagera).
siec='nmcli() { case "$*" in
        "-t -f NAME,TYPE,DEVICE connection show --active") echo "Kabel:802-3-ethernet:eth9" ;;
        "-g IP4.ADDRESS device show eth9") echo 10.0.0.2/24 ;; "-g IP4.GATEWAY device show eth9") echo 10.0.0.1 ;;
        "networking connectivity check") echo full ;; esac; }
    ip() { case "$*" in "neigh show"*) echo "10.0.0.1 lladdr aa:bb:cc:dd:ee:ff REACHABLE" ;;
        "-4 route get"*) echo "1.1.1.1 via 10.0.0.1 dev eth9 src 10.0.0.2" ;; esac; }
    ping() { printf "10 packets transmitted, 10 received, 0%% packet loss\nrtt min/avg/max/mdev = 1.0/5.0/9.0/1.0 ms\n"; }
    resolvectl() { return 1; }; journalctl() { :; }; curl() { return 7; }'
nowy; BEZ_PREDKOSCI=1 uruchom "$siec; raport_sieci" >/dev/null
lacze=$(awk -F';' 'END {print $2}' "$T/siec.csv"); mac=$(awk -F';' 'END {print $9}' "$T/siec.csv")
nm="host NetworkManager[1]: <info>  [1.0] manager: NetworkManager state is now"
printf '%s\n' "2025-12-30T10:00:00+0100 $nm CONNECTED_GLOBAL" "2025-12-30T10:01:00+0100 $nm CONNECTED_LOCAL" "2025-12-30T10:03:00+0100 $nm CONNECTED_GLOBAL" >"$T/nm.log"
out=$(BEZ_PREDKOSCI=1 uruchom "$siec"'; journalctl() { case "$*" in *NetworkManager*) cat "$T/nm.log" ;; esac; }; raport_sieci')
grep -q '30.12' <<<"$out" || zle "11 przerwy z 30.12 nie ma na liście: $out"
grep -q 'internet znikał' <<<"$out" && zle "11 przerwa z 30.12 zeszłego roku uznana za świeżą" || ok "11 przerwa sprzed roku nie zapala uwagi"
{ head -1 "$T/siec.csv"; for i in 1 2 3 4 5; do echo "2026-11-2$i 10:00;$lacze;1;10;0;5;400;400;$mac"; done; } >"$T/siec2.csv"; mv "$T/siec2.csv" "$T/siec.csv"
predkosc='curl() { case "$*" in *speed.cloudflare*) cat >/dev/null 2>&1 </dev/null; echo 12500000 ;; *) command curl "$@" ;; esac; }'
out=$(uruchom "$siec; $predkosc; raport_sieci")
grep -q 'pobieranie' <<<"$out" || zle "12a brak pomiaru pobierania: $out"
grep -q 'wolniej niż zwykle' <<<"$out" && grep -q 'UWAGA: pobieranie' <<<"$out" && zle "12a uwaga po jednym wolnym pomiarze" || ok "12a jeden wolny pomiar bez uwagi"
out=$(uruchom "$siec; $predkosc; raport_sieci")
grep -q 'UWAGA: pobieranie' <<<"$out" && w_pods '^uwaga\tSieć\t.*pobieranie' && ok "12b drugi wolny pomiar z rzędu daje uwagę" || zle "12b drugi wolny pomiar bez uwagi albo bez wpisu w podsumowaniu"
# 12c. Przy Wi-Fi uwaga o wolnym pobieraniu nie każe sprawdzać kabla (Łosiowo, 21.12.2026).
wifi=${siec//eth9/wlan9}; wifi=${wifi/Kabel:802-3-ethernet/Dom:802-11-wireless}
nowy; BEZ_PREDKOSCI=1 uruchom "$wifi; raport_sieci" >/dev/null; mac=$(awk -F';' 'END {print $9}' "$T/siec.csv")
{ head -1 "$T/siec.csv"; for i in 1 2 3 4 5; do echo "2026-11-2$i 10:00;Dom;1;10;0;5;400;400;$mac"; done; } >"$T/siec2.csv"; mv "$T/siec2.csv" "$T/siec.csv"
uruchom "$wifi; $predkosc; raport_sieci" >/dev/null; out=$(uruchom "$wifi; $predkosc; raport_sieci")
grep 'UWAGA: pobieranie' <<<"$out" | grep -q 'Wi-Fi' && ! grep -q 'sprawdź kabel' <<<"$out" && ok "12c wolne Wi-Fi bez rady o kablu" || zle "12c: $(grep 'UWAGA: pobieranie' <<<"$out")"

# 13. Świeża Fedora: przed pierwszą aktualizacją żaden pakiet nie pochodzi z updates, a Sweep nie może
#     proponować wyłączenia repozytorium poprawek systemu. Puste repozytorium spoza Fedory zostaje na liście.
nowy; out=$(uruchom 'dnf() { case "$*" in *repoquery*) echo "bash fedora" ;; *repolist*) printf "%s\n" "repo id  repo name" "fedora  Fedora" "updates  Fedora - Updates" "rpmfusion-free  RPM Fusion" ;; esac; }
    raport_pustych_repo; echo "PUSTE: ${PUSTE_REPO[*]}"')
grep -qx 'PUSTE: rpmfusion-free' <<<"$out" && ok "13 updates z Fedory nie jest pustym repozytorium" || zle "13: $out"
# 13b. Po pełnej aktualizacji Workstation pakiety pochodzą z updates, a zainstalowane przez instalator
#      z anaconda, więc z repozytorium fedora nie pochodzi żaden; jego wyłączenie odcięłoby pakiety
#      niezmienione od wydania.
nowy; out=$(uruchom 'dnf() { case "$*" in *repoquery*) printf "%s\n" "bash anaconda" "glibc updates" ;; *repolist*) printf "%s\n" "repo id  repo name" "fedora  Fedora" "updates  Fedora - Updates" "rpmfusion-free  RPM Fusion" ;; esac; }
    raport_pustych_repo; echo "PUSTE: ${PUSTE_REPO[*]}"')
grep -qx 'PUSTE: rpmfusion-free' <<<"$out" && ok "13b fedora po aktualizacji nie jest pustym repozytorium" || zle "13b: $out"

# 14. Po aktualizacji jądra przed restartem dnf zgłasza poprawki dla każdego jądra nowszego niż działające,
#     także pominiętego 7.3.3, gdy zainstalowane jest już 7.3.6. To nie czekająca poprawka, tylko restart.
#     Poprawka dla starszej niż zainstalowana wersji openssl nadal czeka.
#     Atrapa rpm odpowiada na `rpm -q --qf FORMAT NAZWA[.ARCH]` z bazy niżej, a `rpm -E` przekazuje do rpm.
cat >"$S/atrapa_rpm.sh" <<'ATRAPA'
rpm() {
    [ "$1" = -E ] && { command rpm "$@"; return; }
    [ "$1 $2" = "-q --qf" ] || return 1
    local n a e v r o jest=1
    while read -r n a e v r; do
        [ "$4" = "$n" ] || [ "$4" = "$n.$a" ] || continue
        jest=0; o=${3//'%{EPOCHNUM}'/$e}; o=${o//'%{VERSION}'/$v}; o=${o//'%{RELEASE}'/$r}; printf -- "$o"
    done <<'BAZA'
kernel x86_64 0 7.2.11 300.fc45
kernel x86_64 0 7.3.6 300.fc45
kernel-core x86_64 0 7.2.11 300.fc45
kernel-core x86_64 0 7.3.6 300.fc45
openssl x86_64 0 3.5.1 1.fc45
openssl i686 0 3.5.0 1.fc45
zly x86_64 0 9.9 1.fc45
BAZA
    [ $jest -eq 0 ] || { echo "package $4 is not installed"; return 1; }
}
ATRAPA
jadra=". $S/atrapa_rpm.sh; firewall-cmd() { [ \"\$1\" = --state ] && echo running; }"
nowy; out=$(uruchom "$jadra"'; dnf() { printf "%s\n" "Name Type Severity Package Issued" "FEDORA-1 security Moderate kernel-7.3.3-300.fc45.x86_64 2026-11-10" "FEDORA-1 security Moderate kernel-core-7.3.3-300.fc45.x86_64 2026-11-10"; }; kontrola_zapory')
grep -q 'jądro zadziała po restarcie' <<<"$out" && ! w_pods 'Poprawki' && ok "14a starsze jądro przy nowszym zainstalowanym to restart" || zle "14a: $out"
nowy; out=$(uruchom "$jadra"'; dnf() { printf "%s\n" "Name Type Severity Package Issued" "FEDORA-2 security Important openssl-3.5.2-1.fc45.x86_64 2026-11-20"; }; kontrola_zapory')
w_pods '^uwaga\tPoprawki' && ok "14b poprawka nowsza niż zainstalowana czeka" || zle "14b: $out"
# 14c. Nowsza wersja x86_64 nie zastępuje poprawki dla i686 (multilib), a poprawka z wyższą epoką czeka.
nowy; out=$(uruchom "$jadra"'; dnf() { printf "%s\n" "Name Type Severity Package Issued" "FEDORA-3 security Important openssl-3.5.1-1.fc45.i686 2026-11-20" "FEDORA-4 security Important openssl-1:3.0-1.fc45.x86_64 2026-11-20"; }; kontrola_zapory')
grep -q 'czeka 2 poprawki' <<<"$out" && ok "14c architektura i epoka w porównaniu" || zle "14c: $out"
# 14d. Wersja z metadanych repozytorium nie trafia jako kod do lua w rpm -E (Sweep działa też jako root).
#      Wydanie z apostrofami zamyka napis w lua i wywołuje os.execute; \x20 to spacja, \x24 znak $ zmiennej T.
nowy; out=$(uruchom "$jadra"'; dnf() { printf "%s\n" "Name Type Severity Package Issued" "FEDORA-5 security Important zly-9.9-1'"'"'),os.execute('"'"'touch\x20\x24T/wykonane'"'"'),print('"'"'.x86_64 2026-11-20"; }; kontrola_zapory')
[ ! -e "$T/wykonane" ] && grep -q 'czeka 1 poprawka' <<<"$out" && ok "14d wersja z metadanych nie wykonuje kodu" || zle "14d: $(ls "$T"; echo "$out")"

# 15. Program działający jako usługa użytkownika (nubtap, 1.12.2026) nie startuje przez skrót z menu,
#     więc dziennik nie ma po nim app-gnome-*.scope; działająca usługa znaczy, że jest w użyciu.
nowy; printf 'io.github.inna.App\t1\n' >"$T/uzycie.tsv"; echo 1 >"$T/uzycie.od"
out=$(uruchom 'UZYCIE=$T/uzycie.tsv; UZYCIE_OD=$T/uzycie.od
    wybrane_aplikacje() { echo "io.github.x.Usluga usluga"; echo "io.github.x.Okno okno"; }
    rpm() { [ "$2" = usluga ] && printf "%s\n" /usr/bin/usluga /usr/lib/systemd/user/usluga.service; }
    systemctl_uz() { [ "$*" = "is-active --quiet usluga.service" ]; }
    raport_aplikacji; echo "LISTA=$NIEUZYWANE_APLIKACJE"')
grep -q "LISTA=okno nigdy" <<<"$out" && ! grep -q "usluga" <<<"$out" && ok "15 działająca usługa użytkownika to użycie" || zle "15: $out"

# 16. Pakiet zainstalowany z pliku ma źródło @commandline (nubtap 0.3.0, 1.12.2026), a aktualizacje
#     dostaje z repozytorium z pakietem o tej nazwie, więc to repozytorium nie jest puste.
nowy; out=$(uruchom 'dnf() { case "$*" in *--installed*) printf "%s\n" "bash fedora" "nubtap @commandline" ;;
        *"--repo copr-nubtap"*) echo nubtap ;; *--repo*) echo inny ;;
        *repolist*) printf "%s\n" "repo id  repo name" "fedora  Fedora" "copr-nubtap  Copr" "copr-pusty  Copr" ;; esac; }
    raport_pustych_repo; echo "PUSTE: ${PUSTE_REPO[*]}"')
grep -qx 'PUSTE: copr-pusty' <<<"$out" && ok "16 repozytorium z aktualizacjami pakietu z pliku nie jest puste" || zle "16: $out"

# 17. Znany szum SELinux z 04.12.2026: pasta przeszukuje katalogi z PATH (home_bin_t), a journald
# i zram-generator przy starcie dostają odmowę na /dev/kmsg, zanim udev nada etykiety (device_t).
nowy; out=$(uruchom 'getenforce() { echo Enforcing; }; journalctl() { for p in "pasta.avx2 home_bin_t pasta_t" "systemd-journal device_t syslogd_t" "zram-generator device_t systemd_zram_generator_t"; do
    set -- $p; echo "audit: avc:  denied { read } comm=\"$1\" scontext=u:r:$3:s0 tcontext=u:object_r:$2:s0"; done; }; kontrola_selinux')
grep -q 'znanych' <<<"$out" && ! w_pods 'SELinux' && ok "17 znany szum SELinux bez uwagi" || zle "17 znany szum SELinux jako uwaga: $out"

# 18. Kopia zrobiona dziś przez cp -p ma datę modyfikacji oryginału, a nie jest stara (04.12.2026: sześć kopii z 02.12).
nowy; mkdir -p "$T/home/.config" "$T/home/.local/share"; touch -d '90 days ago' "$T/home/.config/a.bak-20261202"
out=$(HOME=$T/home uruchom 'raport_starych_kopii')
grep -q '^-- Stare kopie' <<<"$out" || zle "18 brak sekcji starych kopii: $out"
grep -q 'a.bak' <<<"$out" && zle "18 świeża kopia jako stara: $out" || ok "18 świeża kopia ze starą datą modyfikacji pominięta"

# 19. Znany szum SELinux z 05.12.2026: procesy unconfined_t (Bun w Claude Code, ls) czytają katalog
# /dev/accel z NPU AMD (accelerator_device_t), a polityka Fedory 45 tego nie przewiduje.
nowy; out=$(uruchom 'getenforce() { echo Enforcing; }; journalctl() { for p in "claude accelerator_device_t unconfined_t" "ioq-6 accelerator_device_t unconfined_t"; do
    set -- $p; echo "audit: avc:  denied { read } comm=\"$1\" scontext=u:r:$3:s0 tcontext=u:object_r:$2:s0"; done; }; kontrola_selinux')
grep -q 'znanych' <<<"$out" && ! w_pods 'SELinux' && ok "19 odczyt /dev/accel bez uwagi" || zle "19 odczyt /dev/accel jako uwaga: $out"

# 20. Sweep uruchamiany poleceniem nie zostawia app-gnome-*.scope, więc wyglądał na nieużywany
#     i proponował odinstalowanie siebie (05.12.2026). Raport powstaje, więc sweep właśnie działa.
nowy; printf 'io.github.inna.App\t1\n' >"$T/uzycie.tsv"; echo 1 >"$T/uzycie.od"
out=$(uruchom 'UZYCIE=$T/uzycie.tsv; UZYCIE_OD=$T/uzycie.od
    wybrane_aplikacje() { echo "cyrber-sweep cyrber-sweep"; echo "io.github.x.Okno okno"; }
    rpm() { :; }; raport_aplikacji; echo "LISTA=$NIEUZYWANE_APLIKACJE"')
grep -q "LISTA=okno nigdy" <<<"$out" && ! grep -q "cyrber-sweep" <<<"$out" && ok "20 sweep nie ocenia sam siebie" || zle "20: $out"

# 21. Binarka testowa z katalogu budowania pod ~ (logitune-tests, 10× SIGSEGV 02-05.12.2026) to praca
#     nad kodem, a nie zdrowie systemu: zostaje na liście awarii, ale bez „pada regularnie”.
nowy; teraz=$(date +%s); mkdir -p "$T/dom/proj/build/tests"; printf '#!/bin/sh\n' >"$T/dom/proj/build/tests/proj-tests"
zrzuty=""; for d in 3 0 0; do zrzuty+="{\"COREDUMP_EXE\":\"$T/dom/proj/build/tests/proj-tests\",\"COREDUMP_CGROUP\":\"/user.slice\",\"COREDUMP_TIMESTAMP\":\"$(( (teraz - d * 86400 - 60) * 1000000 ))\"}"$'\n'; done
printf '%s' "$zrzuty" >"$T/zrzuty.json"
out=$(HOME=$T/dom uruchom 'journalctl() { cat "$T/zrzuty.json"; }; kontrola_awarii')
grep -q '3× .*proj-tests (w budowie' <<<"$out" && ! grep -q 'pada regularnie' <<<"$out" && ok "21 awarie budowy w toku bez uwagi" || zle "21: $out"

# 22. Pasta idzie do ~/.local/bin z PATH przez ~/.local, które polityka etykietuje gconf_home_t (05.12.2026).
nowy; out=$(uruchom 'getenforce() { echo Enforcing; }; journalctl() { echo "audit: avc:  denied { search } comm=\"pasta.avx2\" scontext=u:r:pasta_t:s0 tcontext=u:object_r:gconf_home_t:s0"; }; kontrola_selinux')
grep -q 'znanych' <<<"$out" && ! w_pods 'SELinux' && ok "22 pasta przez ~/.local bez uwagi" || zle "22 pasta przez ~/.local jako uwaga: $out"

# 23. Przy starcie usługi systemd, lvm, ethtool i restorecon sięgają do /dev, zanim udev nada etykiety
#     (06.12.2026: 14 odmów na start do device_t i accelerator_device_t, po starcie etykiety poprawne).
nowy; out=$(uruchom 'getenforce() { echo Enforcing; }; journalctl() { for p in "systemd-userdbd device_t systemd_userdbd_t" "ethtool device_t ifconfig_t" \
    "lvs accelerator_device_t lvm_t" "restorecon accelerator_device_t setfiles_t" "(udev-worker) accelerator_device_t udev_t"; do
    set -- $p; echo "audit: avc:  denied { read } comm=\"$1\" scontext=u:r:$3:s0 tcontext=u:object_r:$2:s0"; done; }; kontrola_selinux')
grep -q 'znanych' <<<"$out" && ! w_pods 'SELinux' && ok "23 odmowy ze startu do nieoznaczonych urządzeń bez uwagi" || zle "23 start jako uwaga: $out"

# 24. Uwaga o nieznanej odmowie pokazuje tę odmowę, a nie pięć najczęstszych znanych (06.12.2026 na ekranie
#     było pięć znanych, a uwaga wisiała na odmowach spoza tej piątki).
nowy; out=$(uruchom 'getenforce() { echo Enforcing; }; journalctl() { for i in 1 2 3 4 5 6; do for p in "claude$i accelerator_device_t unconfined_t"; do
    set -- $p; echo "audit: avc:  denied { read } comm=\"$1\" scontext=u:r:$3:s0 tcontext=u:object_r:$2:s0"; echo "audit: avc:  denied { read } comm=\"$1\" scontext=u:r:$3:s0 tcontext=u:object_r:$2:s0"; done; done
    echo "audit: avc:  denied { read } comm=\"obcy\" scontext=u:r:obcy_t:s0 tcontext=u:object_r:shadow_t:s0"; }; kontrola_selinux')
grep -q '1× obcy → shadow_t' <<<"$out" && ! grep -q 'claude' <<<"$out" && w_pods 'SELinux' && ok "24 na ekranie nieznana odmowa" || zle "24: $out"

# 25. Domyślny odtwarzacz wideo (Showtime, 08.12.2026) startuje tylko przy otwieraniu pliku, a bez niego
#     plik wideo nic nie otworzy, więc domyślna aplikacja typu plików nie jest nieużywana. Skojarzenie
#     dodane (Added Associations) nie wystarcza.
nowy; printf 'io.github.inna.App\t1\n' >"$T/uzycie.tsv"; echo 1 >"$T/uzycie.od"
printf '[Default Applications]\nvideo/mp4=org.gnome.Showtime.desktop;\n[Added Associations]\ntext/plain=io.github.x.Okno.desktop;\n' >"$T/mimeapps.list"
out=$(uruchom 'UZYCIE=$T/uzycie.tsv; UZYCIE_OD=$T/uzycie.od; LISTY_MIME=("$T/mimeapps.list" "$T/brak.list")
    wybrane_aplikacje() { echo "org.gnome.Showtime org.gnome.Showtime"; echo "io.github.x.Okno okno"; }
    rpm() { :; }; raport_aplikacji; echo "LISTA=$NIEUZYWANE_APLIKACJE"')
grep -q "LISTA=okno nigdy" <<<"$out" && ! grep -q "Showtime" <<<"$out" && ok "25 domyślna aplikacja typu plików nie jest nieużywana" || zle "25: $out"

# 26. Rozmiar dziennika z ułamkiem („450.1M”) przy polskim locale: 11.12.2026 numfmt nie przyjął kropki
#     dziesiętnej, a sweep pokazał „0,0 GB na dysku” i błędy „integer expected”.
nowy; out=$(LC_ALL=pl_PL.UTF-8 uruchom 'journalctl() { case "$*" in *--disk-usage*) echo "Archived and active journals take up 450.1M in the file system.";; esac; }
    kontrola_dziennika')
grep -q "450 MB" <<<"$out" && ! grep -qiE "numfmt|integer|expected" <<<"$out" && ok "26 rozmiar dziennika z ułamkiem" || zle "26: $out"

# 27. Interfejs tap maszyny wirtualnej (libvirt vnet0) NetworkManager zgłasza jako „tun”, a raport
#     pokazywał go jako VPN, choć VPN EMCA nie działał (21.12.2026). Prawdziwy tun zostaje na liście.
siec27=${siec/'echo "Kabel:802-3-ethernet:eth9"'/'printf "%s\n" Kabel:802-3-ethernet:eth9 vnet0:tun:vnet0 Firma:vpn:eth9 tun0:tun:tun0'}
siec27=${siec27/'case "$*" in "neigh show"'/'case "$*" in "-d link show vnet0") echo "    tun type tap pi off" ;; "-d link show tun0") echo "    tun type tun pi off" ;; "neigh show"'}
nowy; out=$(BEZ_PREDKOSCI=1 uruchom "$siec27; raport_sieci")
grep -qE 'VPN: Firma tun0(;|$)' <<<"$out" && ok "27 tap maszyny wirtualnej to nie VPN" || zle "27: $(grep VPN <<<"$out")"

# 28. Awaria interpretera należy do skryptu: 22.12.2026 node-22 z /runner.mjs padł 4 razy w piaskownicy
#     z limitem 64 MB i raport ogłosił „pada regularnie: node-22”. Skrypt spoza hosta znika jak usunięty
#     program, a istniejący stoi na liście i w uwadze obok interpretera.
nowy; teraz=$(date +%s); : >"$T/serwer.mjs"
zrzuty() { python3 -I -c 'import json,sys
for cmd in sys.argv[2:]:
    for i in range(3): print(json.dumps({"COREDUMP_EXE": cmd.split()[0].removeprefix("$\x27"), "COREDUMP_CGROUP": "/user.slice", "COREDUMP_CMDLINE": cmd, "COREDUMP_TIMESTAMP": str((int(sys.argv[1]) - 600) * 1000000)}))' "$teraz" "$@" >"$T/zrzuty.json"; }
zrzuty "/usr/bin/bash --max-old-space-size=64 /nie-ma/runner.mjs"
out=$(uruchom 'journalctl() { cat "$T/zrzuty.json"; }; kontrola_awarii')
! grep -qE 'bash|pada regularnie' <<<"$out" && ok "28a skrypt z piaskownicy bez uwagi" || zle "28a: $out"
zrzuty "\$'/usr/bin/bash --opcja $T/serwer.mjs'"
out=$(uruchom 'journalctl() { cat "$T/zrzuty.json"; }; kontrola_awarii')
grep -q "3× /usr/bin/bash $T/serwer.mjs (" <<<"$out" && grep -q 'pada regularnie: bash (serwer.mjs),' <<<"$out" && ok "28b skrypt obok interpretera" || zle "28b: $out"
zrzuty "/usr/bin/bash -c /nie-ma/polecenie"
out=$(uruchom 'journalctl() { cat "$T/zrzuty.json"; }; kontrola_awarii')
grep -q 'pada regularnie: bash,' <<<"$out" && ok "28c kod z -c to nie skrypt" || zle "28c: $out"

# 29. Metadane z serwera głównego Fedory leżą w osobnym katalogu cache. 25.12.2026 krok 4 szukał ich pod
#     zwykłym źródłem: poprawki „nie udało się sprawdzić”, a restart pobierał metadane od nowa. Atrapa dnf
#     zna tylko cache serwera głównego i cache roota.
mkdir -p "$S/bin29"; cat >"$S/bin29/dnf" <<'ATRAPA'
#!/bin/bash
echo "$*" >>"$T/wywolania"
case "$*" in *makecache*) : >"$T/zwykly"; exit 0 ;; esac
[[ $* != *-C* || $* == *updates.baseurl=https://glowny/* || -e $T/zwykly ]] || { echo 'no cache for repository "updates"'; exit 1; }
case "$*" in
    *needs-restarting*) echo "Reboot should not be necessary." ;;
    *check-upgrade*) [[ $* == *cachedir=/var/cache/libdnf5* ]] || exit 1 ;;
esac
ATRAPA
printf '#!/bin/bash\nwhile [[ $1 == env || $1 == -n || $1 == *=* ]]; do shift; done\nexec "$@"\n' >"$S/bin29/sudo"; chmod +x "$S"/bin29/*
zrodlo='DNF_ZRODLO=(--setopt=updates.metalink= --setopt=updates.baseurl=https://glowny/); firewall-cmd() { echo running; }'
nowy; out=$(PATH="$S/bin29:$PATH" uruchom "$zrodlo; kontrola_zapory; kontrola_restartu")
! grep -qE 'nie udało się|niepełny' <<<"$out" && ! grep -q makecache "$T/wywolania" && ok "29a krok 4 czyta cache serwera głównego" || zle "29a: $out"
nowy; out=$(PATH="$S/bin29:$PATH" uruchom "$zrodlo; raport_dnf")
grep -q 'wszystkie pakiety' <<<"$out" && ok "29b zaległe pakiety z cache roota" || zle "29b: $out"
# Sam --status po takim przebiegu nie zna źródła z kroku 1, więc pobiera metadane raz.
nowy; out=$(PATH="$S/bin29:$PATH" uruchom 'firewall-cmd() { echo running; }; kontrola_zapory; kontrola_restartu')
! grep -qE 'nie udało się|niepełny' <<<"$out" && [ "$(grep -c makecache "$T/wywolania")" = 1 ] && ok "29c --status pobiera brakujące metadane" || zle "29c: $out"

# 30. Zamknięty kontener odbija się od devpts i kluczy hosta, a nft dopisuje do pliku, do którego powłoka
#     przekierowała wynik (26.12.2026: 656 takich odmów po nocy testów). Kontener przy innym typie albo
#     innej klasie obiektu nadal daje uwagę.
avc30='getenforce() { echo Enforcing; }; journalctl() { local w; for w in "${ODMOWY[@]}"; do set -- $w
    echo "audit: avc:  denied { x } comm=\"$1\" scontext=u:r:$2:s0:c1,c2 tcontext=u:object_r:$3:s0 tclass=$4 permissive=0"; done; }; kontrola_selinux'
nowy; out=$(uruchom "ODMOWY=('clickhouse-serv container_t devpts_t filesystem' 'ssh container_t spc_t key' 'nft iptables_t cache_home_t file' 'pasta pasta_t cache_home_t file'); $avc30")
! grep -q UWAGA <<<"$out" && ok "30a odmowy kontenera, nft i pasty bez uwagi" || zle "30a: $out"
for w in 'x container_t spc_t process' 'x container_t devpts_t chr_file' 'x container_t user_home_t file' 'iptables iptables_t cache_home_t file' 'pasta pasta_t cache_home_t dir'; do
    nowy; out=$(uruchom "ODMOWY=('$w'); $avc30")
    grep -q UWAGA <<<"$out" && ok "30b uwaga: $w" || zle "30b $w: $out"
done

# 31. Skrypt z ~/.cache to praca tymczasowa (26.12.2026 kotwica.py z katalogu roboczego padł 4 razy w tej
#     samej sekundzie i dał „pada regularnie”): zostaje na liście, uwagi nie ma.
nowy; mkdir -p "$T/.cache/robocze"; : >"$T/.cache/robocze/proba.py"; zrzuty "/usr/bin/python3 $T/.cache/robocze/proba.py"
out=$(HOME=$T uruchom 'journalctl() { cat "$T/zrzuty.json"; }; kontrola_awarii')
grep -q '3× /usr/bin/python3 .*proba.py (skrypt tymczasowy' <<<"$out" && ! grep -q 'pada regularnie' <<<"$out" && ok "31 skrypt z ~/.cache bez uwagi" || zle "31: $out"

# 32. Usługa z systemd-run zatrzymana poleceniem stop to skończona próba (28.12.2026 vigilia-gui.service, demo
#     zatrzymane po dwóch minutach, kod 1). Bez polecenia stop w tym uruchomieniu albo z pliku jednostki daje uwagę.
usluga32='systemctl() { :; }; systemctl_uz() { case $1 in --failed) echo "demo.service loaded failed failed Demo" ;;
        show) printf "Transient=%s\nInvocationID=abc\n" "$DORAZNA" ;; esac; }
    journalctl() { [[ "$*" == *USER_INVOCATION_ID=abc* && "$*" == *JOB_TYPE=stop* ]] && echo "$STOP"; }; kontrola_uslug'
nowy; out=$(uruchom "DORAZNA=yes STOP='Stopping demo.service'; $usluga32")
! grep -q UWAGA <<<"$out" && grep -q 'demo.service' <<<"$out" && ok "32a zatrzymana usługa z systemd-run bez uwagi" || zle "32a: $out"
nowy; uruchom "DORAZNA=yes STOP=; $usluga32" >/dev/null
w_pods '^uwaga\tZdrowie\t.*demo\.service' && ok "32b usługa z systemd-run padła sama" || zle "32b usługa padła sama, a uwagi nie ma"
nowy; uruchom "DORAZNA=no STOP='Stopping demo.service'; $usluga32" >/dev/null
w_pods '^uwaga\tZdrowie\t.*demo\.service' && ok "32c usługa z pliku jednostki daje uwagę" || zle "32c usługa z pliku bez uwagi"

rm -rf "$S"/t.*; exit $wynik
