#!/bin/bash
# Każda uwaga kroku 4 trafia do podsumowania: atrapa wywołuje jedną przyczynę, a test szuka wpisu
# „uwaga” w pliku podsumowania. Przegląd 05.12.2026 pokazał 20 uwag, których wyłączenie w kodzie
# żaden test nie zauważał.
L=$(cd "$(dirname "$0")/.." && pwd); S=$(mktemp -d -t sweep-test.XXXXXX); trap 'rm -rf "$S"' EXIT; wynik=0
. "$L/testy/jezyk.sh"
export XDG_CONFIG_HOME="$S/config"
ok() { echo "OK   $1"; }; zle() { echo "FAIL $1"; wynik=1; }
nowy() { T=$(mktemp -d "$S/t.XXXX"); export T; }
uruchom() {  # uruchom KOD: moduły w czystym bash z plikami w $T, potem KOD
    bash -c 'unset GITHUB_TOKEN; export LOG=$T/log PODSUMOWANIE=$T/pods KATALOG_LOGOW=$T HISTORIA_SIECI=$T/siec.csv
        BEZ_PREDKOSCI=1; set -u; for m in '"$L"'/*.sh; do . "$m"; done
        blad() { echo "BLAD: $*"; }; '"$1" 2>&1
}
# sprawdz NAZWA WZORZEC: wpis w podsumowaniu pasuje do wzorca (grep -P), inaczej FAIL z wyjściem i plikiem.
sprawdz() { grep -qP "$2" "$T/pods" 2>/dev/null && ok "$1" || zle "$1: $out | $(cat "$T/pods" 2>/dev/null)"; }

# U1. Bezpieczeństwo: odmowa SELinux spoza znanych przypadków.
nowy; out=$(uruchom 'getenforce() { echo Enforcing; }
    journalctl() { echo "audit: avc:  denied { read } comm=\"obcy\" scontext=u:r:obcy_t:s0 tcontext=u:object_r:shadow_t:s0"; }; kontrola_selinux')
sprawdz "U1 nieznana odmowa SELinux" '^uwaga\tBezpieczeństwo\t.*SELinux'
# U1b. Każda odmowa trafia do raportu raz: następny przebieg czyta dziennik od poprzedniego, a nie z doby
# (18.12.2026 ręczny przebieg o 15:02 pokazał jeszcze odmowy z rana, zgłoszone i poprawione wcześniej).
# Atrapa zwraca odmowę tylko dla okna doby, więc drugi przebieg z oknem od poprzedniego jej nie widzi.
odmowa='journalctl() { case "$*" in *"--since -24h"*) echo "audit: avc:  denied { read } comm=\"obcy\" scontext=u:r:obcy_t:s0 tcontext=u:object_r:shadow_t:s0" ;; esac; }'
nowy; uruchom "getenforce() { echo Enforcing; }; $odmowa; kontrola_selinux" >/dev/null; : >"$T/pods"
out=$(uruchom "getenforce() { echo Enforcing; }; $odmowa; kontrola_selinux")
[ ! -s "$T/pods" ] && ok "U1b odmowa z poprzedniego przebiegu bez ponownej uwagi" || zle "U1b: $out | $(cat "$T/pods")"
# U1c. Podpowiedź w uwadze pokazuje to samo okno, które sprawdził krok (wcześniej ausearch -ts today przy oknie 24 h).
nowy; date +%s >"$T/selinux.ostatnio"
out=$(uruchom 'getenforce() { echo Enforcing; }; journalctl() { echo "audit: avc:  denied { read } comm=\"obcy\" scontext=u:r:obcy_t:s0 tcontext=u:object_r:shadow_t:s0"; }; kontrola_selinux')
sprawdz "U1c podpowiedź z oknem od poprzedniego przebiegu" "^uwaga\tBezpieczeństwo\t.*journalctl -t audit -t kernel -g 'avc:  denied' --since '$(date +%Y-%m-%d)"

# U2. Bezpieczeństwo: snapper ma konfigurację root, ale nie pokazuje migawek.
nowy; out=$(uruchom 'sudo() { [ "$*" = "snapper -c root get-config" ]; }; kontrola_migawek')
sprawdz "U2 snapper bez migawek" '^uwaga\tBezpieczeństwo\t.*sudo snapper -c root list'

# U3. Bezpieczeństwo: dnf nie odpowiada przy sprawdzaniu poprawek.
nowy; out=$(uruchom 'firewall-cmd() { echo running; }; dnf() { return 1; }; kontrola_zapory')
sprawdz "U3 awaria sprawdzenia poprawek" '^uwaga\tBezpieczeństwo\t.*updateinfo'

# U4-U8. Kopia: każda gałąź oceny kopii restic daje uwagę.
kopia() {  # kopia GODZIN_TEMU KOD [SPRAWDZENIE]: usługa backup-restic, wpis w dzienniku i plik restic-check
    nowy; mkdir -p "$T/dom/.config/systemd/user" "$T/dom/.local/state"; touch "$T/dom/.config/systemd/user/backup-restic.service"
    [ -n "${3:-}" ] && echo "$3" >"$T/dom/.local/state/restic-check"
    [ "$1" = brak ] && wpis=: || wpis="echo \"\$(( \$(date +%s) - $1 * 3600 )).0 host backup: Kopia zakończona (kod $2)\""
    out=$(HOME=$T/dom uruchom "UID_WLASCICIELA=1000; systemctl_uz() { :; }; journalctl() { $wpis; }; kontrola_kopii")
}
kopia brak 0; sprawdz "U4 brak śladu kopii w dzienniku" '^uwaga\tKopia\t'
kopia 72 0; sprawdz "U5 kopia sprzed 3 dni" '^uwaga\tKopia\trestic 72'
kopia 1 1; sprawdz "U6 kopia z kodem błędu" '^uwaga\tKopia\trestic .* 1'
kopia 1 0 "$(date +%s) 1"; sprawdz "U7 błąd restic check" '^uwaga\tKopia\trestic check'
kopia 1 0 "$(date -d '-20 days' +%s) 0"; sprawdz "U8 stare restic check" '^uwaga\tKopia\trestic check .*20'

# U9-U12. Restart: nowe jądro, sam firmware, długa i krótka lista pakietów.
restart() {  # restart PAKIET...: needs-restarting -r zgłasza te pakiety
    nowy; printf '  * %s\n' "$@" >"$T/pakiety"
    out=$(uruchom 'sudo() { shift 2; "$@"; }
        dnf() { echo "Core libraries or services have been updated since boot-up:"; cat "$T/pakiety"; echo; echo "Reboot is required to fully utilize these updates."; }
        rpm() { [ "$1" = -q ] && echo 7.4.0-1.fc45.x86_64; return 0; }; kontrola_restartu')
}
restart kernel-core; sprawdz "U9 restart po nowym jądrze" '^uwaga\tRestart\t.*7\.4\.0'
restart linux-firmware amd-gpu-firmware; sprawdz "U10 restart po firmware" '^uwaga\tRestart\t.*2'
restart glibc systemd dbus-broker mesa-libGL pipewire; sprawdz "U11 restart po wielu pakietach" '^uwaga\tRestart\t.*glibc, systemd, dbus-broker.*2'
restart glibc systemd; sprawdz "U12 restart po dwóch pakietach" '^uwaga\tRestart\t.*glibc, systemd'

# U13. Zdrowie: akmod bez modułu dla najnowszego jądra.
nowy; out=$(uruchom 'sudo() { shift 2; "$@"; }; dnf() { echo "Reboot should not be necessary."; }
    rpm() { case "$1" in -q) [ "$2" = --qf ] && echo 7.4.0-1.fc45.x86_64 || return 1 ;; -qa) [ "$4" = "akmod-*" ] && echo akmod-nvidia ;; esac; }
    kontrola_restartu')
sprawdz "U13 brak kmod dla nowego jądra" '^uwaga\tZdrowie\t.*kmod-nvidia'

# U14-U15. Zdrowie: błędy btrfs i brak wyniku scrubu.
nowy; out=$(uruchom 'lsblk() { :; }; sudo() { case "$*" in "btrfs device stats -c /") return 1 ;;
        "btrfs device stats /") echo "[/dev/nvme0n1p3].write_io_errs 3" ;;
        "btrfs scrub status /") printf "Scrub started: %s\nError summary: no errors found\n" "$(date "+%F %T")" ;; esac; }; raport_dyskow')
sprawdz "U14 błędy btrfs" '^uwaga\tZdrowie\tbtrfs /'
nowy; out=$(uruchom 'lsblk() { :; }; sudo() { :; }; raport_dyskow')
sprawdz "U15 scrub bez wyniku" '^uwaga\tZdrowie\tbtrfs scrub'

# U16. Zdrowie: dziennik krótszy niż tydzień, z procesem, który pisze najwięcej.
nowy; out=$(uruchom 'journalctl() { case "$*" in *short-unix*) echo "$(( $(date +%s) - 2 * 86400 )).0 host a: b" ;;
        *--disk-usage*) echo "Archived and active journals take up 10.0M in the file system." ;;
        *) echo "Dec 05 10:00:00 host gaduła[1]: linia" ;; esac; }; kontrola_dziennika')
sprawdz "U16 krótki dziennik" '^uwaga\tZdrowie\t.*gaduła'

# U16b. Sprawcą jest ten, kto zapełnił cały dziennik, a nie ostatnią godzinę: 25.12.2026 uwaga wskazała
# dracut (44% godziny po aktualizacji jądra), choć najwięcej linii z 3 dni zostawił dockerd.
nowy; out=$(uruchom 'journalctl() { case "$*" in *short-unix*) echo "$(( $(date +%s) - 2 * 86400 )).0 host a: b" ;;
        *--disk-usage*) echo "Archived and active journals take up 10.0M in the file system." ;;
        *"--since -1h"*) echo "Dec 05 10:00:00 host dracut[1]: linia" ;;
        *) printf "Dec 05 10:00:00 host %s: linia\n" "dockerd[1]" "dockerd[1]" "dockerd[2]" "dracut[1]" ;; esac; }; kontrola_dziennika')
sprawdz "U16b sprawca z całego dziennika" '^uwaga\tZdrowie\t.*dockerd \(75%'

# U16p. Zdrowie: systemowi zabrakło pamięci. 25.12.2026 o 23:02 jądro zabiło kartę Firefoksa, serwer
# vibe i Javę w kontenerze, a raport o tym nie wspomniał. Limit pamięci kontenera to osobna, zwykła linia.
oom() {  # oom SEKUND_TEMU TREŚĆ: wpis jądra w formacie short-unix
    echo "$(( $(date +%s) - $1 )).123456 host kernel: $2" >>"$T/oom"
}
nowy; oom 7200 'Out of memory: Killed process 11 (Web Content) total-vm:1kB'; oom 7100 'Out of memory: Killed process 12 (java) total-vm:1kB'
oom 7000 'Memory cgroup out of memory: Killed process 13 (node-22) total-vm:1kB'
out=$(uruchom 'journalctl() { cat "$T/oom"; }; kontrola_pamieci')
sprawdz "U16p brak pamięci w systemie" '^uwaga\tZdrowie\t.*zabrakło pamięci.*Web Content, java'
grep -q '1× .*node-22' <<<"$out" && ! grep -q node-22 "$T/pods" && ok "U16p2 limit grupy bez uwagi" || zle "U16p2: $out"
nowy; oom 200000 'Out of memory: Killed process 11 (java) total-vm:1kB'
out=$(uruchom 'journalctl() { cat "$T/oom"; }; kontrola_pamieci')
grep -q java <<<"$out" && [ ! -s "$T/pods" ] && ok "U16p3 dawny brak pamięci tylko na liście" || zle "U16p3: $out"
nowy; out=$(uruchom 'journalctl() { :; }; kontrola_pamieci')
grep -q 'Brak\.' <<<"$out" && [ ! -s "$T/pods" ] && ok "U16p4 bez braków pamięci" || zle "U16p4: $out"
# U16c. Każdy kontener Podmana pisze pod własną nazwą, więc osobno żaden nie wygląda na sprawcę: 26.12.2026
# uwaga wskazała kernel (12%), choć 62% linii napisały kontenery.
nowy; out=$(uruchom 'journalctl() { case "$*" in *short-unix*) echo "$(( $(date +%s) - 2 * 86400 )).0 host a: b" ;;
        *--disk-usage*) echo "Archived and active journals take up 10.0M in the file system." ;;
        *CONTAINER_NAME*) printf "%s\n" baza-1 baza-2 baza-3 ;;
        *) printf "Dec 05 10:00:00 host %s: linia\n" kernel kernel "baza-1[1]" "baza-2[2]" "baza-3[3]" ;; esac; }; kontrola_dziennika')
sprawdz "U16c kontenery Podmana razem" '^uwaga\tZdrowie\t.*kontenery Podmana \(60%'

# U17. Zdrowie: mniej niż 10% miejsca na dysku (pozostałe sprawdzenia zdrowia wyłączone).
nowy; out=$(uruchom 'kontrola_restartu() { :; }; kontrola_uslug() { :; }; kontrola_awarii() { :; }; kontrola_pamieci() { :; }; kontrola_dziennika() { :; }
    raport_dyskow() { :; }; raport_kontenerow() { :; }; kontrola_pakietow() { :; }
    df() { echo "Source Avail Size Mounted"; echo "/dev/nvme0n1p3 5000000000 100000000000 /"; }; kontrola_zdrowia')
sprawdz "U17 mało miejsca na dysku" '^uwaga\tZdrowie\t.*/'

# U18. Zależności: dnf check zgłasza problem.
nowy; mkdir -p "$T/dom"; out=$(HOME=$T/dom uruchom 'dnf() { echo "pakiet-1.0 has missing requires of libbrak.so"; }
    jako_wlasciciel() { case "$*" in *"pip check"*) echo "No broken requirements found." ;; *) "$@" ;; esac; }; kontrola_zaleznosci')
