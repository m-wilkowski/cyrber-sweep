#!/bin/bash
# Instaluje Cyrber Sweep: kod w $PREFIX/lib/cyrber-sweep (właściciel root, 0755/0644), polecenie
# $PREFIX/bin/sweep, tłumaczenia w $PREFIX/share/locale. Domyślnie PREFIX=/usr/local. Uruchom: sudo ./install.sh
# Testy wczytują wszystkie *.sh z katalogu jako moduły; wczytany instalator nic nie robi.
# Komunikaty po angielsku: instalator działa, zanim tłumaczenia trafią na miejsce.
[ "${BASH_SOURCE[0]}" = "$0" ] || return 0
set -eu
[ "$(id -u)" -eq 0 ] || { echo "install.sh: run it with sudo" >&2; exit 1; }
command -v msgfmt >/dev/null || { echo "install.sh: msgfmt not found, install the gettext package" >&2; exit 1; }
ZRODLO=$(cd "$(dirname "$0")" && pwd)
PREFIX=${PREFIX:-/usr/local}
CEL=$PREFIX/lib/cyrber-sweep
install -d -o root -g root -m 0755 "$CEL" "$PREFIX/bin"
for f in "$ZRODLO"/*.sh "$ZRODLO/cyrber-logo.txt"; do
    [ "$f" = "$ZRODLO/install.sh" ] || install -o root -g root -m 0644 "$f" "$CEL/"
done
install -o root -g root -m 0755 "$ZRODLO/sweep" "$CEL/sweep"
ln -sfn "$CEL/sweep" "$PREFIX/bin/sweep"
for po in "$ZRODLO"/komunikaty/*.po; do
    jezyk=$(basename "$po" .po)
    install -d -o root -g root -m 0755 "$PREFIX/share/locale/$jezyk/LC_MESSAGES"
    msgfmt --check-format -o "$PREFIX/share/locale/$jezyk/LC_MESSAGES/cyrber-sweep.mo" "$po"
done
echo "Installed in $CEL, command: $PREFIX/bin/sweep"
