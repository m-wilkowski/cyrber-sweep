"""Logo Cyrber (wilk Cerber) do podsumowania sweep: znaki ósemkowe Unicode 16, bez kolorów.

Użycie (z katalogu repo): python3 -I narzedzia/cyrber-logo-gen.py logo-mark.png 16 cyrber-logo.txt
Źródło: https://cyrber.com/logo-mark.png (biały znak na przezroczystym tle, 652×492).

Każda komórka terminala to 2×4 kwadratowe piksele (komórka ma proporcje 1:2). Logo jest jednobarwne,
więc plik nie ma kodów kolorów: terminal rysuje je kolorem tekstu, widocznym w ciemnym i jasnym
motywie. Piksel jest zapalony, gdy co najmniej połowa z K×K pikseli źródła jest nieprzezroczysta.
"""
import re
import sys
import unicodedata

from PIL import Image

src, wiersze, out = sys.argv[1], int(sys.argv[2]), sys.argv[3]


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

alfa = Image.open(src).convert("RGBA").split()[3]
alfa = alfa.crop(alfa.point(lambda v: 255 if v >= 128 else 0).getbbox())
H = 4 * wiersze
W = round(H * alfa.width / alfa.height)
W += W % 2
K = 4
duzy = alfa.resize((W * K, H * K), Image.Resampling.LANCZOS).load()
px = [[sum(duzy[x * K + i, y * K + j] >= 128 for i in range(K) for j in range(K)) * 2 >= K * K
       for x in range(W)] for y in range(H)]

linie = []
for wy in range(wiersze):
    linie.append("".join(
        WZOR[sum(1 << (r * 2 + c) for r in range(4) for c in range(2) if px[4 * wy + r][2 * kx + c])]
        for kx in range(W // 2)))
# Stała szerokość każdej linii (bez obcinania spacji): fastfetch wyrównuje tekst do najdłuższej.
open(out, "w", encoding="utf-8").write("\n".join(linie) + "\n")