sprawdz "U18 problem z zależnościami dnf" '^uwaga\tZależności\t'

# U19. Sieć: brak aktywnego połączenia.
nowy; out=$(uruchom 'nmcli() { :; }; raport_sieci')
sprawdz "U19 brak połączenia" '^uwaga\tSieć\t'

# U20. Do ręcznej: nowe wydanie Fedory czeka na ręczną aktualizację.
nowy; out=$(uruchom 'raport_fedory() { echo "Fedora: 46 czeka"; RECZNE=$((RECZNE + 1)); }; raport_pythona() { :; }; raport_rustup() { :; }
    powiadom_go() { :; }; CZASY=(); raport_recznych')
sprawdz "U20 aktualizacja do zrobienia ręcznie" '^uwaga\tDo ręcznej\t'

# U21. Bezpieczeństwo: dnf bez akcji snappera nie robi migawek pre/post, a z akcją uwagi nie ma.
snapper='sudo() { case "$*" in "snapper -c root get-config") return 0 ;; *--csvout*) printf "%s\n" "#,Type" "1,single,,2026-12-05 10:00:00,start" ;; esac; }'
nowy; out=$(uruchom "$snapper; AKCJE_SNAPPERA=\$T/snapper.actions; kontrola_migawek")
sprawdz "U21a dnf bez akcji snappera" '^uwaga\tBezpieczeństwo\t.*snapper\.actions'
nowy; touch "$T/snapper.actions"; out=$(uruchom "$snapper; AKCJE_SNAPPERA=\$T/snapper.actions; kontrola_migawek")
[ ! -s "$T/pods" ] && grep -q '^-- Migawki: 1' <<<"$out" && ok "U21b akcja snappera bez uwagi" || zle "U21b: $out | $(cat "$T/pods" 2>/dev/null)"

# U22-U26. Polecenie naprawy (piąte pole) dla spraw, które jedno polecenie naprawia (07.12.2026,
# Michał: okno spraw ma naprawiać, nie tylko radzić). Kopia i timer to usługi użytkownika.
kopia brak 0; sprawdz "U22 brak śladu kopii: Napraw uruchamia kopię" '^uwaga\tKopia\t.*\t\tsystemctl --user start backup-restic\.service$'
kopia 72 0; sprawdz "U23 stara kopia: Napraw uruchamia kopię" '^uwaga\tKopia\trestic 72.*\t\tsystemctl --user start backup-restic\.service$'
kopia 1 1; sprawdz "U24 kopia z błędem: Napraw powtarza kopię" '^uwaga\tKopia\trestic .*\t\tsystemctl --user start backup-restic\.service$'
nowy; mkdir -p "$T/dom/.config/systemd/user"; touch "$T/dom/.config/systemd/user/backup-restic.service"
out=$(HOME=$T/dom uruchom 'UID_WLASCICIELA=1000; journalctl() { echo "$(date +%s).0 host backup: Kopia zakończona (kod 0)"; }; systemctl_uz() { return 1; }; kontrola_kopii')
sprawdz "U25 wyłączony timer: Napraw go włącza" '^uwaga\tKopia\tbackup-restic\.timer.*\t\tsystemctl --user enable --now backup-restic\.timer$'
nowy; out=$(uruchom 'ZMIANY=(); wtyczki() { :; }; aktualizuj() { :; }; aktualizuj_npm() { :; }; aktualizuj_cargo() { :; }; aktualizuj_pip_user() { :; }
    aktualizuj_binarki() { BLEDY+=("gh (pobranie)"); }; podsumuj_narzedzia() { :; }; ZNACZNIK_NARZEDZI=$T/znacznik; aktualizuj_narzedzia')
sprawdz "U26 błąd narzędzi: Napraw powtarza aktualizację" '^blad\tNarzędzia\t.*\t\tsweep --all$'
# U27. Każde polecenie naprawy z kodu jest na liście, którą okno spraw uruchamia.
# Polecenie ze zmienną (lista jednostek) sprawdza dozwolona_naprawa po wstawieniu przykładowej jednostki.
brak=$(grep -ohP 'wynik (uwaga|blad) .*" "" "\K[^"]+(?="$)' "$L"/*.sh | sort -u | while read -r p; do
    p=$(sed -E 's/\$\{[^}]+\}|\$[A-Za-z_]+/przyklad.service/g' <<<"$p")
    uruchom "dozwolona_naprawa $(printf '%q' "$p")" >/dev/null || echo "$p"; done)
[ -z "$brak" ] && ok "U27 polecenia napraw na liście okna" || zle "U27 poza listą POLECENIA_NAPRAWY: $brak"
# U29. Zdrowie: /tmp ponad 80% miejsca albo i-węzłów. 10.12.2026 katalogi pytest zajęły wszystkie
# i-węzły tmpfs /tmp przy 5 GB wolnego miejsca i zablokowały sesje Claude Code.
tmp() {  # tmp MIEJSCE% PLIKI%: atrapa df dla /tmp, pozostałe sprawdzenia zdrowia wyłączone
    nowy; out=$(uruchom 'kontrola_restartu() { :; }; kontrola_uslug() { :; }; kontrola_awarii() { :; }; kontrola_pamieci() { :; }; kontrola_dziennika() { :; }
        raport_dyskow() { :; }; raport_kontenerow() { :; }; kontrola_pakietow() { :; }
        df() { case "$*" in *ipcent*) echo "Uż% IUż%"; echo " '"$1"'% '"$2"'%" ;; *) echo "Source Avail Size Mounted"; echo "/dev/x 90 100 /" ;; esac; }
        kontrola_zdrowia')
}
tmp 34 100; sprawdz "U29a /tmp bez wolnych i-węzłów" '^uwaga\tZdrowie\t.*/tmp.*df -i /tmp'
tmp 34 3; [ ! -s "$T/pods" ] && grep -q '/tmp' <<<"$out" && ok "U29b /tmp w normie bez uwagi" || zle "U29b: $out | $(cat "$T/pods" 2>/dev/null)"

# U28. Zdrowie: usługa padła w tym uruchomieniu systemu i nie przeszła później, choć nie jest już
# w stanie failed. 10.12.2026 biddesk-kopia.service padła o 07:44 przed zalogowaniem (zablokowany agent
# SSH), a sweep o 07:48 pisał „Usługi z błędami: brak”. Usługa, która później przeszła, nie daje uwagi.
uslugi() {  # uslugi WPIS…: wyniki zadań start z dziennika w formacie json
    nowy; local w; atrapa=""; for w in "$@"; do atrapa+="echo '$w';"; done
    out=$(uruchom "systemctl() { :; }; systemctl_uz() { :; }; journalctl() { $atrapa }; kontrola_uslug")
}
uslugi '{"USER_UNIT":"biddesk-kopia.service","JOB_TYPE":"start","JOB_RESULT":"failed","__REALTIME_TIMESTAMP":"1796902476000000"}'
sprawdz "U28a usługa padła i nie przeszła później" '^uwaga\tZdrowie\t.*biddesk-kopia\.service.*journalctl --user -u biddesk-kopia\.service'
uslugi '{"USER_UNIT":"fluo-dziennik.service","JOB_TYPE":"start","JOB_RESULT":"failed","__REALTIME_TIMESTAMP":"1796902382000000"}' \
       '{"USER_UNIT":"fluo-dziennik.service","JOB_TYPE":"start","JOB_RESULT":"done","__REALTIME_TIMESTAMP":"1796902682000000"}'
[ ! -s "$T/pods" ] && grep -qF -- "$(uruchom 'echo "$ZN_BRAK"')" <<<"$out" && ok "U28b usługa przeszła później bez uwagi" || zle "U28b: $out | $(cat "$T/pods" 2>/dev/null)"
uslugi '{"USER_UNIT":"zla; rm -rf ~ #.service","JOB_TYPE":"start","JOB_RESULT":"failed","__REALTIME_TIMESTAMP":"1796902476000000"}'
[ ! -s "$T/pods" ] && ok "U28c nazwa jednostki spoza wzorca odrzucona" || zle "U28c: $out | $(cat "$T/pods" 2>/dev/null)"

# U30. Do ręcznej: dnf zostawił aktualizacje. 12.12.2026 logitune z prywatnym API Qt 6.11 zablokował
#      Qt 6.12, dnf napisał tylko „Skipping packages with conflicts”, a sweep pokazał „nic do zrobienia”.
reczne='raport_fedory() { echo "Fedora: 45 to najnowsze wydanie."; }; raport_pythona() { :; }; raport_rustup() { :; }; powiadom_go() { :; }; CZASY=()'
wstrzymane='dnf() { printf "%s\n" "qt6-qtbase.x86_64  6.12.1-1.fc45  updates" "qt6-qtdeclarative.x86_64  6.12.1-1.fc45  updates"; return 100; }'
nowy; out=$(uruchom "$reczne; OFFLINE=0; $wstrzymane; raport_recznych")
sprawdz "U30a dnf zostawił aktualizacje" '^uwaga\tDo ręcznej\t'
grep -q 'qt6-qtbase' <<<"$out" && ok "U30b nazwy wstrzymanych pakietów w kroku 4" || zle "U30b: $out"
nowy; out=$(uruchom "$reczne; OFFLINE=1; $wstrzymane; raport_recznych")
[ ! -s "$T/pods" ] && ok "U30c tryb --offline bez uwagi" || zle "U30c: $out | $(cat "$T/pods" 2>/dev/null)"

# U31. Restart: usługa na starej bibliotece bez potrzeby rebootu. 14.12.2026 aktualizacja libcupsfilters
#      zostawiła cups.service na starej bibliotece, a podsumowanie pisało „Restart niepotrzebny”.
#      Usługi „tylko reboot” i gdm.service (restart zamyka sesję) nie trafiają do polecenia.
stare() {  # stare LINIA…: wynik needs-restarting -s, reboot niepotrzebny
    nowy; printf '%s\n' "$@" >"$T/uslugi"
    out=$(uruchom 'sudo() { shift 2; "$@"; }; rpm() { [ "$1" = -q ] && echo 7.4.0-1.fc45.x86_64; return 0; }
        dnf() { case "$*" in *"needs-restarting -r") echo "Reboot should not be necessary." ;; *"needs-restarting -s") cat "$T/uslugi" ;; esac; }
        kontrola_restartu')
}
stare cups.service gdm.service "There are some services that should not be restarted:" "  dbus-broker.service"
sprawdz "U31a usługa na starej bibliotece: Napraw ją restartuje" '^uwaga\tRestart\t.*cups\.service.*\t\tsudo systemctl try-restart cups\.service$'
[ "$(grep -c . "$T/pods")" = 1 ] && ok "U31b jeden wiersz Restart" || zle "U31b: $(cat "$T/pods")"
stare gdm.service "There are some services that should not be restarted:" "  dbus-broker.service"
sprawdz "U31c same gdm i usługi tylko reboot: bez uwagi" '^ok\tRestart\t'
# U31f. Długa lista (30.12.2026: 34 usługi, sześć wierszy podsumowania) to dwie nazwy i liczba; Napraw obejmuje wszystkie.
stare a.service b.service c.service d.service e.service
sprawdz "U31f długa lista usług skrócona, polecenie pełne" '^uwaga\tRestart\tusługi na starych bibliotekach: a, b i 3 inne\t\tsudo systemctl try-restart a\.service b\.service c\.service d\.service e\.service$'
for p in "sudo systemctl try-restart cups.service" "sudo systemctl try-restart cups.service sshd.service"; do
    uruchom "dozwolona_naprawa '$p'" && ok "U31d dozwolone: $p" || zle "U31d odrzucone: $p"; done
for p in "sudo systemctl try-restart cups.service; rm -rf ~" "sudo systemctl try-restart" "sudo systemctl try-restart \$(id).service"; do
    uruchom "dozwolona_naprawa $(printf '%q' "$p")" && zle "U31e przepuszczone: $p" || ok "U31e odrzucone: $p"; done

# U32. Bezpieczeństwo: nowa usługa systemowa z oceną UNSAFE w systemd-analyze security. Na Fedorze
#      takich usług jest domyślnie kilkadziesiąt, więc uwaga dotyczy tylko zmiany względem poprzedniego przebiegu.
narazenie() {  # narazenie LINIA…: wynik systemd-analyze security, plik stanu w tym samym $T
    rm -f "$T/pods"; printf '%s\n' "UNIT EXPOSURE PREDICATE HAPPY" "$@" >"$T/analiza"
    out=$(uruchom 'systemd-analyze() { cat "$T/analiza"; }; kontrola_narazenia')
}
nowy; narazenie "auditd.service 9.4 UNSAFE x" "sshd.service 6.0 MEDIUM x"
[ ! -s "$T/pods" ] && ok "U32a pierwszy przebieg bez uwagi" || zle "U32a: $out | $(cat "$T/pods")"
narazenie "auditd.service 9.4 UNSAFE x" "sshd.service 9.6 UNSAFE x" "obca.service 9.8 UNSAFE x"
sprawdz "U32b nowa usługa UNSAFE" '^uwaga\tBezpieczeństwo\t.*obca\.service.*sshd\.service.*systemd-analyze security'
narazenie "auditd.service 9.4 UNSAFE x" "sshd.service 9.6 UNSAFE x" "obca.service 9.8 UNSAFE x"
[ ! -s "$T/pods" ] && ok "U32c bez zmian bez uwagi" || zle "U32c: $out | $(cat "$T/pods")"
# U32d. Skrót w podsumowaniu wymienia wszystkie nowe usługi (17.12.2026 skrót do pierwszego przecinka
#       zgubił user@0.service i zostawił „packagekit.service, krok 4”).
nowy; narazenie "auditd.service 9.4 UNSAFE x"; narazenie "auditd.service 9.4 UNSAFE x" "a.service 9.6 UNSAFE x" "b.service 9.8 UNSAFE x"
sprawdz "U32d skrót z wszystkimi nowymi usługami" '^uwaga\tBezpieczeństwo\t[^\t]*a\.service[^\t]*b\.service[^\t]*\t'
# U32e. Usługa, która działa tylko czasem (packagekit na żądanie, usbmuxd po podłączeniu telefonu), nie jest
#       nowa, gdy wraca po przebiegu, w którym jej nie było (15–18.12.2026 ta sama uwaga co rano).
nowy; narazenie "auditd.service 9.4 UNSAFE x" "packagekit.service 9.6 UNSAFE x"; narazenie "auditd.service 9.4 UNSAFE x"
narazenie "auditd.service 9.4 UNSAFE x" "packagekit.service 9.6 UNSAFE x"
[ ! -s "$T/pods" ] && ok "U32e powracająca usługa bez uwagi" || zle "U32e: $out | $(cat "$T/pods")"

# U33. Strony: kontrola adresów z klucza STRONY (20.12.2026 produkcja CYRBER nie miała monitoringu
# dostępności stron). Atrapy: curl zwraca kod HTTP, openssl datę końca certyfikatu za podaną liczbę dni.
strony() {  # strony KOD_HTTP DNI [KOD]: kontrola_stron dla dwóch adresów z atrapami
    uruchom "STRONY=(https://a.example https://b.example:8443/zdrowie)
        curl() { echo $1; }
        openssl() { case \$1 in s_client) cat >/dev/null; echo CERT ;;
            x509) cat >/dev/null; echo \"notAfter=\$(LC_ALL=C date -u -d '+$2 days' '+%b %e %H:%M:%S %Y GMT')\" ;; esac; }
        ${3:-:}; kontrola_stron"
}
nowy; out=$(strony 200 60)
[ ! -s "$T/pods" ] && grep -q '2' <<<"$out" && ok "U33a strony działają, certyfikaty ważne, bez uwagi" || zle "U33a: $out | $(cat "$T/pods")"
nowy; out=$(strony 503 60)
sprawdz "U33b kod HTTP spoza 2xx i 3xx" '^uwaga\tStrony\t.*a\.example.*503'
nowy; out=$(strony 000 60 'sleep() { :; }')
sprawdz "U33c brak odpowiedzi" '^uwaga\tStrony\t.*b\.example:8443/zdrowie'
# U33g. Jednorazowa odmowa połączenia nie daje uwagi: druga próba odpowiada.
nowy; out=$(uruchom 'STRONY=(https://a.example); sleep() { :; }; curl() { [ -e "$T/raz" ] && echo 200 || { : >"$T/raz"; echo 000; }; }
    openssl() { case $1 in s_client) cat >/dev/null; echo CERT ;; x509) cat >/dev/null; echo "notAfter=$(LC_ALL=C date -u -d "+60 days" "+%b %e %H:%M:%S %Y GMT")" ;; esac; }
    kontrola_stron')
