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
exit $wynik
