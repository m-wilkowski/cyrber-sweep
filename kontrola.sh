# sweep: kontrola stanu systemu (krok 4).
# Moduł wczytywany przez sweep; sam niczego nie uruchamia.
# shellcheck shell=bash

# uwaga_stanu GRUPA TEKST: linia z uwagą w kroku 4, która trafia też do podsumowania, skrócona do
# pierwszego przecinka albo nawiasu. 29.11.2026 usługi z błędami, SMART, SELinux i zapora stały
# tylko w kroku 4, a podsumowanie miało same ✓.
uwaga_stanu() {
    local krotko=${2%%, *}
    echo "   $ZN_UWAGA $2"
    wynik uwaga "$1" "$(t '%s, step 4' "${krotko%% (*}")" "$2"
}
# zglos_uwagi GRUPA: przepisuje wejście, a linie ze znacznikiem ZN_UWAGA (z awk) przekazuje do uwaga_stanu.
zglos_uwagi() {
    local linia
    while IFS= read -r linia; do
        case $linia in *"$ZN_UWAGA "*) uwaga_stanu "$1" "${linia#*"$ZN_UWAGA "}" ;; *) printf '%s\n' "$linia" ;; esac
    done
}

# w_tle NAZWA POLECENIE...: liczy wynik w tle, a z_tla z tymi samymi argumentami czeka na gotowy plik
# (podman system df mierzy każdy wolumen, 26.12.2026 z dockerem 103 s, dnf check 01.01.2027 25 s).
# Zamknięte wyjście i deskryptor blokady: do_logu czeka na koniec wyjścia, a blokada ma zniknąć razem z przebiegiem.
POMIARY=""
w_tle() {
    local nazwa=$1; shift
    [ -n "$POMIARY" ] || POMIARY=$(mktemp -d -t sweep-pomiary.XXXXXX)
    [ ! -e "$POMIARY/$nazwa.czesc" ] || return 0
    : >"$POMIARY/$nazwa.czesc"
    # Podpowłoka, bo do_logu potrzebuje niezmienionego $!.
    ( { "$@" >"$POMIARY/$nazwa.czesc"; : >"$POMIARY/$nazwa.gotowe"; } & ) >/dev/null 2>&1 9<&-
}
# Bez wcześniejszego w_tle liczy na miejscu.
z_tla() {
    local nazwa=$1; shift
    [ -n "$POMIARY" ] && [ -e "$POMIARY/$nazwa.czesc" ] || { "$@"; return; }
    until [ -e "$POMIARY/$nazwa.gotowe" ]; do sleep 0.2; done
    cat "$POMIARY/$nazwa.czesc"
}
rozmiary_kontenerow() { jako_wlasciciel "$1" system df --format '{{.Type}}|{{.Size}}|{{.Reclaimable}}' 2>/dev/null; }
zmierz_kontenery() { command -v "$1" >/dev/null || return 0; w_tle "$1" rozmiary_kontenerow "$1"; }

