#!/bin/bash
# Pod pkexec (root) nic nie może wykonywać kodu z ~ ani pisać przez dowiązania w ~ jako root.
# Root udajemy atrapą `id`; `runuser` ustawia JAKO=wlasciciel, a atrapy poleceń zapisują, kto je wywołał.
L=$(cd "$(dirname "$0")/.." && pwd); S=$(mktemp -d -t sweep-test.XXXXXX); trap 'rm -rf "$S"' EXIT; wynik=0
. "$L/testy/jezyk.sh"
# Konfiguracja i wtyczki z prawdziwego ~ nie mogą trafić do testów.
export XDG_CONFIG_HOME="$S/config"
ok() { echo "OK   $1"; }; zle() { echo "FAIL $1"; wynik=1; }
nowy() { T=$(mktemp -d "$S/t.XXXX"); export T; }
uruchom() {
    bash -c 'export LOG=$T/log PODSUMOWANIE=$T/pods KATALOG_LOGOW=$T HISTORIA_SIECI=$T/siec.csv PKEXEC_UID='"$(id -u)"'
        set -u; for m in '"$L"'/*.sh; do . "$m"; done
        id() { if [ "$*" = "-u" ]; then echo 0; else command id "$@"; fi; }
        runuser() { shift 3; [ "$1" = env ] && shift 2; JAKO=wlasciciel "$@"; }
        sledz() { local p=$1; shift; echo "${JAKO:-root} $p" >>"$T/wywolania"; command "$p" "$@"; }
        '"$1" 2>&1
}
jako_root() { grep -q "^root $1\$" "$T/wywolania" 2>/dev/null; }
jako_wl() { grep -q "^wlasciciel $1\$" "$T/wywolania" 2>/dev/null; }

# B1. git w worktree: jako właściciel i bez safe.directory='*'.
nowy; git init -q "$T/repo"; git -C "$T/repo" -c user.name=t -c user.email=t@t commit -q --allow-empty -m a
uruchom 'git() { sledz git "$@"; }; stan_worktree "$T/repo"' >/dev/null
! jako_root git && jako_wl git && ok "B1a git jako właściciel" || zle "B1a git uruchomiony jako root"
grep -q "safe.directory='\*'" "$L/sprzatanie.sh" && zle "B1b safe.directory='*' nadal w kodzie" || ok "B1b bez safe.directory='*'"

# B2. Znacznik HSI: zapis jako właściciel, a dowiązanie nie nadpisuje celu.
nowy; echo nietykalny >"$T/cel"; ln -s "$T/cel" "$T/hsi.ostatnio"
uruchom 'tee() { sledz tee "$@"; }; chown() { echo "root chown" >>"$T/wywolania"; }; fwupdmgr() { echo "HSI:1!"; }; kontrola_hsi' >/dev/null
! grep -q "root chown" "$T/wywolania" 2>/dev/null && jako_wl tee && ok "B2 znacznik HSI jako właściciel" || zle "B2 znacznik HSI zapisał root"

# B3. Historia sieci: dopisanie jako właściciel.
nowy; uruchom 'tee() { sledz tee "$@"; }; chown() { echo "root chown" >>"$T/wywolania"; }; zapisz_historie_sieci "x;y"' >/dev/null
! grep -q "root chown" "$T/wywolania" 2>/dev/null && jako_wl tee && ok "B3 siec.csv jako właściciel" || zle "B3 siec.csv zapisał root"

# B4. Interpreter skryptu z ~/.local/bin i ldd: jako właściciel.
grep -q 'jako_wlasciciel "$interpreter" -c' "$L/nieuzywane.sh" && ok "B4a interpreter przez jako_wlasciciel" || zle "B4a interpreter z ~ uruchamia root"
grep -q 'jako_wlasciciel ldd' "$L/kontrola.sh" && ok "B4b ldd przez jako_wlasciciel" || zle "B4b ldd na plikach z ~ uruchamia root"

# B5. Log pod pkexec: root pisze do własnego pliku w /tmp, a do ~ przepisuje go właściciel.
#     Blokada nie obcina pliku, na który wskazuje dowiązanie.
nowy; echo nietykalny >"$T/cel"
out=$(uruchom 'tee() { sledz tee "$@"; }; nowy_log "$T/nowy.log" && echo "LOG=$LOG"; echo linia >>"$LOG"; zakoncz_log')
! grep -q "LOG=$T" <<<"$out" && grep -q linia "$T/nowy.log" && jako_wl tee && ok "B5a log przez /tmp i właściciela" || zle "B5a log: $out"
# Root nie otwiera ~/.blokada wcale, więc dowiązanie w ~ nie prowadzi go do pliku docelowego.
ln -sf "$T/cel" "$T/.blokada"; out=$(uruchom 'zablokuj "$T"; readlink "/proc/$BASHPID/fd/9"')
[ "$(cat "$T/cel")" = nietykalny ] && ! grep -qE "$T/(cel|\.blokada)\$" <<<"$out" && ok "B5b root nie otwiera blokady przez dowiązanie w ~" || zle "B5b blokada przez dowiązanie: $out"

# B6. Blokada przez wiszące dowiązanie: root nie zakłada pliku w miejscu docelowym.
nowy; ln -s "$T/nie-istnieje" "$T/.blokada"; uruchom 'zablokuj "$T"' >/dev/null
[ ! -e "$T/nie-istnieje" ] && ok "B6 blokada nie idzie przez dowiązanie" || zle "B6 root założył plik przez dowiązanie"

# B7. Usługi użytkownika root sprawdza jako właściciel przez jego magistralę, a nie przez -M UŻYTKOWNIK@:
#     -M każe systemd uruchomić jednostkę pośredniczącą, a SELinux nie pozwala mu pisać do potoku
#     usługi timera (init_t → initrc_t), więc 18.12.2026 is-active kończyło się „Bad message”.
nowy; uruchom 'systemctl() { echo "${JAKO:-root} ${XDG_RUNTIME_DIR:-} $*" >>"$T/sc"; }; systemctl_uz is-active --quiet x.service' >/dev/null
grep -q "^wlasciciel /run/user/$(id -u) --user is-active --quiet x.service$" "$T/sc" 2>/dev/null &&
    ok "B7 systemctl --user jako właściciel bez -M" || zle "B7: $(cat "$T/sc" 2>&1)"

exit $wynik
