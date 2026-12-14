#!/bin/bash
# Blokada przebiegu znika razem z sweep. Pętla podtrzymująca sudo w tle dziedziczyła deskryptor
# blokady, więc jej `sleep 60` trzymał ją do minuty po końcu przebiegu, a drugi sweep zaraz potem
# kończył się komunikatem „inny przebieg jeszcze trwa” (14.12.2026).
L=$(cd "$(dirname "$0")/.." && pwd); S=$(mktemp -d -t sweep-test.XXXXXX); trap 'rm -rf "$S"' EXIT; wynik=0
. "$L/testy/jezyk.sh"
export XDG_CONFIG_HOME="$S/config"
ok() { echo "OK   $1"; }; zle() { echo "FAIL $1"; wynik=1; }

A="$S/atrapy"; mkdir -p "$A" "$S/dom"
printf '#!/bin/bash\ncase $1 in -n|-v) exit 0 ;; esac; exec "$@"\n' >"$A/sudo"
for p in dnf flatpak fwupdmgr; do printf '#!/bin/bash\nsleep 30\n' >"$A/$p"; done
printf '#!/bin/bash\nexit 1\n' >"$A/snapper"; cp "$A/snapper" "$A/curl"
chmod +x "$A"/*
export PATH="$A:$PATH"

# B1. Przebieg przerwany w kroku 1 (atrapa dnf czeka): blokada wolna od razu po jego końcu.
HOME="$S/dom" bash "$L/sweep" -y >"$S/wyjscie" 2>&1 </dev/null &
pid=$!
for _ in $(seq 50); do grep -q 'dnf upgrade' "$S/wyjscie" && break; sleep 0.2; done
kill -TERM "$pid"; wait "$pid"
flock -n "$XDG_STATE_HOME/cyrber-sweep/.blokada" true && ok "B1 blokada wolna po końcu przebiegu" ||
    zle "B1 blokadę trzyma: $(fuser "$XDG_STATE_HOME/cyrber-sweep/.blokada" 2>&1)"
exit $wynik
