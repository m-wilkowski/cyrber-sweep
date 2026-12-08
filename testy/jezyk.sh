# shellcheck shell=bash
# Wczytywany przez testy po ustawieniu L i S: interfejs po polsku z komunikaty/pl.po skompilowanym
# do katalogu testu, bez zależności od locale maszyny. Test angielskiej wersji ustawia JEZYK=en.
mkdir -p "$S/locale/pl/LC_MESSAGES"
msgfmt -o "$S/locale/pl/LC_MESSAGES/cyrber-sweep.mo" "$L/komunikaty/pl.po" || exit 1
export JEZYK=pl TEXTDOMAINDIR=$S/locale
# Moduły działają w testach z set -u jak w sweep, a sweep ustawia katalog logów przed ich wczytaniem.
mkdir -p "$S/logi"
export KATALOG_LOGOW=$S/logi
# Podsumowanie z uwagami wysyła dymek przez notify-send, a test nie może go pokazać na pulpicie.
mkdir -p "$S/bin"; printf '#!/bin/sh\n' >"$S/bin/notify-send"; chmod +x "$S/bin/notify-send"
export PATH=$S/bin:$PATH
# Dymek czeka na kliknięcie w osobnej jednostce systemd-run --user, a test nie może jej zakładać:
# atrapa zapisuje argumenty i uruchamia polecenie po „--” na miejscu.
printf '#!/bin/sh\necho "$*" >>"%s/systemd-run.log"\nwhile [ "$1" != -- ]; do shift; done; shift\nexec "$@"\n' "$S" >"$S/bin/systemd-run"; chmod +x "$S/bin/systemd-run"
# wspolne.sh bierze token z `gh auth token` (pęk kluczy przez D-Bus), a gpg, dnf, flatpak i uv piszą
# w ~/.gnupg i katalogach XDG. Test nie może czytać tokenu ani zapisywać poza swoim katalogiem.
printf '#!/bin/sh\nexit 1\n' >"$S/bin/gh"; chmod +x "$S/bin/gh"
# Prawdziwy flatpak pyta o zainstalowane aplikacje przez systemową szynę D-Bus, a atrapa ich nie ma.
printf '#!/bin/sh\n' >"$S/bin/flatpak"; chmod +x "$S/bin/flatpak"
mkdir -p -m 700 "$S/gnupg"
export GNUPGHOME=$S/gnupg XDG_STATE_HOME=$S/state XDG_CACHE_HOME=$S/cache XDG_DATA_HOME=$S/data
# Tryb pkexec w sweep ustawia stały PATH bez atrapy gh, więc szyna sesji też wskazuje pustkę.
export DBUS_SESSION_BUS_ADDRESS=unix:path=$S/brak-szyny
