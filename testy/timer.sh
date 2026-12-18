#!/bin/bash
# Timer systemd: install.sh kładzie jednostki z szablonem na UID właściciela, a sweep --timer robi
# tylko kroki 4-6 bez testu prędkości i nie startuje na baterii poniżej BATERIA_MIN.
# Roota udają atrapy id i stat (jak w instalacja.sh), a zasilanie atrapa cat.
L=$(cd "$(dirname "$0")/.." && pwd); S=$(mktemp -d -t sweep-test.XXXXXX); trap 'rm -rf "$S"' EXIT; wynik=0
. "$L/testy/jezyk.sh"
export XDG_CONFIG_HOME="$S/config"
ok() { echo "OK   $1"; }; zle() { echo "FAIL $1"; wynik=1; }

# T1. Jednostki w $PREFIX/lib/systemd/system, polecenie z PREFIX, właściciel z nazwy instancji.
#     Skrypt z kontekstem lib_t uruchomiony wprost przez systemd zostaje w domenie init_t, której
#     SELinux nie pozwala uruchomić sudo; bash (shell_exec_t) przechodzi do unconfined_service_t.
D="$S/destdir"
env PREFIX=/usr DESTDIR="$D" bash "$L/install.sh" >/dev/null 2>&1
U="$D/usr/lib/systemd/system"
grep -qx 'ExecStart=/usr/bin/bash /usr/lib/cyrber-sweep/sweep --timer' "$U/cyrber-sweep@.service" 2>/dev/null &&
    grep -qx 'Environment=PKEXEC_UID=%i' "$U/cyrber-sweep@.service" && grep -qx 'Type=oneshot' "$U/cyrber-sweep@.service" &&
    ok "T1 usługa z poleceniem i właścicielem" || zle "T1: $(cat "$U/cyrber-sweep@.service" 2>&1)"
# T2. Raz dziennie o 9:30, z nadrabianiem po włączeniu komputera.
grep -qx 'OnCalendar=\*-\*-\* 09:30:00' "$U/cyrber-sweep@.timer" 2>/dev/null && grep -qx 'Persistent=true' "$U/cyrber-sweep@.timer" &&
    grep -qx 'WantedBy=timers.target' "$U/cyrber-sweep@.timer" &&
    ok "T2 timer o 9:30 z Persistent" || zle "T2: $(cat "$U/cyrber-sweep@.timer" 2>&1)"
# T3. Jednostki poprawne dla systemd (tam, gdzie jest systemd-analyze).
if command -v systemd-analyze >/dev/null && [ -d /run/systemd/system ]; then
    sed -i "s|/usr/lib/cyrber-sweep/sweep|$L/sweep|" "$U/cyrber-sweep@.service"
    out=$(systemd-analyze verify "$U/cyrber-sweep@1000.timer" 2>&1) && ok "T3 systemd-analyze verify" || zle "T3: $out"
fi

