# Zmiany

## Nieopublikowane

Pierwsza wersja przygotowana do publikacji.

- Instalacja do `/usr/local` przez `install.sh`; root odmawia pracy z kodem, który może zmienić ktoś inny niż root.
- Jako root Sweep wykonuje tylko `--stan`.
- Plik konfiguracji `~/.config/cyrber-sweep/config` i opcja `--config`.
- Wtyczki w `~/.config/cyrber-sweep/wtyczki.d` dla programów spoza repozytoriów oraz dla kroków 2, 3 i 5.
- Neutralne wartości domyślne i komentarze, bez ustawień jednej maszyny.
- README po polsku i angielsku, licencja Apache-2.0.
- Interfejs po angielsku i po polsku przez gettext: tekst źródłowy po angielsku, tłumaczenie w `komunikaty/pl.po`, wybór przez `JEZYK` albo locale, angielskie odpowiedniki opcji (`--status`, `--network`, `--quarantine` i inne).
