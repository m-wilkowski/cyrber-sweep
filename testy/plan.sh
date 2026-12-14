#!/bin/bash
# sweep --plan (--dry-run): pokazuje, co zrobiłyby kroki 1-3, i niczego nie zmienia. Atrapy sudo,
# dnf, flatpak, fwupdmgr, snapper, curl, journalctl, rpmkeys, docker i narzędzi z kroku 2 zapisują
# każde wywołanie, a test sprawdza, że żadne nie zmienia systemu, wtyczka nic nie aktualizuje ani nie
# sprząta, a pliki w katalogu domowym zostają tam, gdzie były.
L=$(cd "$(dirname "$0")/.." && pwd); S=$(mktemp -d -t sweep-test.XXXXXX); trap 'rm -rf "$S"' EXIT; wynik=0
. "$L/testy/jezyk.sh"
export XDG_CONFIG_HOME="$S/config"
ok() { echo "OK   $1"; }; zle() { echo "FAIL $1"; wynik=1; }

A="$S/atrapy"; W="$S/wywolania.log"; mkdir -p "$A"
atrapa() { printf '#!/bin/bash\necho "%s $*" >>"%s"\n%s\n' "$1" "$W" "$2" >"$A/$1"; chmod +x "$A/$1"; }
atrapa sudo 'case $1 in -n|-v) exit 0 ;; esac; exec "$@"'
atrapa dnf 'case "$*" in
    *--assumeno*) printf "Upgrading:\n kernel x86_64 7.3.9 updates 100 MiB\nOperation aborted by the user.\n"; exit 1 ;;
    *check-upgrade*) printf "kernel.x86_64 7.3.9 updates\nglibc.x86_64 2.43-2 updates\n"; exit 100 ;;
esac'
atrapa flatpak '[ "$1" = remote-ls ] && echo org.example.App; exit 0'
atrapa fwupdmgr '[ "$1" = get-updates ] && { case "$*" in
    *--json*) echo "{\"Devices\": [{\"Name\": \"Laptop BIOS\", \"Version\": \"1.0\", \"Releases\": [{\"Version\": \"2.0\"}]}]}" ;;
    *) printf "Devices with no available firmware updates:\n • Integrated Camera\nLaptop BIOS: 1.0 → 2.0\n" ;; esac; exit 0; }'
atrapa snapper ''
# GitHub podaje nowszy gitleaks; inne adresy (metalink Fedory) nie odpowiadają.
atrapa curl 'case "$*" in *gitleaks/gitleaks/releases/latest*)
    echo "{\"tag_name\": \"v8.1.0\", \"assets\": [{\"name\": \"gitleaks_8.1.0_linux_x64.tar.gz\",
        \"browser_download_url\": \"https://example.org/g.tar.gz\", \"digest\": \"sha256:00\"}]}" ;;
    *) exit 1 ;; esac'
atrapa uv 'case "$*" in
    "self update --dry-run") echo "Would update uv from v0.1.0 to v0.2.0" ;;
    "tool list --outdated") printf "ruff v0.1.0 [latest: 0.2.0]\n- ruff\n" ;;
esac'
atrapa rustup '[ "$1" = check ] && echo "stable-x86_64-unknown-linux-gnu - Update available : 1.99.0 (a 2026-10-01) -> 1.100.0 (b 2026-11-25)"'
atrapa npm '[ "$1" = outdated ] && echo "{\"eslint\": {\"current\": \"8.0.0\", \"latest\": \"9.0.0\"}}"'
for p in cargo pip pip3 bun journalctl rpmkeys docker cargo-cache; do atrapa "$p" ''; done
mkdir -p "$S/dom/.npm-global/lib/node_modules/eslint" "$S/dom/.local/bin"
printf '#!/bin/sh\necho "gitleaks version 8.0.0"\n' >"$S/dom/.local/bin/gitleaks"; chmod +x "$S/dom/.local/bin/gitleaks"
export PATH="$A:$PATH"

mkdir -p "$XDG_CONFIG_HOME/cyrber-sweep/wtyczki.d" "$S/dom/.cache/stare" "$XDG_CACHE_HOME/pip"
cat >"$XDG_CONFIG_HOME/cyrber-sweep/wtyczki.d/prog.sh" <<EOF
NAZWA=prog
wtyczka_wersje() { echo "1.0 2.0"; }
wtyczka_aktualizuj() { touch "$S/wtyczka-zaktualizowala"; }
wtyczka_narzedzia() { touch "$S/wtyczka-narzedzia"; }
wtyczka_sprzatanie() { touch "$S/wtyczka-sprzatanie"; }
EOF
# Krok 3 usunąłby albo przeniósł do kwarantanny: stary wpis npx, plik cache pip, sierotę po programie,
# kopię .bak, martwy link i dwie najstarsze z siedmiu kopii sweep.
mkdir -p "$S/dom/.npm/_npx/stary" "$S/dom/.cache/pip" "$S/dom/.zapomniany-program" "$S/dom/.config/prog" \
    "$S/dom/.local/share/cyrber-sweep/kopie"