mkdir "$S/atrapy" "$S/dom" "$S/kod" "$S/ps"
printf '#!/bin/bash\n[ "$1" = -u ] && echo 0 || exec /usr/bin/id "$@"\n' >"$S/atrapy/id"
printf '#!/bin/bash\nfor p in "${@:3}"; do echo "0 755"; done\n' >"$S/atrapy/stat"
printf '#!/bin/bash\necho "$*" >>"%s/sudo.log"; exit 1\n' "$S" >"$S/atrapy/sudo"
# cat ścieżki zasilania czyta z $S/ps, resztę z prawdziwego cat.
printf '#!/bin/bash\n[ "$#" = 1 ] && [ "${1#/sys/class/power_supply/}" != "$1" ] && exec /usr/bin/cat "%s/ps/${1#/sys/class/power_supply/}"\nexec /usr/bin/cat "$@"\n' "$S" >"$S/atrapy/cat"
chmod +x "$S/atrapy/"*
cp "$L"/sweep "$L"/*.sh "$L"/sweep-logo.txt "$S/kod/"
jako_root() { rm -f "$S/sudo.log"; env -u XDG_STATE_HOME -u PKEXEC_UID HOME="$S/dom" PATH="$S/atrapy:$PATH" bash "$S/kod/sweep" "$@" 2>&1 </dev/null; }
zasilanie() { mkdir -p "$S/ps/AC" "$S/ps/BAT0"; echo "$1" >"$S/ps/AC/online"; echo "$2" >"$S/ps/BAT0/capacity"; }

# T4. Bateria 20% bez zasilacza: koniec bez błędu, zanim cokolwiek wywoła sudo.
zasilanie 0 20; out=$(jako_root --timer); kod=$?
[ $kod -eq 0 ] && grep -q "20%" <<<"$out" && [ ! -e "$S/sudo.log" ] &&
    ok "T4 bez przebiegu na baterii" || zle "T4 ($kod, sudo: $(cat "$S/sudo.log" 2>/dev/null)): $out"
# T5. Na zasilaczu root przechodzi do kroków 4-6 (pełny przebieg odrzuciłby jak w I6) i woła sudo.
zasilanie 1 20; out=$(jako_root --timer)
grep -q "true" "$S/sudo.log" 2>/dev/null && ! grep -q -- "--stan" <<<"$out" &&
    ok "T5 na zasilaczu przebieg --stan" || zle "T5 (sudo: $(cat "$S/sudo.log" 2>/dev/null)): $out"
# T6. --timer włącza --stan i --bez-predkosci.
out=$(env HOME="$S/dom" bash -c 'L=$1; set -- --timer; . <(sed -n "/^TAK=()/,/^done/p" "$L/sweep"); echo "$TYLKO_STAN $BEZ_PREDKOSCI $Z_TIMERA"' _ "$L" 2>&1)
[ "$out" = "1 1 1" ] && ok "T6 --timer to --stan --bez-predkosci" || zle "T6: $out"
# T7. Pomoc opisuje opcję i polecenie włączenia timera.
out=$(bash "$L/sweep" --help 2>&1)
grep -q -- '--timer' <<<"$out" && grep -qF 'systemctl enable --now cyrber-sweep@' <<<"$out" &&
    ok "T7 pomoc o timerze" || zle "T7: $out"
# T8. Dymek z usługi timera idzie do menedżera użytkownika jako osobna usługa. Proces w zakresie
#     (--scope) zostawał w cgroup usługi systemowej i ginął z nią, zanim ktoś kliknął dymek.
rm -f "$S/systemd-run.log"
env HOME="$S/dom" LOG="$S/log" PODSUMOWANIE="$S/pods" MODULY="$L" bash -c 'set -u; for m in "$1"/*.sh; do . "$m"; done
    wynik uwaga Sieć wolno; powiadom; wait' _ "$L" >/dev/null 2>&1
grep -q -- '--user' "$S/systemd-run.log" 2>/dev/null && ! grep -q -- '--scope' "$S/systemd-run.log" &&
    ok "T8 dymek jako usługa użytkownika" || zle "T8: $(cat "$S/systemd-run.log" 2>&1)"
# T9. Root nie pyta gh o token: gh szuka go w keyringu przez sesyjną magistralę dbus, której root
#     nie ma, więc autostart uruchamiał dbus-daemon roota, a ten zbierał co dzień 15 odmów SELinux
#     na plikach usług flatpaków (15-18.12.2026). Bez tokenu GitHub API daje 60 zapytań na godzinę.
rm -f "$S/gh.log"
env -u GITHUB_TOKEN bash -c 'id() { [ "${1:-}" = -u ] && echo 0 || command id "$@"; }; gh() { echo "$*" >>"$S/gh.log"; }
    S=$1; . "$2/wspolne.sh"' _ "$S" "$L" >/dev/null 2>&1
[ ! -e "$S/gh.log" ] && ok "T9 root bez gh auth token" || zle "T9: $(cat "$S/gh.log")"
exit $wynik
