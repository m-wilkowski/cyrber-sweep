# Zmiany

## Nieopublikowane

## 0.4.17 (01.01.2027)

- Po aktualizacji pakietów pełny przebieg trwa krócej: `dnf check` działa w tle już od kroku 3, a krok 4 czyta gotowy wynik.

## 0.4.16 (30.12.2026)

- Uwaga o usługach na starych bibliotekach przy długiej liście podaje dwie nazwy i liczbę pozostałych; pełna lista zostaje w kroku 4.

## 0.4.15 (29.12.2026)

- Długi wiersz podsumowania zawija się pod swoją kolumną, a nie na logo; w oknie węższym niż około 90 znaków logo znika.
- Logo nie ma jasnych kresek między pełnymi polami przy ułamkowej skali ekranu.
- Linie nagłówków i panelu uwag kończą się w tej samej kolumnie, a panel oddziela od nagłówka pusty wiersz.

## 0.4.14 (28.12.2026)

- Czekanie dnf na odpowiedź w terminalu nie wchodzi do czasu kroku ani przebiegu, krok podaje je osobno, a po minucie przychodzi powiadomienie.
- Usługa użytkownika uruchomiona przez `systemd-run` i zatrzymana poleceniem stop nie daje uwagi, nawet gdy zakończyła się błędem.
- Odmowa SELinux dla `pasta` przy pliku w `~/.cache`, do którego powłoka przekierowała wynik, należy do znanych przypadków.
- Uwaga o krótkim dzienniku ma poprawną odmianę przy kontenerach Podmana.

## 0.4.13 (26.12.2026)

- Krok 4 pokazuje, kiedy systemowi zabrakło pamięci i które programy zabiło jądro; brak pamięci z ostatniej doby daje uwagę, a przekroczony limit kontenera albo jednostki zwykłą linię.
- Odmowy SELinux, które dostaje zamknięty kontener przy devpts i kluczach sesji albo nft przy pliku z przekierowanym wynikiem, należą do znanych przypadków i nie dają uwagi.
- Uwaga o krótkim dzienniku liczy kontenery Podmana razem, zamiast wskazywać program, który pisze mniej od nich.
- Awarie skryptów z `~/.cache` zostają na liście kroku 4, ale nie dają uwagi „pada regularnie”.
- Przebieg trwa krócej przy wielu worktree i kontenerach: stan i rozmiary worktree sweep sprawdza po sześć naraz, rozmiary Podmana i Dockera liczy w tle, a o wolumeny Dockera pyta raz zamiast osobno o każdy.
- Zbędny worktree jest tuż przed usunięciem sprawdzany jeszcze raz, więc plik zapisany w trakcie kroku go chroni.
- Gdy serwer lustrzany Fedory jest w tyle, sweep pobiera od nowa tylko metadane `updates`, a nie wszystkich repozytoriów.

## 0.4.12 (25.12.2026)

- Uwaga o dzienniku krótszym niż tydzień wskazuje program, który zapisał najwięcej linii w całym dzienniku, a nie w ostatniej godzinie.
- Gdy krok 1 bierze metadane `updates` z serwera głównego Fedory, kroki 4 i 5 czytają ten sam cache, więc sprawdzenie poprawek bezpieczeństwa nie kończy się błędem, a sprawdzenie restartu nie pobiera metadanych od nowa.
- Lista pakietów, które dnf zostawił po kroku 1, powstaje z metadanych odświeżonych w tym przebiegu, a nie ze starszego cache użytkownika.

## 0.4.11 (23.12.2026)

- Lista awarii w kroku 4 podaje przy Node, Pythonie i innych interpreterach nazwę skryptu, a awarie skryptu, którego nie ma na dysku (np. z piaskownicy), nie dają uwagi „pada regularnie”.
- Powiadomienie po przebiegu z timera nie ginie już razem z usługą, bo sweep kończy pracę dopiero po jego uruchomieniu.

## 0.4.10 (22.12.2026)

- Sprawdzanie worktree w kroku 3 i w przebiegu z timera trwa krócej, bo sweep pobiera listy PR/MR do ośmiu repozytoriów naraz (79 worktree z 10 repozytoriów: około 13 s zamiast 21 s); milczący serwer GitLaba nadal czeka raz.
- Krok 5 liczy rozmiary pamięci podręcznej po cztery katalogi naraz.
- Log kroku 5 podaje czas jego części: programów i pozostałości, worktree i pamięci podręcznej.

## 0.4.9 (22.12.2026)

