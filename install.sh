#!/bin/bash
# Instaluje Sweep: kod w $PREFIX/lib/cyrber-sweep (właściciel root, 0755/0644), polecenie
# $PREFIX/bin/sweep, tłumaczenia w $PREFIX/share/locale, ikona i skrót w menu w $PREFIX/share,
# jednostki timera w $PREFIX/lib/systemd/system. Domyślnie PREFIX=/usr/local. Uruchom: sudo ./install.sh
# Budowa pakietu: PREFIX=/usr DESTDIR=KATALOG ./install.sh bez roota, właściciela ustawia pakiet.
# Testy wczytują wszystkie *.sh z katalogu jako moduły; wczytany instalator nic nie robi.
# Komunikaty po angielsku: instalator działa, zanim tłumaczenia trafią na miejsce.
[ "${BASH_SOURCE[0]}" = "$0" ] || return 0
set -eu
DESTDIR=${DESTDIR:-}
WLASCICIEL=()
if [ -z "$DESTDIR" ]; then
    [ "$(id -u)" -eq 0 ] || { echo "install.sh: run it with sudo" >&2; exit 1; }
    WLASCICIEL=(-o root -g root)
fi
command -v msgfmt >/dev/null || { echo "install.sh: msgfmt not found, install the gettext package" >&2; exit 1; }
ZRODLO=$(cd "$(dirname "$0")" && pwd)
PREFIX=${PREFIX:-/usr/local}
CEL=$PREFIX/lib/cyrber-sweep
install -d "${WLASCICIEL[@]}" -m 0755 "$DESTDIR$CEL" "$DESTDIR$PREFIX/bin"
for f in "$ZRODLO"/*.sh "$ZRODLO/sweep-logo.txt"; do
    [ "$f" = "$ZRODLO/install.sh" ] || install "${WLASCICIEL[@]}" -m 0644 "$f" "$DESTDIR$CEL/"
done
install "${WLASCICIEL[@]}" -m 0755 "$ZRODLO/sweep" "$DESTDIR$CEL/sweep"
# Logo z wilkiem Cyrber zastąpiło 07.12.2026 logo Sweep; stary plik nie może zostać po aktualizacji.
rm -f -- "$DESTDIR$CEL/cyrber-logo.txt"
ln -sfn "$CEL/sweep" "$DESTDIR$PREFIX/bin/sweep"
for po in "$ZRODLO"/komunikaty/*.po; do
    jezyk=$(basename "$po" .po)
    install -d "${WLASCICIEL[@]}" -m 0755 "$DESTDIR$PREFIX/share/locale/$jezyk/LC_MESSAGES"
    msgfmt --check-format -o "$DESTDIR$PREFIX/share/locale/$jezyk/LC_MESSAGES/cyrber-sweep.mo" "$po"
done
install -D "${WLASCICIEL[@]}" -m 0644 "$ZRODLO/dane/cyrber-sweep.svg" "$DESTDIR$PREFIX/share/icons/hicolor/scalable/apps/cyrber-sweep.svg"
install -D "${WLASCICIEL[@]}" -m 0644 "$ZRODLO/dane/cyrber-sweep.desktop" "$DESTDIR$PREFIX/share/applications/cyrber-sweep.desktop"
JEDNOSTKI=$PREFIX/lib/systemd/system
install -d "${WLASCICIEL[@]}" -m 0755 "$DESTDIR$JEDNOSTKI"
sed "s|@PREFIX@|$PREFIX|" "$ZRODLO/dane/cyrber-sweep@.service" | install "${WLASCICIEL[@]}" -m 0644 /dev/stdin "$DESTDIR$JEDNOSTKI/cyrber-sweep@.service"
install "${WLASCICIEL[@]}" -m 0644 "$ZRODLO/dane/cyrber-sweep@.timer" "$DESTDIR$JEDNOSTKI/"
echo "Installed in $DESTDIR$CEL, command: $PREFIX/bin/sweep"
