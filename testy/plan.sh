#!/bin/bash
# sweep --plan (--dry-run): pokazuje, co zrobiłby krok 1, i niczego nie zmienia. Atrapy sudo, dnf,
# flatpak, fwupdmgr, snapper i narzędzi z kroku 2 zapisują każde wywołanie, a test sprawdza, że
# żadne nie zmienia systemu, wtyczka nie aktualizuje programu, a cache zostaje bez zmian.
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
atrapa flatpak '[ "$1" = remote-ls ] && echo org.example.App'
atrapa fwupdmgr '[ "$1" = get-updates ] && { echo "Laptop BIOS: 1.0 → 2.0"; exit 0; }'
atrapa snapper ''
atrapa curl 'exit 1'
for p in npm cargo uv pip pip3 rustup; do atrapa "$p" ''; done
export PATH="$A:$PATH"

mkdir -p "$XDG_CONFIG_HOME/cyrber-sweep/wtyczki.d" "$S/dom/.cache/stare" "$XDG_CACHE_HOME/pip"
cat >"$XDG_CONFIG_HOME/cyrber-sweep/wtyczki.d/prog.sh" <<EOF
NAZWA=prog
wtyczka_wersje() { echo "1.0 2.0"; }
wtyczka_aktualizuj() { touch "$S/wtyczka-zaktualizowala"; }
EOF
touch -d '200 days ago' "$S/dom/.cache/stare" "$XDG_CACHE_HOME/pip"
cache() { find "$S/dom/.cache" "$XDG_CACHE_HOME" -printf '%p %s %T@\n' | sort; }
przed=$(cache)
mkdir -p "$XDG_STATE_HOME/cyrber-sweep"; printf 'Restart\tnowe jądro\tsystemctl reboot\n' >"$XDG_STATE_HOME/cyrber-sweep/uwagi.tsv"

for opcja in --plan --dry-run; do
    : >"$W"
    out=$(HOME="$S/dom" bash "$L/sweep" "$opcja" 2>&1 </dev/null)
    # P1. Żadne wywołanie nie zmienia systemu: bez migawki, instalacji, aktualizacji i narzędzi kroku 2.
    zmiany=$(grep -E '^snapper .*create|^dnf (.* )?(upgrade|install|remove|autoremove|distro-sync|offline)( |$)|^flatpak (update|install|uninstall)|^fwupdmgr (update|install|upgrade)|^(npm|cargo|uv|pip|pip3|rustup) ' "$W" | grep -v -- '--assumeno')
    grep -q -- '--assumeno' "$W" && [ -z "$zmiany" ] && [ ! -e "$S/wtyczka-zaktualizowala" ] && [ "$(cache)" = "$przed" ] &&
        ok "P1 $opcja bez zmian w systemie" || zle "P1 $opcja: $zmiany $(ls "$S"/wtyczka-* 2>/dev/null)"
    # P2. Plan pokazuje pakiety dnf, flatpaki, firmware i wtyczkę z nowszą wersją.
    grep -q 'dnf .*upgrade .*--assumeno' "$W" && grep -q 'kernel x86_64 7.3.9' <<<"$out" && grep -q 'org.example.App' <<<"$out" &&
        grep -q 'Laptop BIOS: 1.0 → 2.0' <<<"$out" && grep -q 'prog.*1.0 → 2.0' <<<"$out" && grep -q '2 pakiety' <<<"$out" &&
        ok "P2 $opcja plan kroku 1" || zle "P2 $opcja: $out"
    # P3. Kroki 4-6 nie biegną, a okno spraw zostaje przy ostatnim prawdziwym przebiegu.
    grep -q '━━ System' <<<"$out" && ! grep -q '━━ Kontrola' <<<"$out" && grep -q '· plan$' <<<"$out" && grep -q 'nowe jądro' "$XDG_STATE_HOME/cyrber-sweep/uwagi.tsv" &&
        ok "P3 $opcja bez kroków 4-6 i bez nowych spraw" || zle "P3 $opcja: $(cat "$XDG_STATE_HOME/cyrber-sweep/uwagi.tsv") $out"
done
# P4. Pomoc opisuje opcję.
grep -q -- '--plan' <<<"$(bash "$L/sweep" --help)" && ok "P4 pomoc o --plan" || zle "P4"
exit $wynik
