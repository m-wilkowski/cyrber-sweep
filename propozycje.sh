# sweep: propozycje ulepszeń (krok 6). Tylko raport, niczego nie zmienia.
# Moduł wczytywany przez sweep; sam niczego nie uruchamia.
# shellcheck shell=bash

# Każda reguła sprawdza warunek na tej maszynie i odzywa się tylko wtedy, gdy ma dowód.
# Pomysły bez dowodu nie trafiają tu wcale.
# 16.11.2026 wycięte reguły już wdrożone: snapper EMPTY_PRE_POST_CLEANUP="no" (20.10) i shellcheck
# (uv tool, 20.10). Odmowy SELinux od snapperd i tak pokazuje krok 4.

PROPOZYCJE=()
# propozycja TEKST DOWÓD JAK
propozycja() {
    PROPOZYCJE+=("$1")
    echo "$ZN_PROPOZYCJA $1"
    echo "   $(t 'Evidence: %s' "$2")"
    echo "   $(t 'How: %s' "$3")"
    echo
}

# Historia 1000 linii bez dat wystarcza na kilka dni i nie pozwala ocenić, czego używasz.
regula_historii() {
    local ustawienia rozmiar linie
    ustawienia=$(cat "$HOME/.bashrc" "$HOME"/.bashrc.d/* 2>/dev/null | grep -v '^ *#')
    rozmiar=$(grep -oE 'HISTSIZE=[0-9]+' <<<"$ustawienia" | tail -1 | cut -d= -f2)
    linie=0
    [ -f "$HOME/.bash_history" ] && linie=$(wc -l <"$HOME/.bash_history")
    if [ "${rozmiar:-1000}" -lt 10000 ] || ! grep -q 'HISTTIMEFORMAT=' <<<"$ustawienia"; then
        propozycja "$(t 'a longer bash history with timestamps')" \
            "$(tn "$linie" 'the history has %d line, limit %s, no dates; the Unused section cannot judge CLI tools' 'the history has %d lines, limit %s, no dates; the Unused section cannot judge CLI tools' "$linie" "${rozmiar:-1000}")" \
            "$(t 'file %s with %s and %s' '~/.bashrc.d/40-historia.sh' "HISTSIZE=50000, HISTFILESIZE=50000, HISTTIMEFORMAT='%F %T '" 'shopt -s histappend')"
    fi
}

regula_flatpak_pozostalosci() {
    [ ${#POZOSTALOSCI_FLATPAK[@]} -gt 0 ] || return 0
    local razem
    razem=$(du -shc "${POZOSTALOSCI_FLATPAK[@]}" 2>/dev/null | tail -1 | cut -f1 | sed -E "s/([0-9])([KMGT])$/\1 \2B/; s/\./$PRZECINEK/")
    propozycja "$(t 'remove data of uninstalled flatpaks')" \
        "$(tn ${#POZOSTALOSCI_FLATPAK[@]} '%d directory in ~/.var/app without an app, %s in total' '%d directories in ~/.var/app without an app, %s in total' ${#POZOSTALOSCI_FLATPAK[@]} "$razem")" \
        "rm -rf $(printf '%s ' "${POZOSTALOSCI_FLATPAK[@]}" | sed "s|$HOME|~|g")"
}

regula_puste_repo() {
    local repo
    for repo in "${PUSTE_REPO[@]}"; do
        propozycja "$(t 'disable the %s repository' "$repo")" \
            "$(t 'no installed package comes from it, and dnf downloads its metadata on every update')" \
            "sudo dnf config-manager setopt $repo.enabled=0"
    done
}

regula_nieuzywanych_aplikacji() {
    [ -n "${NIEUZYWANE_APLIKACJE:-}" ] || return 0
    propozycja "$(t 'uninstall apps not started for %s days' "$DNI_NIEUZYWANIA")" \
        "$(awk '{ printf "%s%s", (NR > 1 ? ", " : ""), $1 }' <<<"$NIEUZYWANE_APLIKACJE") $(t '(list in step 5)')" \
        "$(t 'flatpak uninstall ID or sudo dnf remove PACKAGE; flatpak data stays in ~/.var/app')"
}

regula_timerow() {
    local timer
    for timer in fstrim.timer btrfs-scrub.timer; do
        systemctl cat "$timer" >/dev/null 2>&1 || continue
        systemctl is-enabled -q "$timer" 2>/dev/null && continue
        propozycja "$(t 'enable %s' "$timer")" \
            "$(t 'the timer is disabled, and / is btrfs on NVMe')" \
            "sudo systemctl enable --now $timer"
    done
}

regula_kosza() {
    local kosz pobrane
    kosz=$(du -sm "$HOME/.local/share/Trash" 2>/dev/null | cut -f1)
    [ "${kosz:-0}" -ge 1024 ] && propozycja "$(t 'empty the trash')" "$(t 'the trash takes %s GB' $((kosz / 1024)))" "gio trash --empty"
    pobrane=$(du -sm "$HOME/Downloads" 2>/dev/null | cut -f1)
    [ "${pobrane:-0}" -ge 5120 ] && propozycja "$(t 'review %s' '~/Downloads')" "$(t 'the directory takes %s GB' $((pobrane / 1024)))" \
        "fd . ~/Downloads --changed-before 90d -x du -sh"
    return 0
}

# Krok 6 w całości. Korzysta z wyników kroku 5, więc musi działać w tej samej powłoce.
krok_propozycji() {
    regula_historii
    regula_flatpak_pozostalosci
    regula_puste_repo
    regula_nieuzywanych_aplikacji
    regula_timerow
    regula_kosza
    if [ ${#PROPOZYCJE[@]} -gt 0 ]; then
        wynik info Propozycje "$(printf '%s; ' "${PROPOZYCJE[@]}" | sed 's/; $//') $(t '(step 6)')"
    else
        echo "$(t 'None. Nothing on this machine needs changes.')"
        wynik ok Propozycje "$(t none)"
    fi
}