# Tylko raport: Docker i Podman trzymają obrazy projektów, więc nic tu nie kasujemy.
raport_kontenerow() {
    local narzedzie
    for narzedzie in docker podman; do
        command -v "$narzedzie" >/dev/null || continue
        # Zapytanie budzi docker.socket, a dockerd przy starcie podnosi kontenery z
        # restart=unless-stopped. 05.10.2026 tak wstał zatrzymany stack compose.
        if [ "$narzedzie" = docker ] && ! systemctl is-active -q docker.service; then
            echo "   docker: $(t 'stopped, skipping')"
            continue
        fi
        # Jedna linia po polsku zamiast „Images: 1.489GB, do odzyskania 499.3MB (34%)”.
        # Pod pkexec podman bez jako_wlasciciel liczył magazyn roota („obrazy 0 B”, 28.11.2026).
        z_tla "$narzedzie" rozmiary_kontenerow "$narzedzie" | awk -F'|' -v n="$narzedzie" \
            -v przecinek="$PRZECINEK" -v obrazy="$(t images)" -v kontenery="$(t containers)" -v wolumeny="$(t volumes)" \
            -v cache="$(t 'build cache')" -v odzysk="$(t reclaimable)" '
            function pl(s) { sub(/ *\(.*/, "", s); gsub(/\./, przecinek, s); sub(/[kKMGT]?B$/, " &", s); return s }
            { t = ($1 == "Images" ? obrazy : $1 == "Containers" ? kontenery : $1 == "Local Volumes" ? wolumeny : $1 == "Build Cache" ? cache : $1)
              o = o (o ? ", " : "") t " " pl($2) (pl($3) ~ /^0 / ? "" : " (" odzysk " " pl($3) ")") }
            END { if (o) print "   " n ": " o }' || true
    done
}

raport_dyskow() {
    local dysk
    # Jedna linia na dysk po polsku; uwaga przy teście innym niż PASSED, błędach nośnika,
    # ostrzeżeniu krytycznym albo zużyciu od 80%.
    for dysk in $(lsblk -dno NAME,TYPE | awk '$2 == "disk" && $1 !~ /^zram/ {print $1}'); do
        { sudo smartctl -H "/dev/$dysk"; sudo smartctl -A "/dev/$dysk"; } 2>/dev/null | awk -v d="/dev/$dysk" -v uwaga="$ZN_UWAGA" -v test_smart="$(t 'SMART test')" -v nieznany="$(t unknown)" -v zuzycie="$(t wear)" \
            -v nosnik="$(t 'media errors')" -v krytyczne="$(t 'critical warning')" -v nie_przeszedl="$(t 'SMART test failed, back up the data before anything else')" \
            -v wymiana="$(t 'time to plan a replacement')" '
            /self-assessment test result:/ { sub(/.*result: */, ""); test = $0 }
            /^Percentage Used:/ { zuz = $3 + 0; jest_zuz = 1 }
            /^Media and Data Integrity Errors:/ { bledy = $NF; jest_bl = 1 }
            /^Critical Warning:/ { kryt = $NF }
            END {
                printf "   %s: %s %s", d, test_smart, (test == "" ? nieznany : test)
                if (jest_zuz) printf ", %s %d%%", zuzycie, zuz
                if (jest_bl) printf ", %s %s", nosnik, bledy
                if (kryt != "") printf ", %s %s", krytyczne, kryt
                print ""
                if (test != "" && test != "PASSED") print "   " uwaga " " d ": " nie_przeszedl
                if (jest_bl && bledy + 0 > 0) print "   " uwaga " " d ": " nosnik ", sudo smartctl -a " d
                if (kryt != "" && kryt != "0x00") print "   " uwaga " " d ": " krytyczne " " kryt ", sudo smartctl -a " d
                if (zuz >= 80) print "   " uwaga " " d ": " zuzycie " " zuz "%, " wymiana
            }' | zglos_uwagi Zdrowie
    done
    if sudo btrfs device stats -c / >/dev/null 2>&1; then
        echo "   btrfs /: $(t 'no write, read or checksum errors')"
    else
        uwaga_stanu Zdrowie "btrfs /: $(t 'write, read or checksum errors:')"
        sudo btrfs device stats / | awk '$2 != 0' | sed 's/^/      /'
    fi
    # device stats widzi tylko błędy, na które trafił zwykły odczyt; scrub (btrfs-scrub.timer, co
    # miesiąc) czyta wszystko. Wpis usługi wypada z 12-dniowego dziennika, więc wynik ze statusu.
    local scrub kiedy dni bledy
    scrub=$(sudo btrfs scrub status / 2>/dev/null)
    kiedy=$(sed -n 's/^Scrub started: *//p' <<<"$scrub")
    bledy=$(sed -n 's/^Error summary: *//p' <<<"$scrub")
    if [ -z "$kiedy" ]; then
        uwaga_stanu Zdrowie "btrfs scrub: $(t 'no result, check btrfs-scrub.timer')"
        return 0
    fi
    dni=$(( ($(date +%s) - $(date -d "$kiedy" +%s)) / 86400 ))
    if [ "$bledy" != "no errors found" ]; then
        uwaga_stanu Zdrowie "btrfs scrub $(t 'from %s found errors: %s' "$(date -d "$kiedy" "+$FORMAT_DNIA")" "$bledy") (sudo btrfs scrub status -d /)"
    elif [ "$dni" -gt "$SCRUB_DNI" ]; then
        uwaga_stanu Zdrowie "btrfs scrub $(t '%s days ago, check btrfs-scrub.timer' "$dni")"
    else
        echo "   btrfs scrub: $(t '%s, no errors' "$(date -d "$kiedy" "+$FORMAT_DNIA")")"
    fi
}

# blok NAZWA: nagłówek grupy sprawdzeń w kroku 4 (koloruje go filtr ekranu).
blok() { printf '\n── %s\n' "$1"; }

# --- Restart --------------------------------------------------------------------------------

# Komunikaty dnf o ładowaniu repozytoriów, które nie należą do wyniku polecenia.
SZUM_DNF='^(Updating and loading repositories|Repositories loaded|Last metadata expiration check)'

kontrola_restartu() {
    echo "-- $(t 'Restart needed:')"
    # -C: bez tego dnf pobiera metadane od nowa (02.10.2026: 71 s, z czego 62 s jedno repo zewnętrzne).
    # Werdykt z tekstu, nie z kodu wyjścia: brak cache'u dla jednego repo też dawał kod 1
    # i fałszywe „TAK” (05.10.2026, 10 minut po reboocie).
    local restart jadro akmod cache=(-C "${DNF_ZRODLO[@]}")
    restart=$(sudo env LC_ALL=C dnf -C "${DNF_ZRODLO[@]}" needs-restarting -r 2>&1)
    # Powtórka bez -C pobiera metadane i wypisuje paski postępu; log dostaje powód powtórki,
    # a lista pakietów tylko linie „  * nazwa” (07.10.2026 paski trafiły na listę).
    if ! grep -qE 'Reboot is required|should not be necessary' <<<"$restart"; then
        echo "   ($(t 'dnf cache incomplete, downloading metadata: %s' "$(grep -vE "$SZUM_DNF" <<<"$restart" | head -1)"))"
        restart=$(sudo env LC_ALL=C dnf needs-restarting -r 2>&1)
        cache=()
    fi
    jadro=$(rpm -q --qf '%{VERSION}-%{RELEASE}.%{ARCH}\n' kernel-core 2>/dev/null | sort -V | tail -1)
    if grep -q 'should not be necessary' <<<"$restart"; then
        echo "   $ZN_NIE"
    elif grep -q 'Reboot is required' <<<"$restart"; then
        echo "   $ZN_UWAGA $(t 'YES, updated since boot:')"
        grep -E '^ +\* ' <<<"$restart" | sed 's/^ */      /'
        if grep -qE '^ +\* kernel-core$' <<<"$restart"; then
            wynik uwaga Restart "$(t 'needed, new kernel %s' "${jadro%%-*}")" "" "systemctl reboot"
        else
            # 23.10.2026 podsumowanie wymieniało 22 pakiety firmware jednym ciągiem.
            local pakiety ile
            pakiety=$(grep -E '^ +\* ' <<<"$restart" | sed 's/^ *\* //')
            ile=$(wc -l <<<"$pakiety")
            if ! grep -qv -- '-firmware' <<<"$pakiety"; then
                wynik uwaga Restart "$(tn "$ile" 'needed, new firmware (%d package)' 'needed, new firmware (%d packages)' "$ile")" "" "systemctl reboot"
            elif [ "$ile" -gt 4 ]; then
                # 16.11.2026 przy 4 pakietach wyszło „i 1 innych”; cztery nazwy mieszczą się w linii.
                wynik uwaga Restart "$(tn $((ile - 3)) 'needed: %s and %d other' 'needed: %s and %d others' "$(head -3 <<<"$pakiety" | paste -sd, | sed 's/,/, /g')" $((ile - 3)))" "" "systemctl reboot"
            else
                wynik uwaga Restart "$(t 'needed: %s' "$(paste -sd, <<<"$pakiety" | sed 's/,/, /g')")" "" "systemctl reboot"
            fi
        fi
    else
        echo "   $(t 'Check failed:')"
        tail -3 <<<"$restart" | sed 's/^/      /'
        wynik info Restart "$(t 'check failed')"
    fi
    # akmods buduje moduły jądra po transakcji dnf; bez nich sterownik nie wstanie po reboocie.
    for akmod in $(rpm -qa --qf '%{NAME}\n' 'akmod-*' 2>/dev/null); do
        rpm -q "kmod-${akmod#akmod-}-$jadro" >/dev/null 2>&1 ||
            uwaga_stanu Zdrowie "$(t 'no module %s for kernel %s, before restarting: %s' "kmod-${akmod#akmod-}" "$jadro" "sudo akmods --kernels $jadro")"
    done

    echo
    # Reboot obejmuje tylko jądro, glibc i systemd; usługa na starej bibliotece też wymaga restartu.
    echo "-- $(t 'Services running on old libraries:')"
    local uslugi
    # Lista bierze tylko nazwy jednostek i nagłówek „should not be restarted”: 16.11.2026 w 18
    # z 20 logów stała tu linia „Last metadata expiration check”, a z polskim locale dnf pisze
    # komunikaty o repozytoriach po polsku. LC_ALL=C trzyma angielski nagłówek dla awk niżej.
    uslugi=$(sudo env LC_ALL=C dnf "${cache[@]}" needs-restarting -s 2>&1 |
        grep -E '\.(service|socket|timer|mount|scope|target|path)$|should not be restarted')
    # dnf wypisuje usługi, których nie wolno restartować, pod angielskim nagłówkiem z wcięciem;
    # dopisujemy im „(tylko reboot)”, żeby lista była jednolita.
    local lista_uslug liczba_uslug
    lista_uslug=$(grep . <<<"$uslugi" | awk -v tylko="$(t '(reboot only)')" '
        /should not be restarted/ { reboot = 1; next }
        reboot && /^ +/ { sub(/^ +/, ""); print $0 " " tylko; next }
        { reboot = 0; print }')
    liczba_uslug=$(grep -c . <<<"$lista_uslug")
    if [ "$liczba_uslug" -eq 0 ]; then
        echo "   $ZN_BRAK"
    elif [ "$liczba_uslug" -gt 8 ] && grep -q 'Reboot is required' <<<"$restart"; then
        # Po aktualizacji systemd albo glibc na liście ląduje prawie wszystko (20.10.2026: 31 usług);
        # i tak odświeży je restart, więc ekran dostaje liczbę, a pełna lista idzie do logu.
        echo "   $(tn "$liczba_uslug" '%d service; a restart refreshes all (list in the log)' '%d services; a restart refreshes all (list in the log)' "$liczba_uslug")"
        sed 's/^/      /' <<<"$lista_uslug" | tylko_do_logu
    else
        sed 's/^/   /' <<<"$lista_uslug"
    fi
    # gdm na starej mesie = także gnome-shell bieżącej sesji; restart gdm.service zamyka sesję.
    grep -qx 'gdm.service' <<<"$uslugi" &&
        echo "   $(t '(logging out refreshes the GNOME session, gdm itself the next reboot; restarting gdm.service closes the session)')"
    # Bez rebootu usługa na starej bibliotece zostaje taka do restartu (14.12.2026 cups.service po
    # libcupsfilters, a podsumowanie pisało „niepotrzebny”). gdm i usługi „tylko reboot” zostają poza poleceniem.
    grep -q 'should not be necessary' <<<"$restart" || return 0
    local do_restartu nazwy ile
    do_restartu=$(grep -vE ' |^gdm\.service$' <<<"$lista_uslug" | paste -sd' ')
    if [ -n "$do_restartu" ]; then
        nazwy=${do_restartu// /, } ile=$(wc -w <<<"$do_restartu")
        # Pełna lista jest w kroku 4; 30.12.2026 34 nazwy zajęły sześć wierszy podsumowania.
        [ "$ile" -gt 4 ] && nazwy="$(cut -d' ' -f1-2 <<<"$do_restartu" | sed 's/\.service//g; s/ /, /g') $(tn $((ile - 2)) 'and %d more' 'and %d more' $((ile - 2)))"
        wynik uwaga Restart "$(t 'services on old libraries: %s' "$nazwy")" "" "sudo systemctl try-restart $do_restartu"
    else
        wynik ok Restart "$(t 'not needed')"
    fi
}

# --- Bezpieczeństwo i kopie -----------------------------------------------------------------

# Kopia restic (backup-restic.timer, codziennie). Wiek z dziennika, bo systemd po
# restarcie menedżera użytkownika gubi znaczniki czasu usługi.
kontrola_kopii() {
    echo "-- $(t 'Backup (restic):')"
    # Sprawdzenie dotyczy kopii z usługi użytkownika backup-restic; bez niej tylko informacja.
    if [ ! -f "$HOME/.config/systemd/user/backup-restic.service" ]; then
        echo "   $(t 'No backup-restic service, backups not checked.')"
        wynik info Kopia "$(t 'no backup-restic service, not checked')"
        return 0
    fi
    local linia kiedy kod godzin timer=1 spr_kiedy="" spr_kod="" spr_dni=0
    linia=$(journalctl _UID="$UID_WLASCICIELA" _SYSTEMD_USER_UNIT=backup-restic.service -q --no-pager \
        -o short-unix -g 'Kopia zakończona' 2>/dev/null | tail -1)
    if [ -z "$linia" ]; then
        echo "   $ZN_UWAGA $(t 'the journal has no trace of a successful backup (check: backup-restic snapshots)')"
        wynik uwaga Kopia "$(t 'no trace in the journal')" "" "systemctl --user start backup-restic.service"
        return 0
    fi
    kiedy=${linia%%.*}
    kod=$(sed -n 's/.*(kod \([0-9]*\)).*/\1/p' <<<"$linia")
    godzin=$(( ($(date +%s) - kiedy) / 3600 ))
    echo "   $(t 'Last: %s, %s h ago, code %s' "$(date -d "@$kiedy" "+$FORMAT_DNIA %H:%M")" "$godzin" "$kod")"
    systemctl_uz is-enabled -q backup-restic.timer 2>/dev/null ||
        { timer=0; echo "   $ZN_UWAGA backup-restic.timer $(t 'is disabled, backups do not run by themselves')"; }
    # restic check w niedzielę (backup-restic) zapisuje czas i kod; sama kopia nie mówi, czy da się ją odtworzyć.
    [ -f "$HOME/.local/state/restic-check" ] && read -r spr_kiedy spr_kod <"$HOME/.local/state/restic-check"
    if [ -z "$spr_kiedy" ]; then
        echo "   $(t 'Repository check: not yet (restic check on Sunday after the backup)')"
    else
        spr_dni=$(( ($(date +%s) - spr_kiedy) / 86400 ))
        echo "   $(t 'Repository check: %s, code %s' "$(date -d "@$spr_kiedy" "+$FORMAT_DNIA")" "$spr_kod")"
        [ "$spr_kod" != 0 ] && echo "   $ZN_UWAGA restic check $(t 'reported an error:') journalctl --user -u backup-restic"
        [ "$spr_dni" -gt 14 ] && echo "   $ZN_UWAGA $(t 'last repository check %s days ago:' "$spr_dni") journalctl --user -u backup-restic"
    fi
    if [ "$godzin" -gt 48 ]; then
        echo "   $ZN_UWAGA $(t 'last backup more than 2 days ago:') journalctl --user -u backup-restic"
        wynik uwaga Kopia "restic $(t '%s h ago' "$godzin")" "" "systemctl --user start backup-restic.service"
    elif [ "$kod" != 0 ] && [ "$kod" != 3 ]; then
        wynik uwaga Kopia "restic $(t 'ended with code %s' "$kod")" "" "systemctl --user start backup-restic.service"
    elif [ "$timer" -eq 0 ]; then
        wynik uwaga Kopia "backup-restic.timer $(t 'disabled, step 4')" "" "systemctl --user enable --now backup-restic.timer"
    elif [ -n "$spr_kod" ] && [ "$spr_kod" != 0 ]; then
        wynik uwaga Kopia "restic check $(t 'reported an error, step 4')"
    elif [ "$spr_dni" -gt 14 ]; then
        wynik uwaga Kopia "restic check $(t '%s days ago, step 4' "$spr_dni")"
    else
        wynik ok Kopia "restic $(t '%s h ago' "$godzin")"
    fi
}

# Akcja dnf5, która robi migawki pre/post przy każdej transakcji.
AKCJE_SNAPPERA=/etc/dnf/libdnf5-plugins/actions.d/snapper.actions

# Jedna linia zamiast tabeli: liczba migawek, ostatnia migawka i ostatnia para sweep.
kontrola_migawek() {
    local lista
    if ! ma_snappera; then
        echo "-- $(t 'Snapshots:')"
        uwaga_stanu Bezpieczeństwo "$(t 'no snapper with a root configuration, updates run without snapshots to roll back (snapper -c root create-config /)')"
        return 0
    fi
    lista=$(sudo snapper --csvout -c root list --columns number,type,pre-number,date,description 2>/dev/null | tail -n +2)
    if [ -z "$lista" ]; then
        echo "-- $(t 'Snapshots:')"
        uwaga_stanu Bezpieczeństwo "$(t 'snapper showed no snapshots (sudo snapper -c root list)')"
    else
        awk -F, -v dzien="$FORMAT_DNIA" -v migawki="$(t 'Snapshots:')" -v z="$(t from)" -v ostatnia="$(t last)" \
            -v para_sweep="$(t 'sweep pair')" -v ostatnia_para="$(t 'last sweep pair')" '
            function kiedy(d,  s) { s = dzien; sub(/%d/, substr(d, 9, 2), s); sub(/%m/, substr(d, 6, 2), s); return s " " substr(d, 12, 5) }
            $1 > 0 { n++; nr = $1; ost = $1 " " z " " kiedy($4) " (" $5 ")" }
            $2 == "post" && $5 ~ /^(porzadki|sweep)/ { para = $3 "→" $1 " " z " " kiedy($4); nr_pary = $1 }
            # Gdy ostatnia migawka to post z sweep, wystarczy sama para.
            END { printf "-- %s %d, %s\n", migawki, n, (nr == nr_pary ? ostatnia_para " " para : ostatnia " " ost (para ? "; " para_sweep " " para : "")) }' <<<"$lista"
    fi
    # Hook jest ręczny, żaden pakiet go nie pilnuje; upgrade Fedory może go zgubić.
    [ -f "$AKCJE_SNAPPERA" ] ||
        uwaga_stanu Bezpieczeństwo "$(t 'dnf does not take pre/post snapshots (no %s)' "$AKCJE_SNAPPERA")"
}

# SELinux w trybie enforcing, odmowy według procesu. 16-18.10.2026 snapperd zebrał
# 5 tys. odmów na obrazach maszyn libvirt w migawkach i nic tego nie pokazywało.
# Okno zaczyna się od poprzedniego przebiegu (pierwszy przebieg: doba), więc każda odmowa trafia do
# raportu raz; przy oknie doby 18.12.2026 popołudniowy przebieg powtórzył odmowy poprawione rano.
kontrola_selinux() {
    echo "-- SELinux:"
    local tryb odmowy plik="$KATALOG_LOGOW/selinux.ostatnio" start od=-24h okres poprzednio=""
    start=$(date +%s)
    [ -f "$plik" ] && poprzednio=$(jako_wlasciciel cat -- "$plik")
    if [[ $poprzednio =~ ^[0-9]+$ ]]; then
        od=$(date -d "@$poprzednio" '+%Y-%m-%d %H:%M:%S')
        okres=$(t 'since the previous run (%s)' "$(date -d "@$poprzednio" "+$FORMAT_DNIA %H:%M")")
    else
        okres=$(t 'from the last day')
    fi
    echo "$start" | do_pliku_wlasciciela "$plik"
    tryb=$(getenforce 2>/dev/null)
    if [ "$tryb" = Enforcing ]; then
        echo "   $(t 'Mode: %s' enforcing)"
    else
        uwaga_stanu Bezpieczeństwo "$(t 'SELinux in %s mode, does not protect the system' "${tryb:-$(t 'an unknown')}")"
    fi
    odmowy=$(journalctl -q --no-pager --since "$od" -t audit -t kernel 2>/dev/null | grep 'avc:  denied' |
        sed -n 's/.*comm="\([^"]*\)".*scontext=[^:]*:[^:]*:\([^:]*\):.*tcontext=[^:]*:[^:]*:\([^:]*\):[^ ]*\( tclass=\([a-z_]*\)\)\{0,1\}.*/\1 \3 \2 \5/p' |
        sort | uniq -c | sort -rn)
    if [ -z "$odmowy" ]; then
        echo "   $(t 'Denials %s: none' "$okres")"
        return 0
    fi
    # Znany szum: snapperd porównuje migawki, w których leżą obrazy maszyn libvirt.
    # Drugi znany szum: kontenery. Przy awarii w kontenerze systemd-coredump nie może czytać
    # jego procesu, a procesy kontenera (scontext container_init_t) odbijają się od plików hosta
    # (22.10.2026: 231 odmów razem z 231 awariami dwóch usług w kontenerze).
    # Trzeci: powłoka z NoNewPrivileges (np. sandbox narzędzia CLI) uruchamia docker albo podmana
    # i dostaje odmowę nnp_transition do container_runtime_t (26.10.2026).
    # Czwarty: pasta/passt (sieć rootless podmana) przy zatrzymaniu kontenera wysyła sigkill
    # do procesu unconfined_t i obrywa odmowę pasta_t → unconfined_t. Kontener i tak gaśnie,
    # to znana kosmetyczna luka container-selinux (04.11.2026, 74 odmowy po dniu z kontenerami).
    # Piąty: ta sama pasta przeszukuje katalogi z PATH (home_bin_t, a po drodze ~/.local z gconf_home_t), 04.12.2026.
    # Szósty: urządzenia bez etykiety. Przy starcie journald, zram-generator, usługi systemd, lvm, ethtool
    # i restorecon sięgają do /dev, zanim udev nada etykiety (device_t; 06.12.2026 14 odmów na start),
    # a katalogu /dev/accel z NPU AMD (accelerator_device_t) polityka Fedory 45 nie przewiduje
    # dla nikogo (05.12.2026 Claude Code i ls, 06.12.2026 udev, lvm, restorecon).
    # Siódmy: zamknięty kontener (container_t) próbuje zamontować devpts i czyta klucze sesji, z której wystartował.
    # Ósmy: nft i pasta piszą do pliku w ~/.cache, do którego powłoka przekierowała wyjście (26 i 28.12.2026).
    # Klasa obiektu zawęża wyjątek: ten sam kontener przy procesie albo pliku hosta nadal daje uwagę.
    local inne
    inne=$(awk '!($2 == "snapperd" || $3 == "container_init_t" || $4 == "container_init_t" ||
                  ($3 == "container_runtime_t" && $4 == "unconfined_t") ||
                  ($4 == "pasta_t" && ($3 == "unconfined_t" || $3 == "home_bin_t" || $3 == "gconf_home_t")) ||
                  ($4 == "container_t" && ($3 " " $5 == "devpts_t filesystem" || $3 " " $5 == "spc_t key")) ||
                  (($2 == "nft" && $4 == "iptables_t" || $4 == "pasta_t") && $3 " " $5 == "cache_home_t file") ||
                  $3 == "device_t" || $3 == "accelerator_device_t")' <<<"$odmowy")
    # Same znane przypadki: jedna linia, lista do logu (29.11.2026 pięć linii objaśnień co przebieg).
    if [ -z "$inne" ]; then
        echo "   $(t 'Denials %s: %s, all known cases (list in the log)' "$okres" "$(awk '{ s += $1 } END { print s }' <<<"$odmowy")")"
        awk '{ printf "      %d× %s → %s\n", $1, $2, $3 }' <<<"$odmowy" | tylko_do_logu
    else
        echo "   $(t 'Denials %s outside known cases (process, target type):' "$okres")"
        head -5 <<<"$inne" | awk '{ printf "      %d× %s → %s\n", $1, $2, $3 }'
        uwaga_stanu Bezpieczeństwo "SELinux: $(t 'denials outside known cases, details: %s' "journalctl -t audit -t kernel -g 'avc:  denied' --since '$od'")"
    fi
}

# poprawka_zainstalowana NAZWA-[EPOKA:]WERSJA-WYDANIE.ARCH: zainstalowana jest ta wersja pakietu
# o tej architekturze albo nowsza. Wersje idą do kodu lua w rpm -E, a pochodzą z metadanych repozytoriów
# (Sweep działa też jako root), więc przechodzą tylko znaki dozwolone przez rpm w EVR, bez apostrofów.
poprawka_zainstalowana() {
    local nazwa=${1%-*-*} arch=${1##*.} wersja zainstalowane w evr='^[0-9]+:[A-Za-z0-9._+~^-]+$'
    wersja=${1#"$nazwa"-}; wersja=${wersja%.*}
    [[ $wersja == *:* ]] || wersja=0:$wersja
    [[ $wersja =~ $evr ]] || return 1
    zainstalowane=$(rpm -q --qf '%{EPOCHNUM}:%{VERSION}-%{RELEASE}\n' "$nazwa.$arch") || return 1
    while read -r w; do
        [[ $w =~ $evr ]] && [ "$(rpm -E "%{lua: print(rpm.vercmp('$w', '$wersja'))}")" -ge 0 ] && return 0
    done <<<"$zainstalowane"
    return 1
}

kontrola_zapory() {
    echo "-- $(t 'Firewall and security fixes:')"
    if [ "$(firewall-cmd --state 2>/dev/null)" = running ]; then
        echo "   firewalld $(t 'is running, default zone %s' "$(firewall-cmd --get-default-zone 2>/dev/null)")"
    else
        uwaga_stanu Bezpieczeństwo "firewalld $(t 'is not running')"
    fi
    local lista poprawki jadro kod
    # Bez sprawdzenia kodu błąd dnf dawał pustą listę i fałszywe „wszystkie zainstalowane”.
    lista=$(dnf -C updateinfo list --security 2>/dev/null)
    kod=$?
    # --status nie zna źródła z ostatniego kroku 1, więc zwykłe źródło może nie mieć jeszcze cache.
    if [ "$kod" -ne 0 ]; then
        sudo -n dnf makecache -q "${DNF_OPCJE[@]}" "${DNF_ZRODLO[@]}" >/dev/null 2>&1
        lista=$(dnf -C updateinfo list --security 2>/dev/null)
        kod=$?
    fi
    if [ "$kod" -ne 0 ]; then
        uwaga_stanu Bezpieczeństwo "$(t 'security fix check failed (dnf -C updateinfo, code %s)' "$kod")"
        return 0
    fi
    lista=$(awk 'NR > 1 && NF >= 3 {print $1, $4}' <<<"$lista")
    # dnf5 porównuje pakiety instalowane równolegle (jądro) z działającą wersją. 27 i 28.10.2026
    # po instalacji jądra wychodziło „czeka 6 poprawek” (6 podpakietów kernel) aż do restartu.
    # Zgłasza też jądra pominięte przy aktualizacji (7.3.3 przy zainstalowanym 7.3.6, 29.11.2026).
    jadro=$(while read -r id pakiet; do poprawka_zainstalowana "$pakiet" && echo "$id"; done <<<"$lista" | sort -u | grep -c .)
    poprawki=$(while read -r id pakiet; do poprawka_zainstalowana "$pakiet" || echo "$id"; done <<<"$lista" | sort -u | grep -c .)
    if [ "$poprawki" -gt 0 ]; then
        echo "   $ZN_UWAGA $(tn "$poprawki" '%d security fix waiting (list: dnf updateinfo list --security)' '%d security fixes waiting (list: dnf updateinfo list --security)' "$poprawki")"
        # 17.11.2026 ta UWAGA stała tylko w kroku 4, a podsumowanie miało same ✓.
        wynik uwaga Poprawki "$(tn "$poprawki" '%d security fix waiting, step 4' '%d security fixes waiting, step 4' "$poprawki")" "" "sudo dnf upgrade --security"
    elif [ "$jadro" -gt 0 ]; then
        echo "   $(t 'Security fixes: installed, the kernel takes effect after a restart')"
    else
        echo "   $(t 'Security fixes: all installed')"
    fi
}

# Poziom bezpieczeństwa platformy (fwupd HSI). Niski poziom bywa świadomym wyborem (np. wyłączony
# Secure Boot), więc uwaga pojawia się tylko przy zmianie poziomu względem poprzedniego przebiegu.
kontrola_hsi() {
    local hsi znacznik="$KATALOG_LOGOW/hsi.ostatnio" poprzednio
    command -v fwupdmgr >/dev/null || return 0
    hsi=$(fwupdmgr security --no-unreported-check 2>/dev/null | grep -oE 'HSI:[0-9]' | head -1)
    if [ -z "$hsi" ]; then
        echo "-- $(t 'Platform:') fwupdmgr security $(t 'gave no HSI level')"
        return 0
    fi
    poprzednio=$(cat "$znacznik" 2>/dev/null)
    if [ -n "$poprzednio" ] && [ "$poprzednio" != "$hsi" ]; then
        echo "-- $(t 'Platform:')"
        uwaga_stanu Bezpieczeństwo "$(t 'platform security level changed from %s to %s (fwupdmgr security)' "$poprzednio" "$hsi")"
    else
        echo "-- $(t 'Platform:') $(t '%s, unchanged' "$hsi")"
    fi
    echo "$hsi" | do_pliku_wlasciciela "$znacznik"
    return 0
}

# Narażenie usług systemowych (systemd-analyze security). Na Fedorze kilkadziesiąt usług ma domyślnie
# ocenę UNSAFE, więc uwaga dotyczy tylko usług, których żaden wcześniejszy przebieg z tą oceną nie widział,
# np. nowo zainstalowanego demona bez ograniczeń. Plik stanu zbiera wszystkie widziane usługi, bo część
# działa tylko czasem (packagekit na żądanie, usbmuxd po podłączeniu telefonu) i wracałaby jako nowa.
kontrola_narazenia() {
    local plik="$KATALOG_LOGOW/narazenie.ostatnio" teraz nowe znane
    command -v systemd-analyze >/dev/null || return 0
    teraz=$(systemd-analyze security --no-pager 2>/dev/null | awk '$3 == "UNSAFE" { print $1 }' | sort)
    # Plik w ~ czyta właściciel, bo pod pkexec root wpisałby do niego treść celu podmienionego dowiązania.
    [ -f "$plik" ] && znane=$(jako_wlasciciel cat -- "$plik")
    if [ -f "$plik" ] && nowe=$(comm -13 - <(echo "$teraz") <<<"$znane" | grep .); then
        echo "-- $(t 'System services:')"
        uwaga_stanu Bezpieczeństwo "$(t 'new services rated UNSAFE: %s (systemd-analyze security UNIT)' "$(paste -sd' ' <<<"$nowe")")"
    else
        echo "-- $(t 'System services:') $(t '%s rated UNSAFE, no new ones' "$(grep -c . <<<"$teraz")")"
    fi
    [ -f "$plik" ] && teraz=$(sort -u - <<<"$teraz"$'\n'"$znane")
    echo "$teraz" | do_pliku_wlasciciela "$plik"
}

kontrola_bezpieczenstwa() {
    local t
    t=$EPOCHREALTIME; kontrola_kopii; odmierz "$(t backup)" "$t"
    echo
    kontrola_migawek
    echo
    kontrola_selinux
    echo
    t=$EPOCHREALTIME; kontrola_zapory; odmierz "$(t firewall)" "$t"
    echo
    kontrola_hsi
    echo
    kontrola_narazenia
}

# --- Zdrowie --------------------------------------------------------------------------------

kontrola_uslug() {
    echo "-- $(t 'Failed services:')"
    local systemowe uzytkownika
    systemowe=$(systemctl --failed --no-legend --plain 2>/dev/null)
    uzytkownika=$(systemctl_uz --failed --no-legend --plain 2>/dev/null)
    # Jednostka, która padła i potem nie przeszła, często nie ma już stanu failed (10.12.2026
    # biddesk-kopia.service padła przed zalogowaniem, a o 07:48 sweep nie widział błędu). Ostatni wynik
    # zadania start z tego uruchomienia systemu; awarie przy wyłączaniu należą do poprzedniego.
    local z_dziennika
    # Pola dziennika może wpisać każdy proces, więc tylko wpisy menedżerów: PID 1 i systemd w user@UID.
    local zadanie="MESSAGE_ID=39f53479d3a045ac8e11786248231fbf JOB_TYPE=start"
    z_dziennika=$(journalctl -b -q --no-pager --since -24h $zadanie _PID=1 + $zadanie _UID="$UID_WLASCICIELA" _COMM=systemd \
            _SYSTEMD_UNIT="user@$UID_WLASCICIELA.service" -o json --output-fields=UNIT,USER_UNIT,JOB_RESULT 2>/dev/null | python3 -c '
import json, re, sys, time
ostatni = {}
for linia in sys.stdin:
    a = json.loads(linia)
    uzytkownika = "USER_UNIT" in a
    ostatni[(a.get("USER_UNIT") or a.get("UNIT"), uzytkownika)] = (a.get("JOB_RESULT"), int(a["__REALTIME_TIMESTAMP"]) // 10**6)
for (j, uz), (wynik, kiedy) in sorted(ostatni.items()):
    if wynik == "failed" and re.fullmatch(r"[-A-Za-z0-9:_.@]+\.(service|socket|timer|mount|path|target|scope|slice)", j or ""):
        print(j, time.strftime("%H:%M", time.localtime(kiedy)), "journalctl --user -u" if uz else "journalctl -u")' \
        | grep -vFf <(awk '{print $1 " "}' <<<"$systemowe$uzytkownika" | grep -v '^ $'))
    # Usługa z systemd-run zatrzymana poleceniem stop to skończona próba, nawet gdy wyszła z kodem 1
    # (28.12.2026 vigilia-gui.service). „Stopping” w dzienniku tego uruchomienia odróżnia ją od awarii.
    local wlasciwosci uruchomienie zatrzymane="" pozostale="" linia
    while read -r linia; do
        wlasciwosci=$(systemctl_uz show -p Transient -p InvocationID "${linia%% *}" 2>/dev/null)
        uruchomienie=$(sed -n 's/^InvocationID=//p' <<<"$wlasciwosci")
        if [ -n "$uruchomienie" ] && grep -qx 'Transient=yes' <<<"$wlasciwosci" &&
            journalctl -b -q --no-pager MESSAGE_ID=de5b426a63be47a7b6ac3eaac82e2f6f JOB_TYPE=stop _COMM=systemd \
                USER_INVOCATION_ID="$uruchomienie" 2>/dev/null | grep -q .; then
            zatrzymane+="   $(t '%s: started with systemd-run and stopped, nothing to do' "${linia%% *}")"$'\n'
        else
            pozostale+="$linia"$'\n'
        fi
    done < <(grep . <<<"$uzytkownika")
    uzytkownika=${pozostale%$'\n'}
    if [ -z "$systemowe$uzytkownika$z_dziennika$zatrzymane" ]; then
        echo "   $ZN_BRAK"
        return 0
    fi
    printf '%s' "$zatrzymane"
    # Jednostka użytkownika potrzebuje poleceń z --user.
    local opis='NF { j = $1; o = ""; for (i = 5; i <= NF; i++) o = o " " $i
        printf "   %s %s %s (%s)%s\n", uwaga, j, z_bledem, ($2 == "not-found" ? nie_ma " " reset " " j : dziennik " " j), (o != " " j && o != "" ? ":" o : "") }'
    local teksty=(-v uwaga="$ZN_UWAGA" -v z_bledem="$(t failed)" -v nie_ma="$(t 'the service is gone, enough to run:')")
    { awk "${teksty[@]}" -v reset="sudo systemctl reset-failed" -v dziennik="journalctl -u" "$opis" <<<"$systemowe"
      awk "${teksty[@]}" -v reset="systemctl --user reset-failed" -v dziennik="journalctl --user -u" "$opis" <<<"$uzytkownika"
      local j kiedy dziennik
      while read -r j kiedy dziennik; do
          [ -n "$j" ] || continue
          echo "   $ZN_UWAGA $j $(t 'failed at %s and has not succeeded since' "$kiedy") ($dziennik $j)"
      done <<<"$z_dziennika"; } | zglos_uwagi Zdrowie
}

# Awarie programów z 7 dni (systemd-coredump). Ten sam program kilka dni z rzędu albo seria z ostatniej doby = trwały problem.
kontrola_awarii() {
    echo "-- $(t 'Program crashes in 7 days:')"
    local awarie
    # Kontener rozpoznajemy po cgroup procesu (libpod, docker, machine.slice). 22.10.2026 usługa
    # w kontenerze padła 231 razy w kwadrans i straszył w raporcie dzień po usunięciu kontenera.
    # Po UID się nie da: 24.11.2026 anydesk.service na hoście miał dynamiczny UID 60578 spoza
    # /etc/passwd i raport schował jego regularne awarie jako „w kontenerze”. Awarie programu, którego
    # na hoście już nie ma (anydesk odinstalowany po 24.11), nie wymagają reakcji i znikają z listy.
    awarie=$(journalctl -q --no-pager --since -7d MESSAGE_ID=fc2e22bc6ee647b6b90729ab34a250b1 -o json \
            --output-fields=COREDUMP_EXE,COREDUMP_CGROUP,COREDUMP_CMDLINE,COREDUMP_TIMESTAMP 2>/dev/null | FORMAT_DNIA=$FORMAT_DNIA python3 -c '
import json, os, re, sys, time
grupy = {}
# Awaria interpretera należy do skryptu: pierwszy argument bez „-”, chyba że wcześniej jest kod (-c, -e, -m, -p).
# systemd-coredump zapisuje polecenie ze znakami specjalnymi w postaci $\x27...\x27.
def skrypt(exe, polecenie):
    if not re.match(r"(node|python|perl|ruby|bash|sh|php|deno|bun)[\d.-]*$", os.path.basename(exe)):
        return ""
    for arg in polecenie.removeprefix("$\x27").removesuffix("\x27").split()[1:]:
        if re.match(r"-[cemp]|--(eval|print)", arg):
            return ""
        if not arg.startswith("-"):
            return arg
    return ""
for linia in sys.stdin:
    a = json.loads(linia)
    if "COREDUMP_EXE" not in a or "COREDUMP_TIMESTAMP" not in a:
        continue
    kont = int(bool(re.search(r"libpod-|docker-|machine\.slice", a.get("COREDUMP_CGROUP", ""))))
    # Binarka z katalogu budowania pod ~ (cmake build/, cargo target/) to praca nad kodem: kont = 2.
    if not kont and re.match(re.escape(os.path.expanduser("~")) + r"/(.+/)?(build|target)/", a["COREDUMP_EXE"]):
        kont = 2
    if not kont and not os.path.exists(a["COREDUMP_EXE"]):
        continue
    plik = skrypt(a["COREDUMP_EXE"], a.get("COREDUMP_CMDLINE", ""))
    # Skryptu z piaskownicy (bwrap) nie ma na hoście, tak jak odinstalowanego programu.
    if not kont and plik.startswith("/") and not os.path.exists(plik):
        continue
    # Skrypt albo program z ~/.cache to praca tymczasowa: kont = 3.
    if not kont and (plik or a["COREDUMP_EXE"]).startswith(os.path.expanduser("~/.cache/")):
        kont = 3
    t = int(a["COREDUMP_TIMESTAMP"])
    g = grupy.setdefault(((a["COREDUMP_EXE"] + " " + plik).strip(), kont), [0, 0, set()])
    g[0] += 1; g[1] = max(g[1], t)
    g[2].add(time.strftime("%F", time.localtime(t / 1e6)))
for (exe, kont), (n, t, dni) in sorted(grupy.items(), key=lambda x: -x[1][0]):
    swieza = int(time.time() - t / 1e6 < 86400)
    print(n, kont, len(dni), swieza, time.strftime(os.environ["FORMAT_DNIA"], time.localtime(t / 1e6)), exe)
')
    if [ -z "$awarie" ]; then
        echo "   $ZN_BRAK"
        return 0
    fi
    # Seria z jednego dnia sprzed doby to zwykle test albo chwilowa awaria. 28.10.2026 aplikacja
    # desktopowa (6× przy stawianiu tunelu) i testowy Element (4× przy łatce) dostawały „pada regularnie”.
    awk -v seria="$(t 'a series %%s, quiet since then')" -v ostatnio="$(t 'last %%s')" -v dni_awarii="$(t '%%s days with crashes')" \
        -v w_kontenerze="$(t 'in a container, ')" -v w_budowie="$(t 'in a build, ')" -v tymczasowy="$(t 'temporary script, ')" '
        { n = $1; k = $2; dni = $3; s = $4; d = $5; $1 = $2 = $3 = $4 = $5 = ""; sub(/^ +/, "")
          kiedy = (dni == 1 && !s) ? sprintf(seria, d) : sprintf(ostatnio, d) (dni > 1 ? ", " sprintf(dni_awarii, dni) : "")
          printf "   %d× %s (%s%s)\n", n, $0, (k == 1 ? w_kontenerze : k == 2 ? w_budowie : k == 3 ? tymczasowy : ""), kiedy }' <<<"$awarie"
    local regularne
    regularne=$(awk '$1 >= 3 && !$2 && ($3 > 1 || $4) { n = split($6, c, "/"); m = split($7, s, "/"); print c[n] (m ? " (" s[m] ")" : "") }' <<<"$awarie" | paste -sd' ')
    [ -n "$regularne" ] && uwaga_stanu Zdrowie "$(t 'crashes regularly: %s, details: coredumpctl info NAME' "$regularne")"
    awk '$1 >= 3 && $2 == 1 { j = 1 } END { exit !j }' <<<"$awarie" &&
        echo "   $(t '(crashes in a container concern the image, not the system; podman ps -a shows whether the container still exists)')"
    return 0
}

# Gdy brakuje pamięci, jądro zabija najcięższy proces, a program znika bez słowa. Uwagę daje tylko brak
# w całym systemie z ostatniej doby. „Memory cgroup out of memory” to limit kontenera albo jednostki, więc zwykła linia.
kontrola_pamieci() {
    echo "-- $(t 'Out of memory in 7 days:')"
    local zabite ile ostatnio nazwy
    zabite=$(journalctl -q --no-pager -t kernel --since -7d -o short-unix -g 'ut of memory: Killed process' 2>/dev/null |
        sed -nE 's/^([0-9]+)[^ ]* .*(Memory cgroup o|O)ut of memory: Killed process [0-9]+ \((.*)\) total-vm.*/\1\t\2\t\3/p')
    if [ -z "$zabite" ]; then echo "   $ZN_BRAK"; return 0; fi
    # nazwy_zabitych ZNACZNIK: do pięciu nazw programów bez powtórzeń.
    nazwy_zabitych() { awk -F'\t' -v z="$1" '$2 == z && !w[$3]++ && ++n <= 5 { printf "%s%s", (n > 1 ? ", " : ""), $3 }' <<<"$zabite"; }
    ile=$(grep -c $'\tO\t' <<<"$zabite")
    if [ "$ile" -gt 0 ]; then
        ostatnio=$(awk -F'\t' '$2 == "O" { t = $1 } END { print t }' <<<"$zabite")
        nazwy=$(nazwy_zabitych O)
        if [ $(($(date +%s) - ostatnio)) -lt 86400 ]; then
            uwaga_stanu Zdrowie "$(t 'the system ran out of memory, last %s, the kernel killed: %s' "$(date -d "@$ostatnio" "+$FORMAT_DNIA %H:%M")" "$nazwy")"
        else
            echo "   $ile× $(t 'in the whole system, last %s: %s' "$(date -d "@$ostatnio" "+$FORMAT_DNIA %H:%M")" "$nazwy")"
        fi
    fi
    ile=$(grep -c 'Memory cgroup' <<<"$zabite")
    [ "$ile" -eq 0 ] || echo "   $ile× $(t 'at the limit of a container or unit, not the system: %s' "$(nazwy_zabitych 'Memory cgroup o')")"
}

# Limit 500 MB (journald.conf) dzielą wszystkie procesy. 17.10.2026 sterownik myszy pisał 99% dziennika
# użytkownika (DEBUG z hidpp) i historia skurczyła się do 3 dni, a sekcja Sieć czyta 7.
kontrola_dziennika() {
    echo "-- $(t 'System journal:')"
    local pierwszy dni glosny
    pierwszy=$(journalctl --no-pager -q -o short-unix 2>/dev/null | head -1 | cut -d. -f1)
    dni=$(( ($(date +%s) - ${pierwszy:-$(date +%s)}) / 86400 ))
    echo "   $(tn "$dni" '%s on disk, history from %d day' '%s on disk, history from %d days' "$(czytelnie "$(journalctl --disk-usage 2>/dev/null | grep -oE '[0-9.]+[KMGT]' | head -1 | LC_ALL=C numfmt --from=iec)")" "$dni")"
    if [ "$dni" -lt 7 ]; then
        # Cały dziennik, nie ostatnia godzina: tę po aktualizacji jądra zapełnia dracut (25.12.2026).
        # Kontener Podmana pisze pod własną nazwą, więc nazwy z pola CONTAINER_NAME liczą się razem (26.12.2026: 62% linii).
        glosny=$({ journalctl -q -F CONTAINER_NAME; echo; journalctl --no-pager -q -o short; } 2>/dev/null |
            LC_ALL=C awk -v linii="$(t '%%s (%%d%%%% of the lines)')" -v podman="$(t 'Podman containers')" '
                !dziennik { if ($0 == "") dziennik = 1; else kontener[$0]; next }
                { sub(/\[.*|:$/, "", $5); n[$5 in kontener ? podman : $5]++; t++ } END { for (k in n) if (n[k] > m) { m = n[k]; w = k }
                   if (t) printf linii, w, 100 * m / t }')
        uwaga_stanu Zdrowie "$(t 'the journal holds less than a week')${glosny:+, $(t 'the most is written by %s' "$glosny")}"
    fi
}

kontrola_pakietow() {
    echo "-- $(t '.rpmnew and .rpmsave files in /etc (new configuration from a package, compare by hand):')"
    sudo find /etc \( -name '*.rpmnew' -o -name '*.rpmsave' \) 2>/dev/null | sed 's/^/   /' | grep . &&
        echo "   $(t '(merge them interactively: sudo rpmconf -a)')" ||
        echo "   $ZN_BRAK"
    # Repo updates-testing jest wyłączone od 05.05.2026; jego pakiety znikają przy kolejnych
    # aktualizacjach z updates, więc to tylko informacja.
    local testing
    testing=$(dnf -C repoquery --installed --qf '%{name} %{from_repo}\n' 2>/dev/null | awk '$2 == "updates-testing"' | wc -l)
    # Notka wraca tylko przy zmianie liczby, inaczej co przebieg powtarza to samo.
    local znacznik="$KATALOG_LOGOW/updates-testing.ostatnio" poprzednio
    poprzednio=$(cat "$znacznik" 2>/dev/null)
    if [ "$testing" -gt 0 ] && [ "$testing" != "$poprzednio" ]; then
        echo "   ($(tn "$testing" '%d package from updates-testing from before the repo was disabled' '%d packages from updates-testing from before the repo was disabled' "$testing")${poprzednio:+, $(t 'previously %s' "$poprzednio")}; $(t 'versions from updates will replace them'))"
    fi
    echo "$testing" | do_pliku_wlasciciela "$znacznik"
    return 0
}

kontrola_zdrowia() {
    local t
    t=$EPOCHREALTIME; kontrola_restartu; odmierz "$(t restart)" "$t"
    echo
    kontrola_uslug
    echo
    kontrola_awarii
    echo
    kontrola_pamieci
    echo
    kontrola_dziennika
    echo
    if [ "$ANALIZA_AI" = claude ]; then kontrola_logowania_ai; echo; fi
    # / i /home to zwykle ten sam btrfs; df wypisywał go dwa razy.
    df -B1 --output=source,avail,size,target / /home 2>/dev/null | awk 'NR > 1 && !w[$1]++ { print $4, $2, $3 }' |
        while read -r cel wolne calosc; do
            echo "-- $(t 'Disk space %s: %s of %s GB free (%s%% used)' "$cel" "$(gb "$wolne" 0)" "$(gb "$calosc" 0)" "$(( (calosc - wolne) * 100 / calosc ))")"
            [ $(( wolne * 100 / calosc )) -lt 10 ] && uwaga_stanu Zdrowie "$(t 'less than 10%% of space left on %s' "$cel")"
        done
    # /tmp to tmpfs w RAM-ie z limitem i-węzłów; 10.12.2026 skończyły się i-węzły przy 5 GB wolnego miejsca.
    local miejsce pliki
    read -r miejsce pliki < <(df --output=pcent,ipcent /tmp 2>/dev/null | awk 'NR == 2 { gsub("%", ""); print $1, $2 }')
    if [[ "$miejsce $pliki" =~ ^[0-9]+\ [0-9]+$ ]]; then
        echo "-- $(t '/tmp: %s%% of space and %s%% of files used' "$miejsce" "$pliki")"
        if [ "$miejsce" -ge 80 ] || [ "$pliki" -ge 80 ]; then
            uwaga_stanu Zdrowie "$(t '/tmp is almost full (space %s%%, files %s%%), check: df -i /tmp' "$miejsce" "$pliki")"
        fi
    fi
    echo
    t=$EPOCHREALTIME
    echo "-- $(t 'Disk health:')"
    raport_dyskow
    odmierz "$(t disks)" "$t"
    echo
    t=$EPOCHREALTIME
    echo "-- $(t 'Containers:')"
    raport_kontenerow
    odmierz "$(t containers)" "$t"
    echo
    t=$EPOCHREALTIME; kontrola_pakietow; odmierz "$(t packages)" "$t"
}

# Krok 4 w całości. Działa w potoku z tee, więc wynik do podsumowania idzie przez plik.
# --- Zależności ------------------------------------------------------------------------------

# dnf check trwa ok. 20 s (17.11.2026: 19 z 20 s całej sekcji), a wynik zależy tylko od bazy
# pakietów. Po czystym sprawdzeniu zapamiętujemy jej czas modyfikacji i pomijamy do zmiany.
problemy_dnf() {
    local znacznik="$KATALOG_LOGOW/dnf-check.ok" baza problemy
    baza=$(stat -c %Y /usr/lib/sysimage/rpm/rpmdb.sqlite 2>/dev/null)
    [ -z "$baza" ] || [ "$(cat "$znacznik" 2>/dev/null)" != "$baza" ] || return 0
    problemy=$(LC_ALL=C dnf -C check 2>&1 | grep -vE "$SZUM_DNF" | grep .)
    if [ -n "$problemy" ]; then echo "$problemy"; elif [ -n "$baza" ]; then echo "$baza" | do_pliku_wlasciciela "$znacznik"; fi
}

# Spójność wszystkich źródeł programów naraz. Każde ma własny sposób na zepsute zależności:
# dnf (brakujące i zduplikowane pakiety), pip --user (wersje sprzeczne z systemowymi, 17.11.2026
# python-dateutil 4.0 kontra botocore z RPM), npm globalne, binarki w ~ bez bibliotek (ldd) i martwe
# skrypty Pythona po zmianie wersji (osobna sekcja w kroku 5).
kontrola_zaleznosci() {
    echo "-- $(t 'Package and library consistency:')"
    local problemy=0 wynik_dnf wynik_pip wynik_npm f brak
    wynik_dnf=$(z_tla dnf-check problemy_dnf)
    if [ -n "$wynik_dnf" ]; then
        problemy=$((problemy + 1))
        echo "   $ZN_UWAGA dnf check $(t 'reports problems:')"; head -5 <<<"$wynik_dnf" | sed 's/^/      /'
    else
        echo "   dnf: $(t 'dependencies complete')"
    fi
    # Ostrzeżenia pip idą na stderr (28.11.2026 „~/.cache/pip not writable” pod pkexec dało fałszywą uwagę).
    # Bez pip (obraz Cloud) nie ma czego sprawdzać.
    if wynik_pip=$(jako_wlasciciel python3 -m pip check 2>/dev/null); then
        echo "   pip --user: $(t 'compatible with the system Python')"
    elif jako_wlasciciel python3 -m pip --version >/dev/null 2>&1; then
        wynik_pip=${wynik_pip:-pip check $(t 'did not work')}
        problemy=$((problemy + 1))
        echo "   $ZN_UWAGA pip --user $(t 'conflicts with packages:')"; head -5 <<<"$wynik_pip" | sed 's/^/      /'
    fi
    if [ -d "$NPM_PREFIX/lib/node_modules" ]; then
        wynik_npm=$(jako_wlasciciel npm ls -g --depth=0 --prefix "$NPM_PREFIX" 2>&1 | grep -iE 'missing|invalid|ERR!')
        if [ -n "$wynik_npm" ]; then
            problemy=$((problemy + 1))
            echo "   $ZN_UWAGA $(t 'global npm:')"; head -5 <<<"$wynik_npm" | sed 's/^/      /'
        else
            echo "   $(t 'global npm:') $(t complete)"
        fi
    fi
    brak=""
    for f in "$HOME"/.local/bin/* "$HOME"/bin/* "$HOME"/.cargo/bin/*; do
        [ -L "$f" ] && continue
        head -c 4 "$f" 2>/dev/null | grep -q ELF || continue
        jako_wlasciciel ldd "$f" 2>/dev/null | grep -q 'not found' && brak+=" ${f##*/}"
    done
    if [ -n "$brak" ]; then
        problemy=$((problemy + 1))
        echo "   $ZN_UWAGA $(t 'binaries in ~ are missing libraries:')$brak (ldd $(t FILE) | grep 'not found')"
    else
        echo "   $(t 'binaries in ~: all libraries in place')"
    fi
    if [ "$problemy" -eq 0 ]; then
        wynik ok Zależności "$(t 'dnf, pip, npm and binaries consistent')"
    else
        wynik uwaga Zależności "$(tn "$problemy" '%d problem, step 4' '%d problems, step 4' "$problemy")"
    fi
}

stan_systemu() {
    local t CZASY=()
    zmierz_kontenery podman
    systemctl is-active -q docker.service && zmierz_kontenery docker
    blok "$(t 'Security and backups')"
    kontrola_bezpieczenstwa
    blok "$(t 'System health')"
    kontrola_zdrowia
    blok "$(t Dependencies)"
    t=$EPOCHREALTIME; kontrola_zaleznosci; odmierz "$(t dependencies)" "$t"
    blok "$(t Network)"
    t=$EPOCHREALTIME; raport_sieci; odmierz "$(t network)" "$t"
    if [ ${#STRONY[@]} -gt 0 ]; then t=$EPOCHREALTIME; kontrola_stron; odmierz "$(t websites)" "$t"; fi
    blok "$(t 'Updates to do by hand')"
    raport_recznych
    echo
    local IFS=';'
    echo "-- $(t 'Check times: %s' "${CZASY[*]}")" | sed 's/;/, /g'
}