- Krok 3 usuwa czysty worktree, którego HEAD jest wcześniejszą wersją scalonego PR/MR, zamiast zostawiać go z opisem „scalony, ale HEAD inny niż w PR”; commit spoza PR-a nadal chroni katalog.
- Podsumowanie podaje osobno worktree w toku i do sprawdzenia („worktree: 79 w toku, 4 do sprawdzenia w kroku 5”), a obie liczby sumują się do wszystkich.
- Log kroku 3 podaje czas sprawdzania worktree osobno, a nie w pozycji „stare wersje”.
- W logu przebiegu z timera uwaga o pominiętych wtyczkach stoi za sekcją „Aktualizacje do zrobienia ręcznie”, a nie w jej środku.

## 0.4.8 (21.12.2026)

- Krok 4 nie pokazuje już interfejsu tap maszyny wirtualnej (libvirt `vnet0`) jako VPN.
- Krok 5 nie liczy już do sprawdzenia worktree z otwartym MR i samymi plikami ignorowanymi, gdy serwer GitLaba nie odpowiada, a dowiązanie `node_modules` nie blokuje sprzątania worktree.
- Uwaga o wolnym pobieraniu przy Wi-Fi radzi porównać pomiar przez kabel albo bliżej punktu dostępowego zamiast sprawdzać kabel i port w routerze.
- Gdy serwer lustrzany Fedory dwa razy z rzędu podaje zaległe metadane `updates`, trzecia próba i aktualizacja w kroku 1 biorą je z serwera głównego Fedory zamiast kończyć krok błędem.

## 0.4.7 (21.12.2026)

- Kontrola logowania Claude Code w kroku 4 nie daje już fałszywej uwagi „nie jest zalogowany”, gdy sweep działa w terminalu: `claude` czekał na terminal i po 20 s ginął bez odpowiedzi.

## 0.4.6 (20.12.2026)

- Krok 4 sprawdza strony z nowego klucza `STRONY`: uwaga, gdy strona nie odpowiada (z powodem z curl, po drugiej próbie), zwraca kod spoza 2xx i 3xx albo jej certyfikat TLS wygasa za mniej niż 21 dni; bez internetu kontrola jest pomijana.
- Krok 4 ostrzega w części o sieci, gdy klucz Tailscale wygasa za mniej niż 7 dni albo już wygasł, z poleceniem `tailscale up --force-reauth`.
- Przy `ANALIZA_AI=claude` krok 4 sprawdza, czy Claude Code właściciela jest zalogowany, i bez logowania daje uwagę z poleceniem `claude auth login`, zamiast cicho pomijać opisy AI.

## 0.4.5 (18.12.2026)

- Krok 4 zgłasza odmowy SELinux od poprzedniego przebiegu zamiast z ostatniej doby, więc każdą odmowę pokazuje raz, a uwaga podaje polecenie `journalctl` z tym samym oknem, które działa bez sudo.

## 0.4.4 (18.12.2026)

- Przebieg z timera robi kroki 5 i 6 jako właściciel (`runuser`), więc daje te same wyniki co przebieg ręczny; jako root nie widział `~/.local/bin`, flatpaków użytkownika ani wtyczek i zgłaszał np. agy, claude i `~/.codex` jako pozostałości.
- Przebieg z timera sprawdza usługi użytkownika przez jego magistralę zamiast `systemctl --user -M`, które w usłudze timera kończyło się „Bad message” i dwiema odmowami SELinux `systemd → initrc_t`.

## 0.4.3 (18.12.2026)

- Uwaga o nowych usługach z oceną UNSAFE nie wraca dla usług, które działają tylko czasem (packagekit, usbmuxd, user@0), bo sweep pamięta wszystkie usługi widziane we wcześniejszych przebiegach.
- Krok 1 liczy w podsumowaniu flatpaki, które `flatpak update` doinstalował jako powiązane rozszerzenia (GL, kodeki), a log wymienia je jako `+ ref`.
- Przebieg z timera (root) nie pyta `gh` o token, więc nie uruchamia sesyjnej magistrali dbus roota, która co dzień dawała 15 odmów SELinux `dbus-daemon → var_lib_t` i uwagę w raporcie.

## 0.4.2 (17.12.2026)

- Podsumowanie kroku 5 liczy worktree z otwartym PR/MR razem z tymi, które mają same pliki ignorowane, i podaje, ile worktree trzeba sprawdzić ręcznie (bez PR, ze zmianami, z commitami tylko lokalnie).
- Zwolnione miejsce w podsumowaniu sprzątania obejmuje usunięte worktree, a ich lista stoi w logu pod wierszem `✕ worktree`. Uwaga o nowych usługach z oceną UNSAFE wymienia w podsumowaniu wszystkie usługi.
- Krok 2 pokazuje wynik `npm install -g` i `cargo install` jako pozycje `↑` oraz zgłasza narzędzie z `uv tool`, które stoi na starej wersji bez extra podanego przy instalacji, z poleceniem naprawy.
- Katalog w `~/.local/share` z odpowiednikiem w `/usr/share` (`dbus-1`, `icons`, `themes`) nie jest już uznawany za pozostałość po programie.
- Analiza AI oznacza przypuszczenia i nie łączy zdarzeń samą kolejnością, bo kontrole dziennika obejmują ostatnią dobę.

