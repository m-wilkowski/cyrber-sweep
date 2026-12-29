"""Logo Sweep (ikona Monolit: strzałka odświeżania i ptaszek) do podsumowania sweep w znakach ósemkowych Unicode 16.

Użycie (z katalogu repo): python3 -I narzedzia/logo-gen.py narzedzia/logo-strzalka.svg narzedzia/logo-ptaszek.svg 16 sweep-logo.txt
Warstwy to figury z generatora ikon Monolit (linia 16 w polu 384), renderowane przez rsvg-convert.

Każda komórka terminala to 2×4 kwadratowe piksele (komórka ma proporcje 1:2). Strzałka nie ma koloru,
więc terminal rysuje ją kolorem tekstu, widocznym w ciemnym i jasnym motywie; komórki, w których
przeważa ptaszek, dostają niebieski (ESC[34m), jak akcent ikony. Piksel jest zapalony, gdy co najmniej
połowa z K×K pikseli źródła jest nieprzezroczysta.
"""
import re
import subprocess
import sys
import tempfile
import unicodedata

from PIL import Image

biala, akcent, wiersze, out = sys.argv[1], sys.argv[2], int(sys.argv[3]), sys.argv[4]


# Wzór komórki (bit i = piksel i, wierszami: 1 2 / 3 4 / 5 6 / 7 8) → znak. 230 wzorów to
# BLOCK OCTANT-…, pozostałe 26 Unicode koduje starszymi znakami blokowymi.
def bity(s):
    return sum(1 << (int(c) - 1) for c in s)


WZOR = {}
for cp in range(0x1CD00, 0x1CDE6):
    WZOR[bity(re.match(r"BLOCK OCTANT-(\d+)$", unicodedata.name(chr(cp))).group(1))] = chr(cp)
for wzor, cp in {"": 0x20, "12345678": 0x2588, "1234": 0x2580, "5678": 0x2584, "1357": 0x258C,
                 "2468": 0x2590, "13": 0x2598, "24": 0x259D, "57": 0x2596, "68": 0x2597, "1368": 0x259A,
                 "2457": 0x259E, "135678": 0x2599, "123457": 0x259B, "123468": 0x259C, "245678": 0x259F,
                 "78": 0x2582, "345678": 0x2586, "12": 0x1FB82, "123456": 0x1FB85, "1": 0x1CEA8,
                 "2": 0x1CEAB, "7": 0x1CEA3, "8": 0x1CEA0, "35": 0x1FBE6, "46": 0x1FBE7}.items():
    WZOR[bity(wzor)] = chr(cp)
assert len(WZOR) == 256

def warstwa(svg):
    with tempfile.NamedTemporaryFile(suffix=".png") as png:
        subprocess.run(["rsvg-convert", "-w", "1536", "-h", "1536", svg, "-o", png.name], check=True)
        return Image.open(png.name).convert("RGBA").split()[3].copy()


b, a = warstwa(biala), warstwa(akcent)
ramka = b.point(lambda v: 255 if v >= 128 else 0).getbbox()
ramka_a = a.point(lambda v: 255 if v >= 128 else 0).getbbox()
ramka = (min(ramka[0], ramka_a[0]), min(ramka[1], ramka_a[1]), max(ramka[2], ramka_a[2]), max(ramka[3], ramka_a[3]))
b, a = b.crop(ramka), a.crop(ramka)
H = 4 * wiersze
W = round(H * b.width / b.height)
W += W % 2
K = 4
duze = [w.resize((W * K, H * K), Image.Resampling.LANCZOS).load() for w in (b, a)]


def zapalony(obraz, x, y):
    return sum(obraz[x * K + i, y * K + j] >= 128 for i in range(K) for j in range(K)) * 2 >= K * K


px = [[[zapalony(d, x, y) for d in duze] for x in range(W)] for y in range(H)]

linie = []
for wy in range(wiersze):
    linia, niebieski = "", False
    for kx in range(W // 2):
        komorki = [px[4 * wy + r][2 * kx + c] for r in range(4) for c in range(2)]
        znak = WZOR[sum(1 << i for i, (bp, ap) in enumerate(komorki) if bp or ap)]
        teraz = sum(ap for _, ap in komorki) > sum(bp and not ap for bp, ap in komorki)
        if teraz != niebieski:
            linia += "\x1b[34m" if teraz else "\x1b[39m"
            niebieski = teraz
        linia += znak
    linia += "\x1b[39m" if niebieski else ""
    # Pełne komórki maluje tło (odwrócone spacje): przy ułamkowej skali ekranu między znakami █ prześwitywały kreski.
    linie.append(re.sub("█+", lambda m: "\x1b[7m" + " " * len(m[0]) + "\x1b[27m", linia))
# Stała szerokość każdej linii (bez obcinania spacji): fastfetch wyrównuje tekst do najdłuższej.
open(out, "w", encoding="utf-8").write("\n".join(linie) + "\n")
