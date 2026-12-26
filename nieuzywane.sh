# sweep: nieużywane programy i pozostałości (krok 5). Tylko raport, niczego nie usuwa.
# Moduł wczytywany przez sweep; sam niczego nie uruchamia.
# shellcheck shell=bash

# Dziennik systemd pamięta kilka dni, a „nieużywane” wymaga tygodni. Każdy przebieg przepisuje
# z dziennika uruchomienia aplikacji (jednostki app-gnome-ID-N.scope i app-flatpak-ID-N.scope)
# do własnego pliku „ID<TAB>ostatnie uruchomienie (epoch)”, który rośnie od 20.10.2026.
UZYCIE="$KATALOG_LOGOW/uzycie.tsv"
UZYCIE_OD="$KATALOG_LOGOW/uzycie.od"
DNI_NIEUZYWANIA=30
# Listy domyślnych aplikacji typów plików: użytkownika i ze środowiska (gnome-mimeapps.list).
LISTY_MIME=("${XDG_CONFIG_HOME:-$HOME/.config}/mimeapps.list" /usr/share/applications/*mimeapps.list)

zapisz_uzycie() {
    [ -f "$UZYCIE_OD" ] || date +%s | do_pliku_wlasciciela "$UZYCIE_OD"
    jako_wlasciciel touch "$UZYCIE"
    journalctl _UID="$UID_WLASCICIELA" -q --no-pager -o short-unix -g 'Started app-(gnome|flatpak)-' 2>/dev/null |
        jako_wlasciciel python3 -I -c '
import re, sys
plik = sys.argv[1]
uzycie = {}
for linia in open(plik, encoding="utf-8"):
    czesci = linia.rstrip("\n").split("\t")
    if len(czesci) == 2 and czesci[1].isdigit():
        uzycie[czesci[0]] = int(czesci[1])
for linia in sys.stdin:
    m = re.match(r"^(\d+)\.\d+ .*Started app-(?:gnome|flatpak)-(.+?)(?:@[^ ]*)?-\d+\.scope", linia)
    if not m:
        continue
    kiedy = int(m.group(1))
    ident = m.group(2).replace("\\x2d", "-")
    uzycie[ident] = max(kiedy, uzycie.get(ident, 0))
with open(plik, "w", encoding="utf-8") as f:
    for ident in sorted(uzycie):
        f.write(f"{ident}\t{uzycie[ident]}\n")
' "$UZYCIE"
    return 0
}

# Aplikacje, które wybrałeś sam: flatpaki i RPM-y spoza Fedory z plikiem .desktop.
# Linie „ID nazwa-do-odinstalowania”.
wybrane_aplikacje() {
    flatpak list --app --columns=application 2>/dev/null | awk '{ print $1, $1 }'
    local pakiet desktop
    for pakiet in $(rpm -qa --qf '%{VENDOR}|%{NAME}\n' | awk -F'|' '$1 != "Fedora Project" { print $2 }'); do
        while read -r desktop; do
            [ -n "$desktop" ] && grep -qs '^NoDisplay=true' "$desktop" && continue
            [ -n "$desktop" ] && echo "$(basename "$desktop" .desktop) $pakiet"
        done < <(rpm -ql "$pakiet" 2>/dev/null | grep '^/usr/share/applications/.*\.desktop$')
    done
}

# Ustawia NIEUZYWANE_APLIKACJE (linie „nazwa dni”) albo pusty, gdy danych jest za mało.
raport_aplikacji() {
    echo "-- $(t 'Apps not started for %s days:' "$DNI_NIEUZYWANIA")"
    local od dni_danych teraz ident pakiet ostatnio uslugi
    od=$(cat "$UZYCIE_OD" 2>/dev/null || date +%s)
    teraz=$(date +%s)
    dni_danych=$(( (teraz - od) / 86400 ))
    NIEUZYWANE_APLIKACJE=""
    if [ "$dni_danych" -lt "$DNI_NIEUZYWANIA" ]; then
        echo "   $(tn "$dni_danych" 'Collecting data since %s (%d day); the list appears after %s days.' 'Collecting data since %s (%d days); the list appears after %s days.' "$(date -d "@$od" "+$(t '%%F')")" "$dni_danych" "$DNI_NIEUZYWANIA")"
        return 0
    fi
    while read -r ident pakiet; do
        # Sweep uruchamiany poleceniem nie zostawia app-gnome-*.scope, a ten raport powstaje w jego przebiegu.
        [ "$pakiet" = cyrber-sweep ] && continue
        # Program działający jako usługa użytkownika (nubtap) nie startuje przez skrót z menu,
        # więc dziennik nie ma po nim app-gnome-*.scope, a działająca usługa znaczy, że jest w użyciu.
        uslugi=$(rpm -ql "$pakiet" | sed -n 's#^/usr/lib/systemd/user/\(.*\.service\)$#\1#p')
        # shellcheck disable=SC2086 # lista jednostek, po jednej w słowie
        [ -n "$uslugi" ] && systemctl_uz is-active --quiet $uslugi && continue
        # Domyślna aplikacja typu plików (odtwarzacz wideo) startuje dopiero przy otwieraniu pliku.
        # Brak listy użytkownika jest zwykły, więc gawk pomija plik, którego nie da się otworzyć.
        awk -v d="$ident.desktop" 'BEGINFILE { if (ERRNO != "") nextfile } /^\[/ { dom = ($0 == "[Default Applications]") }
            dom && index(";" substr($0, index($0, "=") + 1) ";", ";" d ";") { f = 1 } END { exit !f }' \
            "${LISTY_MIME[@]}" && continue
        ostatnio=$(awk -F'\t' -v i="$ident" '$1 == i { print $2 }' "$UZYCIE")
        if [ -z "$ostatnio" ]; then
            NIEUZYWANE_APLIKACJE+="$pakiet nigdy"$'\n'
        elif [ $(( (teraz - ostatnio) / 86400 )) -ge "$DNI_NIEUZYWANIA" ]; then
            NIEUZYWANE_APLIKACJE+="$pakiet $(( (teraz - ostatnio) / 86400 ))"$'\n'
        fi
    done < <(wybrane_aplikacje | sort -u -k2,2)
    NIEUZYWANE_APLIKACJE=${NIEUZYWANE_APLIKACJE%$'\n'}
    if [ -z "$NIEUZYWANE_APLIKACJE" ]; then
        echo "   $(t 'None, you use all of them.')"
    else
        awk -v nigdy="$(t 'not once since measuring began')" -v temu="$(t 'last %%s days ago')" \
            '{ printf "   %s: %s\n", $1, ($2 == "nigdy" ? nigdy : sprintf(temu, $2)) }' <<<"$NIEUZYWANE_APLIKACJE"
    fi
}

# Katalogi ~/.var/app po flatpakach, których już nie ma. Ustawia POZOSTALOSCI_FLATPAK.
raport_danych_flatpak() {
    echo "-- $(t 'Data of uninstalled flatpaks:')"
    local katalog
    POZOSTALOSCI_FLATPAK=()
    for katalog in "$HOME"/.var/app/*/; do
        [ -d "$katalog" ] || continue
        flatpak info "$(basename "$katalog")" >/dev/null 2>&1 && continue
        POZOSTALOSCI_FLATPAK+=("${katalog%/}")
        echo "   $(du -sh "$katalog" 2>/dev/null | cut -f1)  ${katalog%/}"
    done
    [ ${#POZOSTALOSCI_FLATPAK[@]} -gt 0 ] || echo "   $ZN_BRAK"
}

dopisz_znane_pliki() { znane_wzorce+=("${ZNANE_PLIKI[@]}"); }

# RPM-y bez repozytorium. Pomija pakiety wtyczek (PAKIET) i POMIJANE_SPOZA_REPO z konfiguracji.
dopisz_pakiet_wtyczki() { [ -z "$PAKIET" ] || pilnowane+="$PAKIET "; }
raport_pakietow_spoza_repo() {
    echo "-- $(t 'Packages outside the repositories (nothing updates them):')"
    local pakiet obce=0 pilnowane="${POMIJANE_SPOZA_REPO[*]} "
    wtyczki dopisz_pakiet_wtyczki
    OBCE_PAKIETY=()
    for pakiet in $(dnf -C list --extras 2>/dev/null | awk 'NR > 1 { sub(/\.[^.]*$/, "", $1); print $1 }'); do
        case " $pilnowane" in *" $pakiet "*) continue ;; esac
        echo "   $pakiet ($(rpm -q --qf '%{VERSION}' "$pakiet"))"
        OBCE_PAKIETY+=("$pakiet")
        obce=$((obce + 1))
    done
    if [ "$obce" -eq 0 ]; then
        read -r pilnowane <<<"$pilnowane"
        if [ -n "$pilnowane" ]; then echo "   $(t 'None except those watched by sweep (%s).' "$pilnowane")"; else echo "   $ZN_BRAK"; fi
    fi
}

# Pliki w ~/.local/bin, ~/bin i ~/.cargo/bin, których nie pilnuje żadne źródło aktualizacji.
# 17.11.2026 ręczny przegląd znalazł tam binarki z GitHuba bez aktualizacji (gitleaks 8 miesięcy),
# 60 martwych skryptów pip po Pythonie 3.14 i 22 skrypty pwntools przesłaniające wersję z RPM.
# Sekcja wyłapuje trzy przypadki: martwy skrypt Pythona (brak modułu), plik przesłaniający
# /usr/bin z RPM, binarkę (ELF) spoza uv, pip, cargo, rustup, samoaktualizacji i BINARKI_GITHUB.
# Własne skrypty powłoki pomija. Ustawia BEZ_AKTUALIZACJI.
raport_bez_aktualizacji() {
    echo "-- $(t 'Programs in the home directory that nothing updates:')"
    BEZ_AKTUALIZACJI=()
    local py znane f n cel modul interpreter w znane_wzorce=()
    wtyczki dopisz_znane_pliki
    py=$(python3 -c 'import sys; print(f"python{sys.version_info[0]}.{sys.version_info[1]}")')
    znane=" $(jako_wlasciciel uv tool list 2>/dev/null | sed -n 's/^- //p' | tr '\n' ' ')"
    znane+=" $(cat "$HOME/.local/lib/$py/site-packages"/*.dist-info/RECORD 2>/dev/null |
        sed -n 's#^\.\./\.\./\.\./bin/\([^,]*\),.*#\1#p' | tr '\n' ' ')"
    znane+=" $(jako_wlasciciel cargo install --list 2>/dev/null | sed -n 's/^    //p' | tr '\n' ' ')"
    znane+=" $(awk 'NF {print $1}' <<<"$BINARKI_GITHUB" | tr '\n' ' ')"
    # uv i uvx aktualizuje `uv self update` w kroku 2.
    znane+=" uv uvx "
    for f in "$HOME/.local/bin"/* "$HOME/bin"/* "$HOME/.cargo/bin"/*; do
        [ -f "$f" ] || continue
        n=${f##*/}
        cel=$(readlink -f "$f")
        case $cel in
            /usr/*|"$HOME"/.local/share/uv/*|"$HOME"/.rustup/*|"$HOME"/.cargo/bin/rustup) continue ;;
        esac
        for w in "${znane_wzorce[@]}"; do
            # shellcheck disable=SC2254 # wzorzec z wtyczki, celowo bez cudzysłowu
            case $n in $w) continue 2 ;; esac
            # shellcheck disable=SC2254
            case $cel in $w) continue 2 ;; esac
        done
        # Pliki z pip --user i uv tool pilnuje krok 2 (pip check przy zgodności z RPM).
        case $znane in *" $n "*) continue ;; esac
        if [ -e "/usr/bin/$n" ] && rpm -qf "/usr/bin/$n" >/dev/null 2>&1; then
            BEZ_AKTUALIZACJI+=("$n")
            echo "   $(t '%s shadows %s from RPM %s' "${f/#$HOME/\~}" "/usr/bin/$n" "$(rpm -qf --qf '%{NAME}' "/usr/bin/$n")")"
            continue
        fi
        if head -1 "$cel" 2>/dev/null | grep -q '^#!.*python'; then
            interpreter=$(head -1 "$cel" | sed 's/^#! *//; s/ .*//')
            modul=$(grep -m1 -oE '^(from|import) [A-Za-z_][A-Za-z0-9_]*' "$cel" | grep -v -E ' (re|sys|os)$' | awk '{print $2}')
            if [ -n "$modul" ] && ! jako_wlasciciel "$interpreter" -c "import $modul" 2>/dev/null; then
                BEZ_AKTUALIZACJI+=("$n")
                echo "   ${f/#$HOME/\~}: $(t 'dead script, no module %s under %s' "$modul" "$interpreter")"
            fi
            continue
        fi
        if head -c 4 "$cel" 2>/dev/null | grep -q 'ELF'; then
            BEZ_AKTUALIZACJI+=("$n")
            echo "   ${f/#$HOME/\~}: $(t 'binary without an update source (add BINARKA_GITHUB to the configuration or use uv tool)')"
        fi
    done
    [ ${#BEZ_AKTUALIZACJI[@]} -gt 0 ] || echo "   $ZN_BRAK"
}

# Włączone repozytoria, z których nie pochodzi żaden zainstalowany pakiet. Ustawia PUSTE_REPO.
raport_pustych_repo() {
    echo "-- $(t 'Repositories without installed packages:')"
    local zainstalowane zrodla repo
    zainstalowane=$(dnf -C repoquery --installed --qf '%{name} %{from_repo}\n' 2>/dev/null)
    zrodla=$(awk '{ print $2 }' <<<"$zainstalowane" | sort -u)
    PUSTE_REPO=()
    for repo in $(dnf -C repolist --enabled 2>/dev/null | awk 'NR > 1 { print $1 }'); do
        # fedora i updates to repozytoria systemu: przed pierwszą aktualizacją nic nie pochodzi z updates,
        # a po niej z fedora (pakiety instalatora mają źródło anaconda), choć oba są potrzebne.
        case $repo in fedora|updates) continue ;; esac
        # Repozytoria poprawek dzielą pakiety z bazowym (rpmfusion-free i rpmfusion-free-updates).
        grep -qx -- "$repo" <<<"$zrodla" && continue
        grep -qx -- "${repo%-updates}" <<<"$zrodla" && continue
        grep -qx -- "$repo-updates" <<<"$zrodla" && continue
        # Pakiet zainstalowany z pliku ma źródło @commandline, a aktualizacje dostaje z repozytorium,
        # które ma pakiet o tej samej nazwie (nubtap z COPR-a).
        dnf -C repoquery --available --repo "$repo" --qf '%{name}\n' 2>/dev/null |
            grep -qxFf <(awk '{ print $1 }' <<<"$zainstalowane") && continue
        PUSTE_REPO+=("$repo")
        echo "   $repo"
    done
    [ ${#PUSTE_REPO[@]} -gt 0 ] || echo "   $ZN_BRAK"
}

raport_wiszacych() {
    echo "-- $(t 'Dangling links and shortcuts without a program:')"
    local znalezione=0 plik exe
    while IFS= read -r plik; do
        echo "   $(t 'link: %s' "$plik")"
        znalezione=1
    done < <(find "$HOME/.local/bin" "$HOME/bin" "$HOME/.local/share/applications" "$HOME/.config/autostart" \
        -maxdepth 1 -xtype l 2>/dev/null)
    for plik in "$HOME"/.local/share/applications/*.desktop "$HOME"/.config/autostart/*.desktop; do
        [ -f "$plik" ] || continue
        exe=$(sed -n 's/^Exec=//p' "$plik" | head -1 | awk '{ for (i = 1; i <= NF; i++) if ($i != "env" && $i !~ /=/) { print $i; exit } }')
        exe=${exe//\"/}
        [ -z "$exe" ] || command -v "$exe" >/dev/null 2>&1 || [ -x "$exe" ] && continue
        echo "   $(t 'shortcut: %s (%s does not exist)' "$plik" "$exe")"
        znalezione=1
    done
    [ "$znalezione" -eq 1 ] || echo "   $ZN_BRAK"
}

# Worktree gita po zadaniach: stan ustala stan_worktree (sprzatanie.sh) z PR/MR. Krok 3 usuwa
# zbędne; tu zostają te w toku i zbędne, których krok 3 nie ruszył (--stan, proces w katalogu).
# Git idzie przez jako_wlasciciel: jako root z safe.directory='*' wykonałby core.fsmonitor z repo w ~.
STARE_WORKTREE=()
WORKTREE_W_TOKU=0 WORKTREE_DO_SPRAWDZENIA=0
raport_worktree() {
    # Worktree z otwartym PR/MR to zwykła praca w toku: na ekranie tylko ich liczba, lista w logu
    # (29.11.2026 55 takich linii zajmowało czwartą część przebiegu).
    local wt rozmiar rozmiary linia otwarte=0 lista serwer
    local -A bez_odpowiedzi=() ze_stanem=()
    lista=$(lista_worktree)
    [ -n "$lista" ] || { echo "-- $(t 'Git worktrees:') $(t none)"; return 0; }
    echo "-- $(t 'Git worktrees:')"
    sprawdz_pliki_worktree $lista
    pobierz_listy_worktree $lista
    rozmiary=$(printf '%s\0' $lista | xargs -0 -P6 -n1 du -sb 2>/dev/null)
    for wt in $lista; do
        [ -d "$wt" ] || continue
        stan_worktree "$wt"
        if [ "$WT_STAN" = zbedny ]; then
            STARE_WORKTREE+=("$wt"); WT_OPIS+=$(t ', to be removed')
        else
            WORKTREE_W_TOKU=$((WORKTREE_W_TOKU + 1))
        fi
        rozmiar=$(awk -F'\t' -v w="$wt" '$2 == w { print $1 }' <<<"$rozmiary")
        linia=$(printf '   %s  %s (%s, %s)' "$(czytelnie "${rozmiar:-0}")" "${wt/#$HOME/\~}" "${WT_GALAZ:-$(t 'no branch')}" "$WT_OPIS")
        if [[ $WT_OPIS == *" open" ]]; then
            otwarte=$((otwarte + 1)); echo "$linia" | tylko_do_logu
        elif [ "$WT_STAN" = w_toku ] && [ -n "$WT_SERWER" ]; then
            bez_odpowiedzi[$WT_SERWER]=$((${bez_odpowiedzi[$WT_SERWER]:-0} + 1)); echo "$linia" | tylko_do_logu
            [ "$WT_OPIS" != "$(t 'PR state unknown')" ] && ze_stanem[$WT_SERWER]=$((${ze_stanem[$WT_SERWER]:-0} + 1))
        else
            [ "$WT_STAN" = zbedny ] || WORKTREE_DO_SPRAWDZENIA=$((WORKTREE_DO_SPRAWDZENIA + 1))
            echo "$linia"
        fi
    done
    rm -rf "$WT_PLIKI"; WT_PLIKI=""
    for serwer in "${!bez_odpowiedzi[@]}"; do
        if [ "${ze_stanem[$serwer]:-0}" = "${bez_odpowiedzi[$serwer]}" ]; then
            echo "   $(t '%s on %s: the server does not respond (VPN?), MR state from the last connection in the log' "${bez_odpowiedzi[$serwer]}" "$serwer")"
        else
            echo "   $(t '%s on %s: the server does not respond (VPN?), MR state unknown (list in the log)' "${bez_odpowiedzi[$serwer]}" "$serwer")"
        fi
    done
    [ "$otwarte" -gt 0 ] && echo "   $(t '%s in progress with an open PR/MR (list in the log)' "$otwarte")"
    [ ${#STARE_WORKTREE[@]} -gt 0 ] && echo "   $(t 'Step 3 of a full sweep run removes the unneeded ones.')"
    return 0
}

raport_pamieci_podrecznej() {
    local wiersze
    # Po cztery katalogi naraz: 22.12.2026 jeden du na całość trwał przy zimnej pamięci 16 s.
    wiersze=$(printf '%s\0' "$HOME"/.cache/* "$HOME/.npm/_cacache" "$HOME/.cargo/registry" | xargs -0 -P4 -n1 du -s 2>/dev/null |
        sort -rn | head -5 | while read -r kb sciezka; do
            printf '   %s GB  %s\n' "$(gb $((kb * 1024)) 1)" "${sciezka/#$HOME/\~}"
        done)
    if [ -n "$wiersze" ]; then echo "-- $(t 'Largest caches:')"; echo "$wiersze"; else echo "-- $(t 'Largest caches:') $(t none)"; fi
}

# Krok 5 w całości.
# ── Higiena (od 17.11.2026). Program odinstalowany albo nadpisany zostawia dane, kopie i wpisy.
# Te sekcje tylko raportują: o danych użytkownika decyduje człowiek.

# Katalogi w ~, ~/.config i ~/.local/share, których nazwa nie pasuje do żadnego zainstalowanego
# programu i których nikt jeszcze nie przejrzał. Przejrzane (świadomie zostawione) dopisujesz do
# ~/.config/cyrber-sweep/przejrzane, po jednej ścieżce względem ~ w linii; dzięki temu sekcja pokazuje
# tylko NOWE pozostałości, a nie w kółko te same. Ustawia OSIEROCONE.
PRZEJRZANE="$HOME/.config/cyrber-sweep/przejrzane"
raport_osieroconych() {
    echo "-- $(t 'Data of programs that are gone (new, not reviewed):')"
    OSIEROCONE=()
    local d powod zmiana dni zostalo lista
    lista=$(osierocone_katalogi && osierocone_flatpaki) || { echo "   $(t 'rpm or flatpak gave no program list, skipping.')"; return; }
    # Ta sama lista co higiena w kroku 3 (osierocone_katalogi w higiena.sh), więc raport uprzedza,
    # kiedy pozycja sama pójdzie do kwarantanny.
    while IFS=$'\t' read -r d powod; do
        OSIEROCONE+=("${d#"$HOME"/}")
        zmiana=$(find "$d" -maxdepth 6 -printf '%T@\n' 2>/dev/null | sort -n | tail -1 | cut -d. -f1)
        dni=$(( ($(date +%s) - ${zmiana:-0}) / 86400 ))
        zostalo=$(( HIGIENA_DNI - dni ))
        if grep -qiE "$CHRONIONE" <<<"${d##*/}"; then
            zostalo=$(t 'protected, by hand only')
        elif [ "$zostalo" -le 0 ]; then
            zostalo=$(t 'quarantine in the next full run')
        else
            zostalo=$(tn "$zostalo" 'quarantine in %d day' 'quarantine in %d days' "$zostalo")
        fi
        echo "   $(du -sh "$d" 2>/dev/null | cut -f1)  ~/${d#"$HOME"/} ($(tn "$dni" 'unchanged for %d day' 'unchanged for %d days' "$dni"); $zostalo)"
    done < <([ -n "$lista" ] && echo "$lista")
    if [ ${#OSIEROCONE[@]} -gt 0 ]; then
        echo "   $(t 'Keeping it? Add the path to %s.' '~/.config/cyrber-sweep/przejrzane')"
    else
        echo "   $ZN_BRAK"
    fi
}

# Kopie zapasowe plików konfiguracji (.bak, .orig, .old, ~, .rej) starsze niż 30 dni, licząc też od
# powstania kopii (ctime), bo cp -p zachowuje datę oryginału (04.12.2026: kopie z 02.12 jako wrześniowe). Wewnętrzne
# pliki aplikacji (LOG.old Chromium/Electron) i katalogi programów pomija. Ustawia STARE_KOPIE.
raport_starych_kopii() {
    echo "-- $(t 'Old copies of configuration files (over 30 days):')"
    mapfile -t STARE_KOPIE < <(find "$HOME/.config" "$HOME/.local/share" "$HOME/bin" "$HOME/.bashrc.d" /usr/local -maxdepth 4 \
        \( -name '*.bak' -o -name '*.bak-*' -o -name '*.bak.*' -o -name '*.orig' -o -name '*.rej' -o -name '*~' -o -name '*-backup-20[0-9][0-9]*' \) \
        -mtime +30 -ctime +30 -not -path '*/node_modules/*' -not -path '*/site-packages/*' -not -path '*/uv/*' \
        -not -path '*/chromium/*' -not -path '*/Session Storage/*' -not -path '*/cyrber-sweep/kopie/*' 2>/dev/null | sort)
    local f
    for f in "${STARE_KOPIE[@]}"; do echo "   ${f/#$HOME/\~} ($(date -d "@$(stat -c %Z "$f")" "+$(t '%%F')"))"; done
    [ ${#STARE_KOPIE[@]} -gt 0 ] || echo "   $ZN_BRAK"
}

# Usługi i timery użytkownika, których ExecStart wskazuje na nieistniejący plik. Ustawia MARTWE_JEDNOSTKI.
raport_martwych_jednostek() {
    echo "-- $(t 'User services pointing to a missing program:')"
    MARTWE_JEDNOSTKI=()
    local u e
    for u in "$HOME/.config/systemd/user"/*.service; do
        [ -f "$u" ] || continue
        e=$(sed -n 's/^ExecStart=[-@!+:]*\([^ ]*\).*/\1/p' "$u" | head -1)
        e=${e//%h/$HOME}
        case $e in /*) [ -e "$e" ] && continue ;; *) command -v "$e" >/dev/null && continue ;; esac
        MARTWE_JEDNOSTKI+=("${u##*/}")
        echo "   ${u##*/}: $(t 'no %s (%s)' "$e" "$(systemctl_uz is-enabled "${u##*/}" 2>/dev/null)")"
    done
    [ ${#MARTWE_JEDNOSTKI[@]} -gt 0 ] || echo "   $ZN_BRAK"
}

# Klucze GPG w rpm, których nie wskazuje żadne repozytorium (np. Fedora 43 i 44 po upgrade,
# Warp po odinstalowaniu), wyłączone pliki repo bez pakietów i puste katalogi w /opt.
# Ustawia STARE_KLUCZE i STARE_REPO.
raport_kluczy_i_repo() {
    echo "-- $(t 'GPG keys and repositories without use:')"
    STARE_KLUCZE=(); STARE_REPO=()
    # dnf5 trzyma repo Fedory i RPM Fusion w /usr/share/dnf5/repos.d, więc samo /etc/yum.repos.d
    # nie wystarcza (pierwsza wersja 17.11.2026 zgłosiła przez to klucz Fedory 45 jako zbędny).
    local repo_json potrzebne url klucz opis plik z_pakietami klucze="" brak=""
    repo_json=$(dnf -C repo info --all --json 2>/dev/null)
    # Klucz, którego nie da się wczytać (brak sieci, awaria copr), wypadłby z listy potrzebnych,
    # a krok 3 usunąłby go z działającego repozytorium. Wtedy kluczy nie ruszamy wcale.
    while read -r url; do
        case $url in
            file://*) klucze+=$(cat "${url#file://}" 2>/dev/null)$'\n' || brak+=" $url" ;;
            https://*) klucze+=$(curl -fsSL --max-time 10 "$url" 2>/dev/null)$'\n' || brak+=" $url" ;;
        esac
    done < <(python3 -I -c 'import json, sys; [print(u) for r in json.load(sys.stdin) for u in r.get("gpg_key") or []]' \
        <<<"$repo_json" 2>/dev/null | sort -u)
    potrzebne=$(gpg --show-keys --with-colons <<<"$klucze" 2>/dev/null | awk -F: '$1 == "fpr" {print tolower($10)}')
    if [ -n "$brak" ]; then
        echo "   $(t 'Failed to load keys:%s; skipping keys.' "$brak")"
    elif [ -z "$potrzebne" ]; then
        echo "   $(t 'Failed to read repository keys, skipping keys.')"
    else
        # rpm podaje krótki identyfikator (8 znaków) albo cały odcisk; oba są końcówką odcisku.
        while read -r klucz opis; do
            grep -qi -- "$klucz\$" <<<"$potrzebne" && continue
            STARE_KLUCZE+=("gpg-pubkey-$klucz")
            echo "   $(t 'key without a repository: %s' "$opis")"
        done < <(rpm -q gpg-pubkey --qf '%{VERSION} %{SUMMARY}\n' 2>/dev/null | sed 's/ <[^>]*>//; s/ public key$//')
        [ ${#STARE_KLUCZE[@]} -gt 0 ] && echo "   $(t 'Step 3 of a full run removes them (%s).' "sudo rpmkeys --delete ${STARE_KLUCZE[*]#gpg-pubkey-}")"
    fi
    # Plik repo, w którym wszystkie repozytoria są wyłączone i z którego nie pochodzi żaden pakiet.
    z_pakietami=$(dnf -C repoquery --installed --qf '%{from_repo}\n' 2>/dev/null | sort -u)
    while read -r plik; do
        [ -n "$plik" ] || continue
        STARE_REPO+=("$plik")
        echo "   $(t 'disabled repository without packages: %s (step 3 removes it)' "$plik")"
    done < <(python3 -I -c '
import json, sys
pliki = {}
for r in json.load(open(sys.argv[1])):
    pliki.setdefault(r["repo_file_path"], []).append((r["id"], r["is_enabled"]))
z = set(open(sys.argv[2]).read().split())
for plik, repo in pliki.items():
    if plik.startswith("/etc/") and not any(e for _, e in repo) and not any(i in z for i, _ in repo):
        print(plik)
' <(echo "$repo_json") <(echo "$z_pakietami") 2>/dev/null)
    for plik in /opt/*/; do
        [ -d "$plik" ] && [ -z "$(ls -A "$plik")" ] && { STARE_REPO+=("$plik"); echo "   $(t 'empty directory %s (step 3 removes it)' "${plik%/}")"; }
    done
    [ $(( ${#STARE_KLUCZE[@]} + ${#STARE_REPO[@]} )) -gt 0 ] || echo "   $ZN_BRAK"
}

# Obrazy Podmana, których nie używa żaden kontener (także zatrzymany). Bez prune: obrazy
# innych projektów żyją tylko tu, a POMIJANE_OBRAZY z konfiguracji nie trafiają do raportu. Ustawia NIEUZYWANE_OBRAZY.
raport_obrazow_podman() {
    command -v podman >/dev/null || return 0
    echo "-- $(t 'Podman images without a container:')"
    local uzywane
    uzywane=$(jako_wlasciciel podman ps -a --format '{{.ImageID}}' 2>/dev/null | cut -c1-12 | sort -u)
    mapfile -t NIEUZYWANE_OBRAZY < <(podman images --format '{{.ID}} {{.Repository}}:{{.Tag}} {{.Size}} {{.CreatedSince}}' 2>/dev/null |
        while read -r id obraz reszta; do
            grep -qx "${id:0:12}" <<<"$uzywane" && continue
            case " ${POMIJANE_OBRAZY[*]} " in *" $obraz "*) continue ;; esac
            echo "$obraz $reszta"
        done)
    local o
    for o in "${NIEUZYWANE_OBRAZY[@]}"; do echo "   $o"; done
    if [ ${#NIEUZYWANE_OBRAZY[@]} -gt 0 ]; then echo "   $(t 'Removing one: podman rmi NAME:TAG')"; else echo "   $ZN_BRAK"; fi
}

naglowek_nieuzywanych() { krok "5/6 $(t 'Unused and leftovers')" "$(t 'what lies around, never updates or nothing uses')"; }
naglowek_propozycji() { krok "6/6 $(t Suggestions)" "$(t 'changes worth considering, each with evidence from this machine')"; }

# Kroki 5-6 dotyczą rzeczy użytkownika, a root z timera widzi inne PATH, nie widzi flatpaków z instalacji
# użytkownika i nie wczytuje wtyczek z ~, więc 18.12.2026 zgłosił agy, claude i ~/.codex jako pozostałości.
# Root uruchamia je jako właściciel (sweep --owner-steps) i przepuszcza jego wiersze przez do_logu,
# a wiersze ze znacznikiem \x1f dopisuje do podsumowania. Niczego z nich nie wykonuje.
# Potok, nie < <(...): podstawienie procesu zmienia $!, a do_logu czeka przez `wait $!` na awk z logiem.
kroki_jako_wlasciciela() {
    zakoncz_krok
    XDG_RUNTIME_DIR="/run/user/$PKEXEC_UID" DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/$PKEXEC_UID/bus" \
        W_DO_LOGU=1 jako_wlasciciel bash "$MODULY/sweep" --owner-steps 2>&1 |
        while IFS= read -r linia; do
            case $linia in
                $'\x1f'*) printf '%s\n' "${linia#?}" >>"$PODSUMOWANIE" ;;
                *) printf '%s\n' "$linia" ;;
            esac
        done
    [ "${PIPESTATUS[0]}" -eq 0 ] || blad "$(t 'steps 5 and 6 run as the owner ended with an error')"
}
# kroki_wlasciciela: strona właściciela; log przebiegu ma root, więc własny log idzie na końcu jako \x1e.
kroki_wlasciciela() {
    naglowek_nieuzywanych
    krok_nieuzywanych
    naglowek_propozycji
    krok_propozycji
    zakoncz_krok
    sed $'s/^/\x1e/' "$LOG"; : >"$LOG"
    sed $'s/^/\x1f/' "$PODSUMOWANIE"
    [ ${#BLEDY[@]} -eq 0 ]
}

krok_nieuzywanych() {
    local CZASY=() t=$EPOCHREALTIME
    zapisz_uzycie
    raport_aplikacji
    echo
    raport_danych_flatpak
    echo
    raport_pakietow_spoza_repo
    echo
    raport_bez_aktualizacji
    echo
    raport_osieroconych
    echo
    raport_starych_kopii
    echo
    raport_martwych_jednostek
    echo
    raport_kluczy_i_repo
    echo
    raport_obrazow_podman
    echo
    raport_pustych_repo
    echo
    raport_wiszacych
    echo
    odmierz "$(t 'programs and leftovers')" "$t"; t=$EPOCHREALTIME
    raport_worktree
    odmierz worktree "$t"; t=$EPOCHREALTIME
    echo
    raport_pamieci_podrecznej
    odmierz "$(t caches)" "$t"
    echo "-- $(t 'Step time: %s' "$(printf '%s, ' "${CZASY[@]}" | sed 's/, $//')")" | tylko_do_logu
    local n
    n=$(( $(grep -c . <<<"${NIEUZYWANE_APLIKACJE:-}") + ${#BEZ_AKTUALIZACJI[@]} + ${#OSIEROCONE[@]} + ${#STARE_KOPIE[@]} + ${#MARTWE_JEDNOSTKI[@]} + ${#STARE_KLUCZE[@]} + ${#STARE_REPO[@]} + ${#NIEUZYWANE_OBRAZY[@]} + ${#POZOSTALOSCI_FLATPAK[@]} + ${#PUSTE_REPO[@]} + ${#STARE_WORKTREE[@]} ))
    # Pakiety spoza repo i worktree w toku nie są śmieciami, ale podsumowanie o nich mówi:
    # 16.11.2026 „brak pozostałości” stało obok anydeska i dwóch worktree w kroku 5.
    local inne=()
    [ ${#OBCE_PAKIETY[@]} -gt 0 ] && inne+=("$(t 'outside the repos: %s' "${OBCE_PAKIETY[*]}")")
    if [ "$WORKTREE_DO_SPRAWDZENIA" -gt 0 ]; then
        inne+=("$(t 'worktrees: %s in progress, %s to check in step 5' "$((WORKTREE_W_TOKU - WORKTREE_DO_SPRAWDZENIA))" "$WORKTREE_DO_SPRAWDZENIA")")
    elif [ "$WORKTREE_W_TOKU" -gt 0 ]; then
        inne+=("$(t 'worktrees in progress: %s' "$WORKTREE_W_TOKU")")
    fi
    local dopisek=""
    [ ${#inne[@]} -gt 0 ] && dopisek="; $(printf '%s, ' "${inne[@]}" | sed 's/, $//')"
    # Nazwy kategorii zamiast samej liczby: 17.11.2026 „1 pozycja do przejrzenia” okazała się
    # starym worktree i trzeba było szukać w logu, o co chodzi.
    local co=() a
    a=$(grep -c . <<<"${NIEUZYWANE_APLIKACJE:-}"); [ "$a" -gt 0 ] && co+=("$(tn "$a" '%d unused app (%s)' '%d unused apps (%s)' "$a" "$(awk '{ printf "%s%s", (NR > 1 ? ", " : ""), $1 }' <<<"$NIEUZYWANE_APLIKACJE")")")
    [ ${#STARE_WORKTREE[@]} -gt 0 ] && co+=("$(tn ${#STARE_WORKTREE[@]} '%d unneeded worktree' '%d unneeded worktrees' ${#STARE_WORKTREE[@]})")
    [ ${#OSIEROCONE[@]} -gt 0 ] && co+=("$(tn ${#OSIEROCONE[@]} '%d directory left by programs' '%d directories left by programs' ${#OSIEROCONE[@]})")
    [ ${#BEZ_AKTUALIZACJI[@]} -gt 0 ] && co+=("$(tn ${#BEZ_AKTUALIZACJI[@]} '%d program without updates' '%d programs without updates' ${#BEZ_AKTUALIZACJI[@]})")
    [ ${#STARE_KOPIE[@]} -gt 0 ] && co+=("$(tn ${#STARE_KOPIE[@]} '%d old copy' '%d old copies' ${#STARE_KOPIE[@]})")
    [ ${#MARTWE_JEDNOSTKI[@]} -gt 0 ] && co+=("$(tn ${#MARTWE_JEDNOSTKI[@]} '%d dead service' '%d dead services' ${#MARTWE_JEDNOSTKI[@]})")
    [ $(( ${#STARE_KLUCZE[@]} + ${#STARE_REPO[@]} + ${#PUSTE_REPO[@]} )) -gt 0 ] && co+=("$(t 'unneeded keys or repositories')")
    [ ${#NIEUZYWANE_OBRAZY[@]} -gt 0 ] && co+=("$(tn ${#NIEUZYWANE_OBRAZY[@]} '%d Podman image' '%d Podman images' ${#NIEUZYWANE_OBRAZY[@]})")
    [ ${#POZOSTALOSCI_FLATPAK[@]} -gt 0 ] && co+=("dane po flatpakach")
    if [ "$n" -gt 0 ]; then
        wynik info Nieużywane "$(printf '%s, ' "${co[@]}" | sed 's/, $//') $(t '(step 5)')$dopisek"
    else
        wynik ok Nieużywane "$(t 'nothing to remove')$dopisek"
    fi
}
