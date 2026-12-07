#!/bin/bash
# install.sh kładzie kod roota poza zasięgiem użytkownika, a sweep pod rootem odmawia pracy z kodem,
# który ktoś poza rootem może podmienić. Roota udaje `unshare -r` albo atrapa `id`, a właściciela
# i uprawnienia plików atrapa `stat`.
L=$(cd "$(dirname "$0")/.." && pwd); S=$(mktemp -d -t sweep-test.XXXXXX); trap 'rm -rf "$S"' EXIT; wynik=0
. "$L/testy/jezyk.sh"
# Konfiguracja i wtyczki z prawdziwego ~ nie mogą trafić do testów.
export XDG_CONFIG_HOME="$S/config"
ok() { echo "OK   $1"; }; zle() { echo "FAIL $1"; wynik=1; }

mkdir "$S/atrapy" "$S/dom" "$S/kod"
printf '#!/bin/bash\n[ "$1" = -u ] && echo 0 || exec /usr/bin/id "$@"\n' >"$S/atrapy/id"
# stat -c '%%u %%a' ŚCIEŻKA: wszystko należy do roota, a ścieżka z $ZAPISYWALNY ma 0666.
printf '#!/bin/bash\nfor p in "${@:3}"; do [ "$p" = "${ZAPISYWALNY:-}" ] && echo "0 666" || echo "0 755"; done\n' >"$S/atrapy/stat"
chmod +x "$S/atrapy/"*
cp "$L"/sweep "$L"/*.sh "$L"/sweep-logo.txt "$S/kod/"
jako_root() { env -u XDG_STATE_HOME -u PKEXEC_UID HOME="$S/dom" PATH="$S/atrapy:$PATH" "$@" bash "$S/kod/sweep" --kwarantanna 2>&1 </dev/null; }

# I1. install.sh: kod roota 0644, sweep i katalog 0755, polecenie jako dowiązanie, bez samego instalatora.
P="$S/prefix"; mkdir -p "$P/lib/cyrber-sweep"; touch "$P/lib/cyrber-sweep/cyrber-logo.txt"  # po wersji z wilkiem
bledy_instalacji=$(unshare -r env PREFIX="$P" bash "$L/install.sh" 2>&1 >/dev/null)
lib="$P/lib/cyrber-sweep"
[ "$(stat -c %a "$lib")" = 755 ] && [ "$(stat -c %a "$lib/sweep")" = 755 ] && [ "$(stat -c %a "$lib/wspolne.sh")" = 644 ] &&
    [ -f "$lib/sweep-logo.txt" ] && [ ! -e "$lib/cyrber-logo.txt" ] && [ ! -e "$lib/install.sh" ] && [ "$(readlink "$P/bin/sweep")" = "$lib/sweep" ] &&
    ok "I1 install.sh: pliki, uprawnienia i dowiązanie" || zle "I1 install.sh: $(ls -lR "$P" 2>&1 | head -20)"
unshare -r bash -c '[ "$(stat -c %u "$1/wspolne.sh")" = 0 ]' _ "$lib" && ok "I1b właściciel root" || zle "I1b właściciel inny niż root"
# I1f. Ikona i skrót w menu w $PREFIX/share, gdzie szuka ich GNOME.
[ -f "$P/share/icons/hicolor/scalable/apps/cyrber-sweep.svg" ] && grep -q '^Icon=cyrber-sweep$' "$P/share/applications/cyrber-sweep.desktop" 2>/dev/null &&
    ok "I1f ikona i skrót w menu" || zle "I1f brak ikony albo skrótu: $(ls -R "$P/share" 2>&1 | head)"
# I1d. Instalacja bez ostrzeżeń na stderr (msgfmt --check wymagał pól nagłówka bez znaczenia dla tłumaczeń).
[ -z "$bledy_instalacji" ] && ok "I1d instalacja bez ostrzeżeń" || zle "I1d: $bledy_instalacji"
# I1c. Tłumaczenia w $PREFIX/share/locale, gdzie zainstalowany sweep szuka ich bez TEXTDOMAINDIR.
out=$(env -u TEXTDOMAINDIR JEZYK=pl bash -c '. "$1/wspolne.sh"; echo "$ZN_UWAGA"' _ "$lib" 2>&1)
[ -f "$P/share/locale/pl/LC_MESSAGES/cyrber-sweep.mo" ] && [ "$out" = "UWAGA:" ] &&
    ok "I1c tłumaczenia zainstalowane i znalezione" || zle "I1c: $out"

# I1e. Budowa pakietu: zwykły użytkownik instaluje do DESTDIR z PREFIX=/usr, pliki dostają te same
#      uprawnienia co w I1, a dowiązanie wskazuje ścieżkę docelową bez DESTDIR.
D="$S/destdir"
bledy_pakietu=$(env PREFIX=/usr DESTDIR="$D" bash "$L/install.sh" 2>&1 >/dev/null); kod=$?
lib="$D/usr/lib/cyrber-sweep"
[ $kod -eq 0 ] && [ -z "$bledy_pakietu" ] && [ "$(stat -c %a "$lib")" = 755 ] && [ "$(stat -c %a "$lib/sweep")" = 755 ] &&
    [ "$(stat -c %a "$lib/wspolne.sh")" = 644 ] && [ ! -e "$lib/install.sh" ] &&
    [ "$(readlink "$D/usr/bin/sweep")" = /usr/lib/cyrber-sweep/sweep ] &&
    [ -f "$D/usr/share/locale/pl/LC_MESSAGES/cyrber-sweep.mo" ] &&
    ok "I1e install.sh z DESTDIR bez roota" || zle "I1e ($kod): $bledy_pakietu $(ls -lR "$D" 2>&1 | head -20)"

# I2. Kod w katalogu użytkownika (prawdziwy stat): root odmawia, zanim wczyta moduły.
mkdir "$S/tylko-id"; cp "$S/atrapy/id" "$S/tylko-id/"
out=$(env -u XDG_STATE_HOME -u PKEXEC_UID HOME="$S/dom" PATH="$S/tylko-id:$PATH" bash "$S/kod/sweep" --kwarantanna 2>&1 </dev/null); kod=$?
[ $kod -ne 0 ] && grep -q "refuses" <<<"$out" && [ ! -d "$S/dom/.local/state" ] &&
    ok "I2 odmowa z katalogu użytkownika" || zle "I2 brak odmowy ($kod): $out"

# I3. Wszystko należy do roota i nikt inny nie pisze: sweep pracuje.
out=$(jako_root); kod=$?
[ $kod -eq 0 ] && grep -q "Kwarantanna jest pusta" <<<"$out" && ok "I3 praca z katalogu roota" || zle "I3 ($kod): $out"

# I4. Jeden moduł zapisywalny przez innych: odmowa z nazwą modułu.
out=$(jako_root ZAPISYWALNY="$S/kod/siec.sh"); kod=$?
[ $kod -ne 0 ] && grep -q "siec.sh" <<<"$out" && ! grep -q "Kwarantanna" <<<"$out" &&
    ok "I4 odmowa przy zapisywalnym module" || zle "I4 brak odmowy ($kod): $out"

# I5. Zapisywalny katalog nad modułami: odmowa.
out=$(jako_root ZAPISYWALNY="$S"); kod=$?
[ $kod -ne 0 ] && grep -q "refuses" <<<"$out" && ok "I5 odmowa przy zapisywalnym katalogu nadrzędnym" || zle "I5 brak odmowy ($kod): $out"

# I6. Pełny przebieg jako root: odmowa, zanim cokolwiek wywoła sudo (krok 2 uruchamia npm i inne
#     narzędzia z katalogu domowego). Atrapa sudo zapisuje każde wywołanie i odmawia, więc bez
#     poprawki sweep staje na „brak terminala”, a nie wchodzi w kroki.
printf '#!/bin/bash\necho "$*" >>"%s/sudo.log"; exit 1\n' "$S" >"$S/atrapy/sudo"; chmod +x "$S/atrapy/sudo"
out=$(env -u XDG_STATE_HOME -u PKEXEC_UID HOME="$S/dom" PATH="$S/atrapy:$PATH" bash "$S/kod/sweep" 2>&1 </dev/null); kod=$?
[ $kod -ne 0 ] && grep -q -- "--stan" <<<"$out" && [ ! -e "$S/sudo.log" ] &&
    ok "I6 pełny przebieg jako root odrzucony" || zle "I6 ($kod, sudo: $(cat "$S/sudo.log" 2>/dev/null)): $out"

# I7. --przywroc jako root: odmowa, plik zostaje w kwarantannie (root przenosiłby go w ~ swoimi prawami).
K="$S/dom/.local/share/cyrber-sweep/kwarantanna"; mkdir -p "$K/2026-11-01"; echo dane >"$K/2026-11-01/plik"
printf '2026-11-01\tplik\t5\ttest\n' >"$K/spis.tsv"
out=$(env -u XDG_STATE_HOME -u PKEXEC_UID HOME="$S/dom" PATH="$S/atrapy:$PATH" bash "$S/kod/sweep" --przywroc "$S/dom/plik" 2>&1 </dev/null); kod=$?
[ $kod -ne 0 ] && grep -q "ze swojego konta" <<<"$out" && [ -f "$K/2026-11-01/plik" ] && [ ! -e "$S/dom/plik" ] &&
    ok "I7 --przywroc jako root odrzucone" || zle "I7 ($kod): $out"

# I8. Pod pkexec HOME to /root: logi, konfiguracja (z językiem) i kwarantanna należą do właściciela
#     z PKEXEC_UID. Atrapy: getent podaje katalog właściciela, runuser uruchamia polecenie bez zmiany konta.
mkdir -p "$S/pkexec/atrapy" "$S/pkexec/root" "$S/pkexec/dom/.config/cyrber-sweep"
cp "$S/atrapy/id" "$S/atrapy/stat" "$S/pkexec/atrapy/"
printf '#!/bin/bash\necho "wlasciciel:x:$2:$2::%s:/bin/bash"\n' "$S/pkexec/dom" >"$S/pkexec/atrapy/getent"
printf '#!/bin/bash\nshift 3; exec "$@"\n' >"$S/pkexec/atrapy/runuser"
chmod +x "$S/pkexec/atrapy/"*; chmod 555 "$S/pkexec/root"
echo JEZYK=pl >"$S/pkexec/dom/.config/cyrber-sweep/config"
out=$(env -u XDG_STATE_HOME -u XDG_CONFIG_HOME -u JEZYK -u LC_ALL -u LC_MESSAGES LANG=en_US.UTF-8 HOME="$S/pkexec/root" PKEXEC_UID="$(/usr/bin/id -u)" PATH="$S/pkexec/atrapy:$PATH" \
    bash "$S/kod/sweep" --quarantine 2>&1 </dev/null); kod=$?
[ $kod -eq 0 ] && grep -q "Kwarantanna jest pusta" <<<"$out" && [ -d "$S/pkexec/dom/.local/state/cyrber-sweep" ] &&
    ok "I8 pkexec: katalogi i język właściciela" || zle "I8 ($kod): $out"
chmod 755 "$S/pkexec/root"

# I9. Pod pkexec stare logi kasuje właściciel, nie root: katalog logów należy do użytkownika i może
#     być dowiązaniem do katalogu systemu. sweep pod pkexec ustawia systemowy PATH, więc atrapy roota
#     to tu funkcje basha, które dziedziczy.
for i in $(seq 1 25); do touch -d '40 days ago' "$S/pkexec/dom/.local/state/cyrber-sweep/2026-01-$i.log"; done
: >"$S/pkexec/runuser.log"; chmod 555 "$S/pkexec/root"
(
    id() { if [ "$1" = -u ] && [ $# -eq 1 ]; then echo 0; else /usr/bin/id "$@"; fi; }
    stat() { local p; for p in "${@:3}"; do echo "0 755"; done; }
    getent() { echo "wlasciciel:x:$2:$2::$S/pkexec/dom:/bin/bash"; }
    runuser() { shift 3; echo "$*" >>"$S/pkexec/runuser.log"; "$@"; }
    export -f id stat getent runuser; export S
    env -u XDG_STATE_HOME -u XDG_CONFIG_HOME HOME="$S/pkexec/root" PKEXEC_UID="$(/usr/bin/id -u)" \
        bash "$S/kod/sweep" --quarantine >/dev/null 2>&1 </dev/null
)
chmod 755 "$S/pkexec/root"
[ "$(ls "$S/pkexec/dom/.local/state/cyrber-sweep"/*.log | wc -l)" -lt 25 ] && grep -q 'xargs.*find.*-delete' "$S/pkexec/runuser.log" &&
    ok "I9 pkexec: stare logi kasuje właściciel" || zle "I9: $(cat "$S/pkexec/runuser.log")"

# I10. Pod pkexec root nie otwiera blokady w ~ (dowiązanie podmienione po sprawdzeniu dałoby mu
#      deskryptor dowolnego pliku), tylko plik roota, a programy uruchamiane jako właściciel nie
#      dziedziczą deskryptora blokady.
mkdir -p "$S/blokada/dom" "$S/blokada/run"; touch "$S/blokada/run/sweep.lock"
out=$(
    id() { if [ "$1" = -u ] && [ $# -eq 1 ]; then echo 0; else /usr/bin/id "$@"; fi; }
    runuser() { shift 3; "$@"; }
    export PKEXEC_UID; PKEXEC_UID=$(/usr/bin/id -u)
    . "$S/kod/wspolne.sh"; PLIK_BLOKADY_ROOTA=$S/blokada/run/sweep.lock
    zablokuj "$S/blokada/dom" && readlink "/proc/$BASHPID/fd/9"
    jako_wlasciciel bash -c '[ -e /proc/self/fd/9 ] && echo "fd 9 w procesie właściciela"'
)
[ "$out" = "$S/blokada/run/sweep.lock" ] && [ ! -e "$S/blokada/dom/.blokada" ] &&
    ok "I10 pkexec: blokada roota poza ~, bez deskryptora u właściciela" || zle "I10: $out"

# I11. pkexec startuje w /root, do którego właściciel nie ma dostępu: polecenia uruchamiane jako
#      właściciel (find przy rotacji logów i w higienie) nie mogą sypać „Failed to restore initial
#      working directory”. Katalog startowy bez praw udaje /root.
for i in $(seq 1 25); do touch -d '40 days ago' "$S/pkexec/dom/.local/state/cyrber-sweep/2026-02-$i.log"; done
mkdir -p "$S/pkexec/start"
out=$(
    id() { if [ "$1" = -u ] && [ $# -eq 1 ]; then echo 0; else /usr/bin/id "$@"; fi; }
    stat() { local p; for p in "${@:3}"; do echo "0 755"; done; }
    getent() { echo "wlasciciel:x:$2:$2::$S/pkexec/dom:/bin/bash"; }
    runuser() { shift 3; "$@"; }
    export -f id stat getent runuser; export S
    cd "$S/pkexec/start" && chmod 000 "$S/pkexec/start"
    env -u XDG_STATE_HOME -u XDG_CONFIG_HOME HOME=/root PKEXEC_UID="$(/usr/bin/id -u)" bash "$S/kod/sweep" --quarantine 2>&1 </dev/null
)
chmod 755 "$S/pkexec/start"
! grep -q 'Failed to restore' <<<"$out" && grep -q 'Kwarantanna jest pusta' <<<"$out" &&
    ok "I11 pkexec: polecenia właściciela bez błędów katalogu startowego" || zle "I11: $(head -3 <<<"$out")"

exit $wynik
