#!/bin/bash
# Test swieze_metadane_dnf na sztucznym cache dnf, z sudo, curl i ls podmienionymi na atrapy.
L=$(cd "$(dirname "$0")/.." && pwd); S=$(mktemp -d -t sweep-test.XXXXXX); trap 'rm -rf "$S"' EXIT
. "$L/testy/jezyk.sh"
# t i tn z wspolne.sh; język stały, żeby test nie zależał od konfiguracji ani locale maszyny.
JEZYK=en source "$L/wspolne.sh"
source "$L/system.sh"
sudo() { :; }
pozycja() { echo "pozycja: $*"; }
blad() { echo "BLAD: $*"; }
# Cache z katalogu testu: wynik nie zależy od /var/cache/libdnf5 maszyny (bez dnf w CI go nie ma).
mkdir -p "$S/updates-0a/repodata"; echo '<repomd/>' >"$S/updates-0a/repodata/repomd.xml"
ls() { echo "$S/updates-0a/"; }
akt=$(sha256sum <"$S/updates-0a/repodata/repomd.xml" | cut -d' ' -f1)
wynik=0

# 1. Fedora nie wydała nic od ponad doby, cache = wzorzec: bez błędu.
curl() { printf '<hash type="sha256">%s</hash>\n<hash type="sha256">%s</hash>\n' "$akt" "$(printf 'b%.0s' {1..64})"; }
w=$(swieze_metadane_dnf)
if grep -q BLAD <<<"$w"; then echo "FAIL 1: fałszywy alarm przy aktualnym cache"; echo "$w"; wynik=1; else echo "OK 1"; fi

# 2. Serwer lustrzany w tyle, cache = poprzednie wydanie: błąd po 3 próbach.
curl() { printf '<hash type="sha256">%s</hash>\n<hash type="sha256">%s</hash>\n' "$(printf 'a%.0s' {1..64})" "$akt"; }
w=$(swieze_metadane_dnf)
if grep -q BLAD <<<"$w" && [ "$(grep -c '^pozycja: !' <<<"$w")" = 0 ]; then echo "OK 2"; else echo "FAIL 2: nie wykrył zaległego serwera"; echo "$w"; wynik=1; fi

# 3. Serwer lustrzany w tyle trzy razy z rzędu (21.12.2026, Łosiowo): trzecia próba bierze metadane
#    z serwera głównego Fedory, a dnf upgrade w kroku 1 dostaje te same opcje, żeby czytał ten cache.
echo stare >"$S/updates-0a/repodata/repomd.xml"
sudo() { [[ $* == *makecache*baseurl=https://dl.fedoraproject.org/* ]] && echo '<repomd/>' >"$S/updates-0a/repodata/repomd.xml"; :; }
curl() { printf '<hash type="sha256">%s</hash>\n' "$akt"; }
swieze_metadane_dnf >"$S/w3"
if ! grep -q BLAD "$S/w3" && grep -q 'pozycja: ✓' "$S/w3" && [[ ${DNF_ZRODLO[*]} == *updates.metalink=* ]]; then echo "OK 3"; else echo "FAIL 3: trzecia próba bez serwera głównego"; cat "$S/w3"; wynik=1; fi

# 4. Zaległe są tylko metadane updates, więc drugie podejście nie pobiera od nowa pozostałych repozytoriów
#    (26.12.2026: `dnf clean metadata` skasował też repo fedora i drugie makecache trwało 49 s).
echo stare >"$S/updates-0a/repodata/repomd.xml"; DNF_ZRODLO=(); : >"$S/sudo"
sudo() { echo "$*" >>"$S/sudo"; [[ $* == *baseurl=* ]] && echo '<repomd/>' >"$S/updates-0a/repodata/repomd.xml"; :; }
swieze_metadane_dnf >/dev/null
if ! grep -q 'dnf clean' "$S/sudo" && [ "$(grep -c 'find .*updates-.*-delete' "$S/sudo")" = 2 ]; then echo "OK 4"; else echo "FAIL 4: czyszczenie wszystkich repozytoriów"; cat "$S/sudo"; wynik=1; fi
exit $wynik