## 0.4.1 (14.12.2026)

- `sweep --plan` sprawdza narzędzia z kroku 2 także wtedy, gdy pełny przebieg sprawdził je w ciągu doby, a z firmware pokazuje tylko urządzenia z aktualizacją, jako pozycje `↑`.
- Cache pip, miniatury i zrzuty awarii w sprzątaniu podają rozmiar, cache pip stoi pod nagłówkiem „cache npx i pip”, a plan nie pokazuje nagłówków sekcji, w których nie ma nic do zrobienia.

## 0.4.0 (14.12.2026)

- Drugi `sweep` uruchomiony zaraz po pierwszym nie kończy się już komunikatem „inny przebieg jeszcze trwa”: blokadę przebiegu trzymało do minuty po jego końcu podtrzymywanie sudo w tle.
- `sweep --plan` (`--dry-run`) pokazuje, co zaktualizowałby krok 1: tabelę pakietów z `dnf upgrade --assumeno`, flatpaki, programy z wtyczek i firmware, bez migawki i bez zmian w systemie. Plan nie zmienia okna spraw ani nie wysyła dymka.
- `sweep --plan` pokazuje też nowsze wersje narzędzi z kroku 2 (uv, `uv tool`, Rust, npm, cargo, pip, binarki z GitHuba) bez ich instalowania, a `bun`, `uv python` i narzędzia z wtyczek, których nie da się sprawdzić na sucho, wypisuje jako „poza planem”.
- `sweep --plan` pokazuje też, co usunęłoby albo przeniosło do kwarantanny sprzątanie z kroku 3 (pakiety z `dnf autoremove --assumeno`, dziennik, zrzuty awarii, cache, stare wersje, pozostałości, worktree, wolumeny Dockera) i ile miejsca by to zwolniło, bez pakietów. `flatpak uninstall --unused`, `uv cache prune`, `npm cache verify`, `cargo-cache`, `docker builder prune` i sprzątanie wtyczek plan wypisuje jako „poza planem”.
- Plan ma legendę znaków (↑ zaktualizowałby, ✕ usunąłby, ↷ przeniósłby do kwarantanny), nagłówki z poleceniami, które naprawdę uruchamia (`dnf upgrade --assumeno`, `flatpak remote-ls --updates`, `fwupdmgr get-updates`), i nie mówi „usunięto” o niczym, czego nie usunął. Pełny przebieg pokazuje stare wpisy npx jako pozycje `✕`, jak resztę sprzątania.
- Polska odmiana „1 plik nieużywany od 30 dni” w sprzątaniu cache i „1 dzień starszy niż 30 dni usunięty na dobre” w kwarantannie.

## 0.3.0 (14.12.2026)

- Codzienny przegląd stanu z systemowego timera: po `sudo systemctl enable --now cyrber-sweep@$(id -u).timer` Sweep o 9:30 (albo zaraz po włączeniu komputera) sprawdza kroki 4-6 bez testu prędkości i pokazuje dymek tylko wtedy, gdy znajdzie sprawy. Na baterii poniżej `BATERIA_MIN` bez zasilacza przebieg z timera nie startuje.
- Dymek po przebiegu działa jako osobna usługa użytkownika, więc czeka na kliknięcie także po końcu przebiegu z timera.

## 0.2.0 (14.12.2026)

- Program nazywa się teraz Sweep i ma nowe logo w podsumowaniu, a pakiet, polecenie `sweep` i katalogi konfiguracji zostają bez zmian.
- Kliknięcie dymka po przebiegu otwiera okno spraw, w którym przycisk Napraw uruchamia w terminalu polecenie naprawcze, a przycisk Ignoruj ten rodzaj ukrywa powtarzalną sprawę w kolejnych dymkach. Dymek działa także po zamknięciu okna terminala.
- Po ustawieniu `ANALIZA_AI=claude` w konfiguracji model językowy z abonamentu właściciela czyta przebieg ze sprawami i proponuje polecenie naprawcze, które okno spraw pokazuje z ostrzeżeniem przed uruchomieniem.
- Krok 4 zgłasza pakiety, które dnf pominął przy aktualizacji, usługi, które padły od startu systemu, choć nie są już w stanie failed, zajętość miejsca i i-węzłów `/tmp`, a także usługi działające na starych bibliotekach z restartem w oknie spraw.
- Bez VPN sweep sprawdza serwer GitLaba w 3 sekundy zamiast czekać na `glab`, pyta go raz na przebieg i podaje stan merge requestów z ostatniego przebiegu, w którym serwer odpowiedział.
- Flatpak ma trzy próby sprawdzenia aktualizacji, błąd podaje przyczynę od flatpaka, a log wymienia zaktualizowane aplikacje.
- Domyślna aplikacja typu plików nie trafia do aplikacji nieużywanych, rozmiar dziennika przy polskim locale nie traci części ułamkowej, a odmowy SELinux do nieoznaczonych jeszcze urządzeń przy starcie systemu nie dają uwagi.