[ ! -s "$T/pods" ] && ok "U33g druga próba po chwilowej odmowie" || zle "U33g: $out | $(cat "$T/pods")"
nowy; out=$(strony 200 10)
sprawdz "U33d certyfikat wygasa za mniej niż 21 dni" "^uwaga\tStrony\t.*a\.example.*TLS.*$(date -d '+10 days' +%d.%m)"
nowy; out=$(strony 000 60 'nmcli() { echo none; }; sleep() { :; }')
[ ! -s "$T/pods" ] && ok "U33e bez internetu kontrola pominięta bez uwagi" || zle "U33e: $out | $(cat "$T/pods")"
nowy; out=$(uruchom 'STRONY=(); curl() { echo 200; }; kontrola_stron')
[ -z "$out" ] && [ ! -s "$T/pods" ] && ok "U33f bez STRONY nic nie wypisuje" || zle "U33f: $out"
# U34. Sieć: klucz Tailscale wygasa za mniej niż 7 dni (decyzja Michała 20.12.2026); po wygaśnięciu laptop
# wypada z tailnetu bez ostrzeżenia. Atrapy łącza jak w falszywe_alarmy.sh, tailscale z KeyExpiry za podaną liczbę dni.
tailscale_za() {  # tailscale_za DNI|brak: raport_sieci z kluczem wygasającym za DNI dni albo bez daty
    local klucz=""
    [ "$1" != brak ] && klucz=', "KeyExpiry": "'"$(date -u -d "+$1 days" +%Y-%m-%dT%H:%M:%SZ)"'"'
    BEZ_PREDKOSCI=1 uruchom 'nmcli() { case "$*" in
        "-t -f NAME,TYPE,DEVICE connection show --active") echo "Kabel:802-3-ethernet:eth9" ;;
        "networking connectivity check") echo full ;; esac; }
    ping() { printf "10 packets transmitted, 10 received, 0%% packet loss\nrtt min/avg/max/mdev = 1.0/5.0/9.0/1.0 ms\n"; }
    resolvectl() { return 0; }; journalctl() { :; }; curl() { return 7; }
    tailscale() { echo '"'"'{"BackendState": "Stopped", "Self": {"HostName": "laptop"'"$klucz"'}}'"'"'; }; raport_sieci'
}
nowy; out=$(tailscale_za 3)
sprawdz "U34a klucz Tailscale wygasa za 3 dni" "^uwaga\tSieć\t.*Tailscale.*$(date -d '+3 days' +%d.%m)"
nowy; out=$(tailscale_za -2)
sprawdz "U34d klucz Tailscale już wygasł" "^uwaga\tSieć\t.*Tailscale.*$(date -d '-2 days' +%d.%m)"
nowy; out=$(tailscale_za 30)
grep -q Tailscale "$T/pods" && zle "U34b klucz ważny 30 dni dał uwagę: $(cat "$T/pods")" || ok "U34b klucz ważny 30 dni bez uwagi"
nowy; out=$(tailscale_za brak)
grep -q Tailscale "$T/pods" && zle "U34c klucz bez terminu dał uwagę: $(cat "$T/pods")" || ok "U34c klucz bez terminu bez uwagi"
# U35. Zdrowie: przy ANALIZA_AI=claude Claude Code bez logowania (decyzja Michała 20.12.2026). Analiza spraw
# biegnie w tle po podsumowaniu, więc bez tej uwagi wygasłe logowanie kończyło się samym brakiem opisów AI.
nowy; out=$(uruchom 'ANALIZA_AI=claude; timeout() { shift; "$@"; }; claude() { [ "$*" = "auth status --json" ] && echo "{\"loggedIn\": false}"; }; kontrola_logowania_ai')
sprawdz "U35a Claude Code niezalogowany" '^uwaga\tZdrowie\t.*claude auth login'
nowy; out=$(uruchom 'ANALIZA_AI=claude; timeout() { shift; "$@"; }; claude() { return 127; }; kontrola_logowania_ai')
sprawdz "U35b claude nie odpowiada" '^uwaga\tZdrowie\t.*claude auth login'
nowy; out=$(uruchom 'ANALIZA_AI=claude; timeout() { shift; "$@"; }; claude() { [ "$*" = "auth status --json" ] && printf "{\n  \"loggedIn\": true\n}\n"; }; kontrola_logowania_ai')
[ ! -s "$T/pods" ] && ok "U35c zalogowany bez uwagi" || zle "U35c: $out | $(cat "$T/pods")"
nowy; out=$(uruchom 'ANALIZA_AI=; claude() { return 1; }; kontrola_logowania_ai')
[ -z "$out" ] && [ ! -s "$T/pods" ] && ok "U35d bez ANALIZA_AI nic" || zle "U35d: $out"
# U35e. Sweep w terminalu: timeout puszcza claude w tle, a claude czytający terminal stawał na SIGTTIN
# i po 20 s kończył bez odpowiedzi, co dawało fałszywą uwagę o braku logowania (20.12.2026).
nowy; mkdir "$T/bin"; printf '#!/bin/bash\ncat >/dev/null\necho "{\\"loggedIn\\": true}"\n' >"$T/bin/claude"; chmod +x "$T/bin/claude"
out=$(L=$L PATH="$T/bin:$PATH" python3 -I -c 'import pty, sys; pty.spawn(sys.argv[1:])' bash -c "$(declare -f uruchom); uruchom 'ANALIZA_AI=claude; timeout() { shift; command timeout 3 \"\$@\"; }; kontrola_logowania_ai'")
[ ! -s "$T/pods" ] && ok "U35e zalogowany w terminalu bez uwagi" || zle "U35e: $out | $(cat "$T/pods")"