head -c 3000 /dev/zero >"$S/dom/.zapomniany-program/dane"; head -c 2000 /dev/zero >"$S/dom/.cache/pip/stary.whl"
echo x >"$S/dom/.config/prog/ustawienia.bak"; ln -s "$S/brak" "$S/dom/.local/bin/martwy"
mkdir -p "$S/dom/.local/share/cyrber-sweep/kwarantanna/2026-01-01"; echo x >"$S/dom/.local/share/cyrber-sweep/kwarantanna/2026-01-01/plik"
for i in 1 2 3 4 5 6 7; do touch -d "$i days ago" "$S/dom/.local/share/cyrber-sweep/kopie/moduly-$i.tgz"; done
touch -d '200 days ago' "$S/dom/.cache/stare" "$XDG_CACHE_HOME/pip" "$S/dom/.npm/_npx/stary" "$S/dom/.cache/pip/stary.whl" \
    "$S/dom/.zapomniany-program/dane" "$S/dom/.zapomniany-program" "$S/dom/.config/prog/ustawienia.bak"
cache() { find "$S/dom" "$XDG_CACHE_HOME" -path "$S/dom/.local/state" -prune -o -printf '%p %s %T@ %l\n' | sort; }
przed=$(cache)
mkdir -p "$XDG_STATE_HOME/cyrber-sweep"; touch -d '2 hours ago' "$XDG_STATE_HOME/cyrber-sweep/narzedzia.ostatnio"
znacznik=$(stat -c %Y "$XDG_STATE_HOME/cyrber-sweep/narzedzia.ostatnio"); printf 'Restart\tnowe jądro\tsystemctl reboot\n' >"$XDG_STATE_HOME/cyrber-sweep/uwagi.tsv"

