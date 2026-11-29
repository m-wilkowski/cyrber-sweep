#!/bin/bash
# Test swieze_metadane_dnf na prawdziwym cache, z sudo i curl podmienionymi na atrapy.
L=$(cd "$(dirname "$0")/.." && pwd)
# t i tn z wspolne.sh; język stały, żeby test nie zależał od konfiguracji ani locale maszyny.
JEZYK=en source "$L/wspolne.sh"
source "$L/system.sh"
sudo() { :; }
pozycja() { echo "pozycja: $*"; }
blad() { echo "BLAD: $*"; }
d=$(ls -td /var/cache/libdnf5/updates-[0-9a-f]*/ | head -1)
akt=$(sha256sum <"${d}repodata/repomd.xml" | cut -d' ' -f1)
wynik=0

# 1. Fedora nie wydała nic od ponad doby, cache = wzorzec: bez błędu.
curl() { printf '<hash type="sha256">%s</hash>\n<hash type="sha256">%s</hash>\n' "$akt" "$(printf 'b%.0s' {1..64})"; }
w=$(swieze_metadane_dnf)
if grep -q BLAD <<<"$w"; then echo "FAIL 1: fałszywy alarm przy aktualnym cache"; echo "$w"; wynik=1; else echo "OK 1"; fi

# 2. Serwer lustrzany w tyle, cache = poprzednie wydanie: błąd po 3 próbach.
curl() { printf '<hash type="sha256">%s</hash>\n<hash type="sha256">%s</hash>\n' "$(printf 'a%.0s' {1..64})" "$akt"; }
w=$(swieze_metadane_dnf)
if grep -q BLAD <<<"$w" && [ "$(grep -c '^pozycja: !' <<<"$w")" = 0 ]; then echo "OK 2"; else echo "FAIL 2: nie wykrył zaległego serwera"; echo "$w"; wynik=1; fi
exit $wynik
