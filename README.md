# Cyrber Sweep

[English](README.en.md)

Cyrber Sweep to polecenie `sweep` dla Fedory Workstation, które w jednym przebiegu aktualizuje system i narzędzia użytkownika, sprząta pamięć podręczną i stare wersje, sprawdza bezpieczeństwo, zdrowie dysków i sieć, a na końcu pokazuje podsumowanie z listą spraw do załatwienia. Sweep usuwa tylko to, co odtworzy się samo; pozostałości po programach odkłada na 30 dni do kwarantanny, a o reszcie tylko informuje.

Interfejs mówi po angielsku albo po polsku, a język wybierasz tak, jak opisuje sekcja [Język](#język).

## Wymagania

- Fedora Workstation.
- Zalecany snapper z konfiguracją `root` (`sudo snapper -c root create-config /` na btrfs): Sweep zakłada wtedy parę migawek pre/post wokół aktualizacji, a bez snappera aktualizuje bez migawek i zgłasza to w kroku 4.
- `bash`, `python3`, `dnf`, `flatpak`, `fwupdmgr` i `curl` z instalacji Fedory.
- `gettext` (`msgfmt` dla instalatora), a do polskiego interfejsu `glibc-langpack-pl`.
- Opcjonalnie: `fastfetch` (podsumowanie z logo), `gh` i `glab` (stan PR/MR przy worktree), `restic` (sprawdzanie kopii), `docker` i `podman`, `uv`, `cargo`, `rustup`, `npm`. Sweep pomija kroki dla programów, których nie ma.

## Instalacja

Pakiet z repozytorium COPR dla Fedory 44, 45 i Rawhide:

```
sudo dnf copr enable m-wilkowski/cyrber-sweep
sudo dnf install cyrber-sweep
```

Pakiet instaluje kod do `/usr/lib/cyrber-sweep` z właścicielem root i polecenie `/usr/bin/sweep`, a kolejne wersje przychodzą razem z aktualizacjami systemu.

Z repozytorium git:

```
git clone https://github.com/m-wilkowski/cyrber-sweep.git
cd cyrber-sweep
sudo ./install.sh
```

Instalator kopiuje kod do `/usr/local/lib/cyrber-sweep` z właścicielem root i zakłada polecenie `/usr/local/bin/sweep`. Wybierz jedną z dwóch dróg, bo `/usr/local/bin` stoi w `PATH` przed `/usr/bin` i zasłania `sweep` z pakietu. Jeśli w `PATH` wcześniej stoi inny `sweep` (np. w `~/.local/bin`), usuń go.

## Użycie

Pełny przebieg uruchamiasz ze swojego konta, a sudo zapyta o hasło raz na cały przebieg:

```
sweep
```

| Opcja | Działanie |
|---|---|
| `-y`, `--tak`, `--yes` | dnf i fwupdmgr nie pytają o potwierdzenie |
| `--wszystko`, `--all` | aktualizuje narzędzia także wtedy, gdy były sprawdzane w ciągu doby |
| `--offline` | pakiety dnf instaluje restart (`sudo dnf offline reboot`), a nie działająca sesja |
| `--plan`, `--dry-run` | co zaktualizowałyby kroki 1 i 2: pakiety dnf (tabela z `dnf upgrade --assumeno`), flatpaki, wtyczki, firmware i narzędzia (uv, Rust, npm, cargo, pip, binarki z GitHuba) oraz co i ile miejsca zwolniłoby sprzątanie (pakiety z `dnf autoremove --assumeno`, pliki, kwarantanna), bez zmian w systemie |
| `--stan`, `--status` | tylko kroki 4-6, bez zmian w systemie |
| `--siec`, `--network` | tylko diagnostyka sieci, bez sudo |
| `--bez-predkosci`, `--no-speed` | bez testu prędkości (ok. 70 MB ruchu) |
| `--pomin=KROKI`, `--skip=` | pomija kroki 1-3 podane po przecinku: `system`, `narzedzia`, `sprzatanie` |
| `--timer` | `--stan --bez-predkosci` dla codziennego timera, który nie startuje na baterii poniżej `BATERIA_MIN` |
| `--kwarantanna`, `--quarantine` | lista tego, co higiena odłożyła, z datą usunięcia |
| `--przywroc`, `--restore ~/ŚCIEŻKA` | przywraca pozycję z kwarantanny na miejsce |
| `--config` | wypisuje wartości konfiguracji, których użyje przebieg |
| `-h`, `--help` | opis opcji w języku interfejsu |

Polskie i angielskie nazwy opcji działają w obu językach interfejsu.

Jako root Sweep wykonuje tylko `--stan` (np. `pkexec sweep --stan`), a pełnego przebiegu i `--przywroc` odmawia, bo krok 2 uruchamia programy z katalogu domowego. Odmawia też pracy, gdy jego kod albo któryś katalog nad nim może zmienić ktoś inny niż root.

Codzienny przegląd stanu włączasz poleceniem `sudo systemctl enable --now cyrber-sweep@$(id -u).timer`. Systemowy timer uruchamia jako root `sweep --timer` o 9:30, a gdy komputer był wtedy wyłączony, zaraz po jego włączeniu. Przebieg robi kroki 4-6 bez testu prędkości, log zapisuje do Twojego katalogu logów, a dymek pokazuje tylko wtedy, gdy znajdzie sprawy. Aktualizacje i sprzątanie zostają ręczne.

## Kroki przebiegu

1. **System:** migawka pre (gdy jest snapper), `dnf upgrade` (z kontrolą świeżości metadanych), aktualizacje flatpaków, programy spoza repozytoriów obsługiwane przez wtyczki i firmware przez `fwupdmgr`. Przy baterii poniżej progu i bez zasilacza Sweep pomija kroki 1 i 3.
2. **Narzędzia** (raz na dobę): narzędzia z wtyczek, `bun`, `uv` z narzędziami i Pythonami, `rustup`, globalne pakiety npm, `cargo install`, pakiety `pip --user` i samodzielne binarki z wydań na GitHubie po sprawdzeniu sumy SHA-256.
3. **Sprzątanie:** `dnf autoremove`, nieużywane runtime'y flatpak, dziennik systemowy i zrzuty awarii starsze niż 2 tygodnie, pamięć podręczna uv, npm, pip i cargo, stare wersje programów, wolumeny Dockera po testach, worktree gita po scalonych PR/MR, a na końcu higiena: pozostałości po odinstalowanych programach i pamięć podręczna nieruszana od 90 dni idą do kwarantanny.
4. **Kontrola:** SELinux, zapora, migawki, kopia restic, stan dysków (SMART, btrfs, scrub), usługi z błędem, awarie programów, zależności (pip, npm, binarki), sieć oraz aktualizacje do zrobienia ręcznie, np. nowe wydanie Fedory.
5. **Nieużywane i pozostałości:** aplikacje bez użycia, dane po flatpakach, pakiety spoza repozytoriów, programy w `~`, których nic nie aktualizuje, osierocone katalogi, stare kopie plików konfiguracji, obrazy Podmana bez kontenera, worktree i inne. Krok tylko raportuje.
6. **Propozycje:** zmiany warte rozważenia, każda z dowodem z tej maszyny. Krok tylko raportuje.

Podsumowanie na końcu zbiera uwagi i błędy z wszystkich kroków, a pełny przebieg ląduje w logu.

## Konfiguracja

Plik `~/.config/cyrber-sweep/config` zawiera wiersze `KLUCZ=wartość`, a `#` zaczyna komentarz. Sweep czyta go jako dane, bez wykonywania kodu. `~` na początku ścieżki oznacza katalog domowy, a elementy list rozdzielają spacje. Bez pliku obowiązują wartości domyślne, a `sweep --config` pokazuje wartości użyte w przebiegu.

| Klucz | Domyślnie | Znaczenie |
|---|---|---|
| `JEZYK` | z locale | język interfejsu: `pl` albo `en` |
| `KATALOGI_PROJEKTOW` | `~` | katalogi z repozytoriami (`KATALOG/*/.git`), których worktree sprawdza krok 3 |
| `WYJATKI_HIGIENY` | `ms-playwright` | wzorce nazw w `~/.cache`, których higiena nie rusza |
| `NPM_PREFIX` | `~/.npm-global` | prefiks globalnych pakietów npm |
| `HIGIENA_DNI` | `90` | po ilu dniach bez zmian pozostałości idą do kwarantanny |
| `BATERIA_MIN` | `30` | próg baterii w procentach dla kroków 1 i 3 |
| `SCRUB_DNI` | `35` | wiek wyniku `btrfs scrub`, po którym krok 4 zgłasza uwagę |
| `POMIJANE_SPOZA_REPO` | puste | pakiety RPM spoza repozytoriów, których krok 5 nie zgłasza |
| `POMIJANE_OBRAZY` | puste | obrazy Podmana (`REPOZYTORIUM:TAG`), których krok 5 nie zgłasza |
| `POMIJANE_NPM` | puste | globalne pakiety npm, których krok 2 nie aktualizuje |
| `STRONY` | puste | adresy `https://`, dla których krok 4 sprawdza kod HTTP i termin certyfikatu TLS (uwaga poniżej 21 dni) |
| `BINARKA_GITHUB` | sześć narzędzi bezpieczeństwa | `POLECENIE WŁAŚCICIEL/REPO WZORZEC`, wiersz można powtarzać |

Przykład:

```
KATALOGI_PROJEKTOW=~ ~/projekty
WYJATKI_HIGIENY=ms-playwright moj-projekt
STRONY=https://example.com https://example.org/health
BINARKA_GITHUB=scc boyter/scc ^scc_Linux_x86_64\.tar\.gz$
```

## Wtyczki

Programy, których nie aktualizuje dnf ani żaden z kroków, obsługują wtyczki w `~/.config/cyrber-sweep/wtyczki.d/*.sh`. Wtyczka ustawia `NAZWA` i co najmniej jedno z poniższych:

- `wtyczka_wersje` wypisuje „ZAINSTALOWANA NAJNOWSZA”; krok 1 instaluje nowszą wersję przez `wtyczka_aktualizuj`, a krok 4 przy `--stan` ją zgłasza,
- `wtyczka_narzedzia` działa w kroku 2,
- `wtyczka_sprzatanie` działa w kroku 3,
- `ZNANE_PLIKI` to wzorce plików w `~/.local/bin`, `~/bin` i `~/.cargo/bin`, których krok 5 nie zgłasza.

Przykład z opisem wszystkich pól i funkcji pomocniczych leży w [`wtyczki/przyklad.sh`](wtyczki/przyklad.sh). Wtyczki to kod uruchamiany z Twoimi uprawnieniami, więc instaluj tylko takie, które rozumiesz. Root ich nie wczytuje, dlatego `pkexec sweep --stan` nie pokazuje programów z wtyczek.

## Język

Sweep wybiera język w tej kolejności: zmienna `JEZYK` w otoczeniu (`JEZYK=pl sweep`), klucz `JEZYK` w pliku konfiguracji, a potem locale (`LC_ALL`, `LC_MESSAGES`, `LANG`). Polskie locale daje polski interfejs, każde inne angielski. Po polsku liczby mają przecinek dziesiętny, a daty zapis `29.11.2026`; po angielsku kropkę i daty ISO (`2026-11-29`). Log przebiegu idzie w języku interfejsu.

Tekst źródłowy stoi w kodzie po angielsku, a tłumaczenie w `komunikaty/JĘZYK.po`; `install.sh` kompiluje każdy plik `.po` do `/usr/local/share/locale`. Kolejny język dodajesz jako nowy plik `.po` bez zmian w kodzie, a `testy/tlumaczenia.sh` pokazuje polecenie `xgettext`, które wyciąga teksty z kodu.

## Pliki

- `~/.local/state/cyrber-sweep/`: logi przebiegów (30 dni, co najmniej 20 ostatnich), historia sieci `siec.csv` i użycia aplikacji `uzycie.tsv`.
- `~/.local/share/cyrber-sweep/kwarantanna/`: pozycje odłożone przez higienę; po 30 dniach kolejny przebieg usuwa je na dobre.
- `~/.config/cyrber-sweep/`: konfiguracja i wtyczki.

## Aktualizacja i odinstalowanie

Pakiet z COPR aktualizuje `sudo dnf upgrade` albo krok 1 samego Sweepa, a odinstalowuje `sudo dnf remove cyrber-sweep`.

Instalację z gita aktualizujesz tak samo jak pierwszą: `git pull` w katalogu repozytorium, a potem `sudo ./install.sh`. Odinstalowanie:

```
sudo rm -r /usr/local/lib/cyrber-sweep /usr/local/bin/sweep /usr/local/share/locale/*/LC_MESSAGES/cyrber-sweep.mo
```

Dane w katalogu domowym usuwasz osobno, gdy nie są już potrzebne: `~/.config/cyrber-sweep`, `~/.local/state/cyrber-sweep` i `~/.local/share/cyrber-sweep`. Zanim usuniesz ten ostatni, przejrzyj `sweep --kwarantanna`, bo kwarantanna trzyma pliki przeniesione z `~`.

## Testy

```
bash testy/wszystkie.sh
```

Testy działają na atrapach poleceń systemowych, bez sudo i bez zmian w systemie.

## Licencja

[Apache-2.0](LICENSE)
