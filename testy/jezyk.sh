# shellcheck shell=bash
# Wczytywany przez testy po ustawieniu L i S: interfejs po polsku z komunikaty/pl.po skompilowanym
# do katalogu testu, bez zależności od locale maszyny. Test angielskiej wersji ustawia JEZYK=en.
mkdir -p "$S/locale/pl/LC_MESSAGES"
msgfmt -o "$S/locale/pl/LC_MESSAGES/cyrber-sweep.mo" "$L/komunikaty/pl.po" || exit 1
export JEZYK=pl TEXTDOMAINDIR=$S/locale
# Moduły działają w testach z set -u jak w sweep, a sweep ustawia katalog logów przed ich wczytaniem.
mkdir -p "$S/logi"
export KATALOG_LOGOW=$S/logi
