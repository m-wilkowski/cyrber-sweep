# Przykładowa wtyczka Cyrber Sweep: program instalowany z RPM-a z wydań na GitHubie, którego nie
# aktualizuje dnf. Skopiuj do ~/.config/cyrber-sweep/wtyczki.d/NAZWA.sh i zmień trzy wartości niżej.
# shellcheck shell=bash
#
# NAZWA       nazwa w raporcie (wymagana), do tego co najmniej jedna funkcja albo ZNANE_PLIKI
# PAKIET      nazwa RPM-a; krok 5 nie zgłasza go wtedy jako pakietu spoza repozytoriów
# WSKAZOWKA   co zrobić ręcznie, gdy wtyczka nie ma wtyczka_aktualizuj
# ZNANE_PLIKI wzorce nazw albo celów plików w ~/.local/bin, ~/bin i ~/.cargo/bin, które aktualizuje
#             wtyczka, więc krok 5 ich nie zgłasza, np. ("narzedzie" "$HOME/.narzedzie/*")
# wtyczka_wersje               wypisuje „ZAINSTALOWANA NAJNOWSZA”, nic, gdy programu nie ma
# wtyczka_aktualizuj OBECNA NAJNOWSZA   krok 1 instaluje NAJNOWSZA; kod różny od 0 to błąd
# wtyczka_narzedzia            krok 2, np. aktualizuj narzedzie narzedzie update
# wtyczka_sprzatanie           krok 3, np. usun_stare_wersje "$HOME/.narzedzie/wersje" narzedzie
#
# Do dyspozycji są funkcje Sweepa: github_najnowsza REPO („wersja adres sha256” RPM-a x86_64
# z ostatniego wydania), zainstaluj_rpm NAZWA ADRES SUMA, nowsza A B, aktualizuj NARZĘDZIE
# POLECENIE..., usun_stare_wersje KATALOG POLECENIE i usun_nieuruchomione OPIS PLIK...

NAZWA="Przykład"
PAKIET=przyklad
REPO=wlasciciel/przyklad

wtyczka_wersje() {
    local obecna najnowsza
    obecna=$(rpm -q --qf '%{VERSION}' "$PAKIET" 2>/dev/null) || return 0
    read -r najnowsza _ <<<"$(github_najnowsza "$REPO")"
    echo "$obecna $najnowsza"
}

wtyczka_aktualizuj() {
    local wersja adres suma
    read -r wersja adres suma <<<"$(github_najnowsza "$REPO")"
    [ "$wersja" = "$2" ] && [ "$adres" != - ] && [ "$suma" != - ] || return 1
    zainstaluj_rpm "$NAZWA" "$adres" "$suma"
}
