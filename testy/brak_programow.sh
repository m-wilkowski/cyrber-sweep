#!/bin/bash
# Fedora bez flatpaka, fwupd i pip (obraz Cloud, Server): sweep pomija te kroki bez błędów,
# tak jak pomija brak dockera. PATH ma dowiązania do programów systemu poza tymi trzema.
L=$(cd "$(dirname "$0")/.." && pwd); S=$(mktemp -d -t sweep-test.XXXXXX); trap 'rm -rf "$S"' EXIT; wynik=0
. "$L/testy/jezyk.sh"
# Konfiguracja i wtyczki z prawdziwego ~ nie mogą trafić do testów.
export XDG_CONFIG_HOME="$S/config"
ok() { echo "OK   $1"; }; zle() { echo "FAIL $1"; wynik=1; }
B=$S/bin; mkdir -p "$B" "$S/dom/.config/obcy-program" "$S/dom/.zzpolecenie"; rm "$B/flatpak"
for p in /usr/bin/* /usr/sbin/*; do
    case ${p##*/} in flatpak|fwupdmgr|python3) continue ;; esac
    [ -L "$B/${p##*/}" ] || ln -s "$p" "$B/${p##*/}"
done
printf '#!/bin/sh\n' >"$B/zzpolecenie"; chmod +x "$B/zzpolecenie"
printf '#!/bin/sh\n[ "$1 $2" = "-m pip" ] && { echo "No module named pip" >&2; exit 1; }\nexec /usr/bin/python3 "$@"\n' >"$B/python3"; chmod +x "$B/python3"
uruchom() {
    env PATH="$B" HOME="$S/dom" bash -c 'unset GITHUB_TOKEN; export LOG=$HOME/log PODSUMOWANIE=$HOME/pods KATALOG_LOGOW=$HOME
        TAK=(); set -u; for m in '"$L"'/*.sh; do . "$m"; done; '"$1"'; echo "BLEDY=${#BLEDY[@]}"' 2>&1
}

# P1. Kroki 1 i 3: bez flatpaka i fwupd nie ma nagłówków, „command not found” ani błędów w podsumowaniu.
out=$(uruchom 'aktualizuj_flatpaki; aktualizuj_firmware; usun_nieuzywane_flatpaki')
! grep -qE 'not found|flatpak|fwupd' <<<"$out" && grep -q 'BLEDY=0' <<<"$out" &&
    ok "P1 bez flatpaka i fwupd kroki pominięte" || zle "P1: $out"

# P2. Higiena: brak flatpaka to pusta lista flatpaków, a nie powód do pominięcia całego sprawdzenia.
#     Moduły działają jak w sweep z set -u: nieustawiona lista flatpaków ucinała listę poleceń,
#     więc katalog polecenia z PATH (na VM 29.11.2026 ~/.local) wychodził jako sierota.
out=$(uruchom 'osierocone_katalogi; echo "KOD=$?"; osierocone_flatpaki; echo "KOD=$?"')
grep -q obcy-program <<<"$out" && ! grep -q zzpolecenie <<<"$out" && [ "$(grep -c 'KOD=0' <<<"$out")" = 2 ] && ! grep -q 'not found' <<<"$out" &&
    ok "P2 higiena bez flatpaka sprawdza dane po programach" || zle "P2: $out"

# P3. Kontrola: bez fwupd nie ma linii o poziomie HSI, bez pip nie ma uwagi o konfliktach pip.
out=$(uruchom 'kontrola_hsi; dnf() { :; }; kontrola_zaleznosci')
! grep -qE 'HSI|pip' <<<"$out" && ! grep -q UWAGA <<<"$out" && grep -q 'dnf' <<<"$out" &&
    ok "P3 kontrola bez fwupd i pip bez fałszywych uwag" || zle "P3: $out"

exit $wynik