for opcja in --plan --dry-run; do
    : >"$W"
    out=$(HOME="$S/dom" bash "$L/sweep" "$opcja" 2>&1 </dev/null)
    # P1. Żadne wywołanie nie zmienia systemu: bez migawki, instalacji, aktualizacji i pobierania.
    zmiany=$(grep -E '^snapper .*create|^dnf (.* )?(upgrade|install|remove|autoremove|distro-sync|offline)( |$)|^flatpak (update|install|uninstall)|^fwupdmgr (update|install|upgrade)|^npm (install|update|i) |^cargo install [^-]|^cargo install --locked|^uv (self update|tool upgrade|tool install|python upgrade|python install)|^rustup (update|self|toolchain (install|uninstall))|^pip3? |^bun |^curl .* -o ' "$W" |
        grep -v -- '--assumeno\|--dry-run')
    zmiany=$(printf '%s\n' "$zmiany" "$(grep -E '^journalctl .*vacuum|^rpmkeys --delete|^docker (volume rm|builder prune)|^cargo-cache ' "$W")" | grep .)
    grep -q -- '--assumeno' "$W" && [ -z "$zmiany" ] && [ ! -e "$S/wtyczka-zaktualizowala" ] && [ ! -e "$S/wtyczka-narzedzia" ] &&
        [ ! -e "$S/wtyczka-sprzatanie" ] &&
        [ "$(cache)" = "$przed" ] && [ "$(stat -c %Y "$XDG_STATE_HOME/cyrber-sweep/narzedzia.ostatnio")" = "$znacznik" ] &&
        ok "P1 $opcja bez zmian w systemie" || zle "P1 $opcja: $zmiany $(ls "$S"/wtyczka-* 2>/dev/null)"
    # P2. Plan pokazuje pakiety dnf, flatpaki, firmware i wtyczkę z nowszą wersją; z fwupd tylko
    #     urządzenia z aktualizacją, bez listy pozostałych.
    grep -q 'dnf .*upgrade .*--assumeno' "$W" && grep -q 'kernel x86_64 7.3.9' <<<"$out" && grep -q 'org.example.App' <<<"$out" &&
        grep -q '↑ Laptop BIOS *1.0 → 2.0' <<<"$out" && ! grep -q 'Integrated Camera' <<<"$out" && grep -q 'prog.*1.0 → 2.0' <<<"$out" && grep -q '2 pakiety' <<<"$out" &&
        ok "P2 $opcja plan kroku 1" || zle "P2 $opcja: $out"
    # P5. Plan kroku 2 (także zaraz po sprawdzeniu narzędzi przez pełny przebieg): nowsze wersje uv, narzędzi uv tool, Rusta, pakietów npm i binarek z GitHuba,
    #     a narzędzia bez próby na sucho (uv python, wtyczka) jako niesprawdzone.
    grep -q 'uv .*0.1.0 → 0.2.0' <<<"$out" && grep -q 'ruff .*0.1.0 → 0.2.0' <<<"$out" && grep -q 'rust .*1.99.0 → 1.100.0' <<<"$out" &&
        grep -q 'npm .*eslint@9.0.0' <<<"$out" && grep -q 'gitleaks .*8.0.0 → 8.1.0' <<<"$out" &&
        grep -q 'poza planem: .*uv python' <<<"$out" && grep -q 'poza planem: .*prog' <<<"$out" && ! grep -q 'Jeszcze poza planem' <<<"$(sed -n '/━━ Narzędzia/,/━━ Sprzątanie/p' <<<"$out")" &&
        ok "P5 $opcja plan kroku 2" || zle "P5 $opcja: $(sed -n '/━━ Narzędzia/,/━━ Sprzątanie/p' <<<"$out")"
    # P6. Plan kroku 3: dnf autoremove na sucho, lista tego, co zniknęłoby albo poszło do kwarantanny,
    #     rozmiar do zwolnienia i to, czego nie da się sprawdzić na sucho.
    krok3=$(sed -n '/━━ Sprzątanie/,/━━ Podsumowanie/p' <<<"$out")
    grep -q 'dnf autoremove .*--assumeno' "$W" && grep -q '✕ npx stary' <<<"$krok3" && grep -A3 -- '-- cache npx i pip' <<<"$krok3" | grep -qE 'cache pip +[0-9]+ kB · 1 plik nieużywany ' &&
        grep -q '↷ ~/.zapomniany-program' <<<"$krok3" && grep -q '↷ ~/.config/prog/ustawienia.bak' <<<"$krok3" &&
        grep -q '↷ ~/.cache/stare' <<<"$krok3" && grep -q '✕ ~/.local/bin/martwy' <<<"$krok3" && grep -q 'kopie sweep.*2 najstarsze' <<<"$krok3" &&
        grep -q 'poza planem: .*flatpak uninstall --unused.*prog' <<<"$krok3" && ! grep -q 'Jeszcze poza planem' <<<"$krok3" &&
        grep -q 'Sprzątanie .*do zwolnienia' <<<"$out" &&
        ok "P6 $opcja plan kroku 3" || zle "P6 $opcja: $krok3 $(grep Sprzątanie <<<"$out")"
    # P7. Plan mówi o tym, co zrobiłby: nagłówki nazywają polecenia na sucho, legenda objaśnia znaki,
    #     każda aktualizacja i usunięcie to pozycja ze znakiem, a żaden wiersz nie twierdzi, że coś
    #     usunął albo odłożył do kwarantanny.
    grep -q -- '-- dnf upgrade --assumeno' <<<"$out" && grep -q -- '-- flatpak remote-ls --updates' <<<"$out" &&
        grep -q -- '-- fwupdmgr get-updates' <<<"$out" && grep -q -- '-- dnf autoremove --assumeno' <<<"$out" &&
        grep -q '↑ zaktualizowałby, ✕ usunąłby, ↷ przeniósłby do kwarantanny' <<<"$out" && grep -q '↑ org.example.App ' <<<"$out" &&
        grep -q '✕ kwarantanna .*zniknąłby na dobre' <<<"$out" && grep -q 'Higiena .*trafiłyby do kwarantanny' <<<"$out" &&
        ! grep -qiE 'usunięt|usunięto|sweep --kwarantanna|aktualizuję' <<<"$out" &&
        ok "P7 $opcja plan mówi o tym, co zrobiłby" || zle "P7 $opcja: $(grep -E -- '^-- |↑ |Higiena|kwarantann|usunięt' <<<"$out")"
    # P3. Kroki 4-6 nie biegną, a okno spraw zostaje przy ostatnim prawdziwym przebiegu.
    grep -q '━━ System' <<<"$out" && ! grep -q '━━ Kontrola' <<<"$out" && grep -q '· plan$' <<<"$out" && grep -q 'nowe jądro' "$XDG_STATE_HOME/cyrber-sweep/uwagi.tsv" &&
        ok "P3 $opcja bez kroków 4-6 i bez nowych spraw" || zle "P3 $opcja: $(cat "$XDG_STATE_HOME/cyrber-sweep/uwagi.tsv") $out"
done
# P8. Plan nie zostawia pustych nagłówków: bez kopii sweep sekcja starych wersji nie ma nic do pokazania.
rm -r "$S/dom/.local/share/cyrber-sweep/kopie"
krok3=$(HOME="$S/dom" bash "$L/sweep" --plan 2>&1 </dev/null | sed -n '/━━ Sprzątanie/,/━━ Podsumowanie/p')
puste=$(awk '/^-- / && !/^-- poza planem/ { if (n) print n; n = $0; next } { if (n && /⏱/) print n; n = "" }' <<<"$krok3")
[ -z "$puste" ] && grep -q -- '-- higiena' <<<"$krok3" && ok "P8 bez pustych nagłówków" || zle "P8: $puste"
# P4. Pomoc opisuje opcję.
grep -q -- '--plan' <<<"$(bash "$L/sweep" --help)" && ok "P4 pomoc o --plan" || zle "P4"
exit $wynik