# U36. dnf czeka na odpowiedź (28.12.2026: 3879 s przy pytaniu [y/N], a raport podał „dnf 4059,7 s” i 78 min przebiegu).
# Czekanie nie wchodzi do czasu kroku ani przebiegu, a po progu przychodzi jeden dymek. Program w teście
# stoi 4 s w odczycie wejścia; prctl pozwala go podejrzeć także tam, gdzie Yama ogranicza ptrace (CI).
nowy; cat >"$T/pytanie.py" <<'PY'
import ctypes, os, sys
ctypes.CDLL(None).prctl(0x59616d61, ctypes.c_ulong(-1), 0, 0, 0)
print("pytanie [y/N]", flush=True); print("ostrzeżenie", file=sys.stderr, flush=True)
print("odpowiedź", os.read(0, 9).decode().strip()); sys.exit(7)
PY
out=$( { sleep 4; echo y; } | uruchom 'sudo() { [ "$1" = -n ] && shift; "$@"; }; notify-send() { echo dymek >>"$T/dymki"; }; PROG_CZEKANIA=2; CZASY=()
    KROK_START=$EPOCHREALTIME; KROK_NAZWA=System; start=$EPOCHREALTIME
    sudo_z_pytaniem python3 "$T/pytanie.py"; echo "kod $?"; odmierz dnf "$start"; echo "${CZASY[*]}"; echo "przebieg $SECONDS s"; zakoncz_krok')
grep -q 'odpowiedź y' <<<"$out" && grep -q ostrzeżenie <<<"$out" && grep -qx 'kod 7' <<<"$out" && ok "U36a pytanie, odpowiedź i kod bez zmian" || zle "U36a: $out"
grep -qE '^dnf [01],[0-9] s czekanie na odpowiedź [345] s$' <<<"$out" && ok "U36b czekanie osobno od czasu dnf" || zle "U36b: $out"
grep -qE '^przebieg [012] s$' <<<"$out" && grep -qE '⏱ System: [01],' "$T/log" && ok "U36c czas kroku i przebiegu bez czekania" || zle "U36c: $out | $(cat "$T/log")"
[ "$(grep -c dymek "$T/dymki" 2>/dev/null)" = 1 ] && ok "U36d jeden dymek po progu" || zle "U36d: $(cat "$T/dymki" 2>&1)"
nowy; out=$(uruchom 'sudo() { [ "$1" = -n ] && shift; "$@"; }; CZASY=(); sudo_z_pytaniem true; odmierz dnf "$EPOCHREALTIME"; echo "${CZASY[*]}"')
grep -qx 'dnf 0,0 s' <<<"$out" && ok "U36e bez pytania nic o czekaniu" || zle "U36e: $out"
# U36f. Każde polecenie dnf, które może zapytać, idzie przez sudo_z_pytaniem.
[ -z "$(grep -nE '(^|[^_])sudo dnf (upgrade|autoremove)' "$L/system.sh" "$L/sprzatanie.sh" | grep -v assumeno)" ] && ok "U36f pytania dnf mierzone" || zle "U36f dnf pyta poza pomiarem"

rm -rf "$S"/t.*; exit $wynik