## 0.1.7 (05.12.2026)

- Odmowy SELinux przy odczycie katalogu `/dev/accel` z NPU AMD przez programy użytkownika oraz przy przejściu `pasta` przez `~/.local` nie dają już uwagi.
- Awarie programów budowanych w katalogu domowym (katalogi `build/` i `target/`) zostają na liście z dopiskiem „w budowie”, ale nie dają uwagi „pada regularnie”.
- Sweep nie proponuje odinstalowania samego siebie, gdy uruchamiasz go poleceniem w terminalu zamiast skrótu z menu.

## 0.1.6 (04.12.2026)

- Ikona w stylu pozostałych aplikacji i skrót „Cyrber Sweep” w menu, który uruchamia przegląd w terminalu.
- Po przebiegu z uwagami albo błędami sweep wysyła powiadomienie z ikoną i listą obszarów, a po czystym przebiegu nie wysyła nic.
- Ping i prędkość łącza z bieżącego pomiaru stoją w podsumowaniu jasnym tekstem, w wierszu Sieć, a wiersz wyniku pokazuje stan łącza i trend pobierania.
- Odmowy SELinux dla `pasta` przy katalogach z PATH oraz dla journald i zram-generator przy starcie systemu nie dają już uwagi.
- Kopia zrobiona przez `cp -p` nie trafia do starych kopii, bo wiek liczy się także od dnia jej powstania.

## 0.1.5 (03.12.2026)

- Gdy GitLab nie odda którejś strony listy merge requestów, raport worktree pokazuje „stan PR nieznany” zamiast fałszywego „bez PR”, a worktree zostaje na dysku do następnego przebiegu.

## 0.1.4 (01.12.2026)

- Wywołania kończące się przed przebiegiem, takie jak `--config`, `--quarantine` albo start bez terminala, nie zostawiają pustego pliku w katalogu logów, więc nie wypychają z rotacji logów prawdziwych przebiegów.

## 0.1.3 (01.12.2026)

- Program działający w tle jako usługa użytkownika, uruchamiany bez skrótu z menu, nie trafia już do aplikacji nieużywanych, jeśli jego usługa działa.
- Sweep nie proponuje wyłączenia repozytorium, które dostarcza aktualizacje pakietu zainstalowanego z lokalnego pliku RPM.
- Raport worktree wymienia pliki ignorowane, które chronią katalog przed usunięciem, razem ze stanem gałęzi i PR/MR, zamiast nazywać je niezacommitowanymi zmianami.

## 0.1.2 (29.11.2026)

- Po aktualizacji jądra, do restartu, Sweep nie zgłasza czekającej poprawki bezpieczeństwa dla jądra starszego niż zainstalowane.
- Sweep nie proponuje wyłączenia repozytorium `fedora` po pełnej aktualizacji Fedory Workstation, gdy żaden zainstalowany pakiet nie pochodzi już z niego.

## 0.1.1 (29.11.2026)

- Na świeżej Fedorze, przed pierwszą aktualizacją, Sweep nie proponuje już wyłączenia repozytorium `updates`, z którego przychodzą poprawki systemu.

## 0.1.0 (29.11.2026)

Pierwsza wersja publiczna.

- Pakiet RPM w COPR (`m-wilkowski/cyrber-sweep`) dla Fedory 44, 45 i Rawhide, z kodem w `/usr/lib/cyrber-sweep`.

- Instalacja do `/usr/local` przez `install.sh`; root odmawia pracy z kodem, który może zmienić ktoś inny niż root.
- Jako root Sweep wykonuje tylko `--stan`.
- Plik konfiguracji `~/.config/cyrber-sweep/config` i opcja `--config`.
- Wtyczki w `~/.config/cyrber-sweep/wtyczki.d` dla programów spoza repozytoriów oraz dla kroków 2, 3 i 5.
- Neutralne wartości domyślne i komentarze, bez ustawień jednej maszyny.
- README po polsku i angielsku, licencja Apache-2.0.
- Interfejs po angielsku i po polsku przez gettext: tekst źródłowy po angielsku, tłumaczenie w `komunikaty/pl.po`, wybór przez `JEZYK` albo locale, angielskie odpowiedniki opcji (`--status`, `--network`, `--quarantine` i inne).
