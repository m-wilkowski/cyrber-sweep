#!/bin/bash
# Analiza AI (07.12.2026): claude -p z abonamentu Michała dostaje sprawy przebiegu i log bez danych
# sieci, a okno spraw pokazuje przyczynę i proponowane polecenie. Atrapa claude zapisuje argumenty
# i wejście, a odpowiada przygotowanym tekstem.
L=$(cd "$(dirname "$0")/.." && pwd); S=$(mktemp -d -t sweep-test.XXXXXX); trap 'rm -rf "$S"' EXIT; wynik=0
. "$L/testy/jezyk.sh"
export XDG_CONFIG_HOME="$S/config"
ok() { echo "OK   $1"; }; zle() { echo "FAIL $1"; wynik=1; }
nowy() { T=$(mktemp -d "$S/t.XXXX"); export T; mkdir -p "$T/bin"; }
uruchom() { PATH=$T/bin:$PATH bash -c 'export LOG=$T/log PODSUMOWANIE=$T/pods KATALOG_LOGOW=$T HISTORIA_SIECI=$T/siec.csv TYLKO_STAN=0 TYLKO_SIEC=0
    set -u; for m in '"$L"'/*.sh; do . "$m"; done; BLEDY=(); '"$1" 2>&1; }
# atrapa_claude ODPOWIEDŹ: claude zapisuje argumenty i wejście w $T, a wypisuje ODPOWIEDŹ.
atrapa_claude() {
    printf '%s\n' "$1" >"$T/odpowiedz"
    printf '#!/bin/sh\nprintf "%%s\\n" "$@" >"%s/argumenty"\ncat >"%s/wejscie"\ncat "%s/odpowiedz"\n' "$T" "$T" "$T" >"$T/bin/claude"
    printf '#!/bin/sh\ncase "$*" in *--active*) echo "lo:loopback";; *) printf "Łosiowo:802-11-wireless\\nlo:loopback\\n";; esac\n' >"$T/bin/nmcli"; chmod +x "$T/bin/claude" "$T/bin/nmcli"
}
przebieg='printf "Połączenie: Łosiowo (Wi-Fi 5 GHz), punkt dostępowy b2:1a:21:4e:cb:0f\nAdres: 192.168.68.53/22\nInternet: 213.108.159.160, PTU WLAN-TECH\nUWAGA: router 48 ms w %s/Work/x\n" "$HOME" >"$LOG"
    wynik uwaga Sieć "Łosiowo, wolno" "router 48 ms"; wynik uwaga Restart "potrzebny" "" "systemctl reboot"; zapisz_uwagi'

# A1. Bez ANALIZA_AI=claude Sweep nie woła claude.
nowy; atrapa_claude "1	x	niska	"; uruchom "$przebieg; analiza_ai; wait" >/dev/null
[ ! -e "$T/argumenty" ] && [ ! -e "$T/uwagi-ai.tsv" ] && ok "A1 bez ANALIZA_AI nic nie idzie do claude" || zle "A1: $(cat "$T/argumenty" 2>&1)"

# A2. Wywołanie: bez narzędzi, MCP, hooków i zapisu sesji; sprawy w wejściu, bez IP, MAC, nazwy sieci,
# dostawcy internetu i katalogu domowego.
nowy; atrapa_claude "1	x	niska	"; uruchom "ANALIZA_AI=claude; $przebieg; analiza_ai; wait" >/dev/null
a=$(tr '\n' ' ' <"$T/argumenty" 2>/dev/null); w=$(cat "$T/wejscie" 2>/dev/null)
grep -q -- '-p' <<<"$a" && grep -q -- '--tools  ' <<<"$a" && grep -q -- '--strict-mcp-config' <<<"$a" && grep -q 'disableAllHooks' <<<"$a" \
    && grep -q -- '--no-session-persistence' <<<"$a" && ok "A2a claude -p bez narzędzi, MCP, hooków i sesji" || zle "A2a: $a"
grep -q 'router 48 ms' <<<"$w" && grep -q 'systemctl reboot' <<<"$w" && ok "A2b sprawy w wejściu" || zle "A2b: $w"
! grep -qE '192\.168|213\.108|b2:1a:21|Łosiowo|WLAN-TECH' <<<"$w" && ! grep -qF "$HOME" <<<"$w" && grep -q '~/Work/x' <<<"$w" && grep -q 'Run log:' <<<"$w" \
    && ok "A2c wejście bez IP, MAC, sieci, dostawcy i katalogu domowego" || zle "A2c: $w"

# A3. Odpowiedź: poprawne wiersze trafiają do uwagi-ai.tsv, zły format i groźne polecenia nie.
nowy; atrapa_claude "$(printf '1\tsłabe Wi-Fi\tśrednia\tnmcli dev wifi list\n2\tnowe jądro\twysoka\t\n3\tpoza listą\tniska\tls\nbzdura\n1\tdrugi raz\tniska\trm -rf ~\n')"
uruchom "ANALIZA_AI=claude; $przebieg; analiza_ai; wait" >/dev/null
out=$(cat "$T/uwagi-ai.tsv" 2>&1)
[ "$out" = "$(printf '1\tsłabe Wi-Fi\tśrednia\tnmcli dev wifi list\n2\tnowe jądro\twysoka\t')" ] && [ ! -e "$T/uwagi-ai.tsv.trwa" ] \
    && ok "A3 tylko poprawne wiersze, bez rm -rf" || zle "A3: $out"

# A8. Znaki sterujące (ESC, CR) mogłyby ukryć część polecenia w terminalu, więc taki wiersz odpada.
nowy; atrapa_claude "$(printf '1\tx\tniska\tls\033[8m; reboot\n2\tx\tniska\tls\rreboot\n')"
uruchom "ANALIZA_AI=claude; $przebieg; analiza_ai; wait" >/dev/null
[ -f "$T/uwagi-ai.tsv" ] && [ ! -s "$T/uwagi-ai.tsv" ] && ok "A8 bez znaków sterujących w poleceniu" || zle "A8: $(cat -A "$T/uwagi-ai.tsv" 2>&1)"

# A9. Polecenie tylko w drukowalnym ASCII: znak U+202E odwróciłby kolejność tekstu w terminalu.
nowy; atrapa_claude "$(printf '1\tx\tniska\techo \342\200\256 reboot\n2\tsłabe Wi-Fi\tśrednia\tnmcli dev wifi list\n')"
uruchom "ANALIZA_AI=claude; $przebieg; analiza_ai; wait" >/dev/null
[ "$(cat "$T/uwagi-ai.tsv" 2>&1)" = "$(printf '2\tsłabe Wi-Fi\tśrednia\tnmcli dev wifi list')" ] \
    && ok "A9 polecenie tylko w drukowalnym ASCII" || zle "A9: $(cat -A "$T/uwagi-ai.tsv" 2>&1)"

# A4. Nowy przebieg kasuje analizę poprzedniego, bo numery spraw się zmieniają.
nowy; printf '1\tstare\tniska\tls\n' >"$T/uwagi-ai.tsv"; uruchom "$przebieg" >/dev/null
[ ! -e "$T/uwagi-ai.tsv" ] && ok "A4 zapisz_uwagi kasuje starą analizę" || zle "A4: $(cat "$T/uwagi-ai.tsv")"

# A5. Okno: kolumna AI, a Napraw przy sprawie bez wbudowanej naprawy uruchamia polecenie AI z ostrzeżeniem.
okno() {  # okno NR: sweep --report z atrapą zenity (wybiera NR) i ptyxisa
    nowy; mkdir -p "$T/stan/cyrber-sweep"; printf 'krok\n━━ Podsumowanie\n' >"$T/stan/cyrber-sweep/2026-12-07_085050.log"
    printf 'Sieć\trouter 48 ms\t\nRestart\tpotrzebny\tsystemctl reboot\n' >"$T/stan/cyrber-sweep/uwagi.tsv"
    printf '1\tsłabe Wi-Fi\tśrednia\tnmcli dev wifi list\n' >"$T/stan/cyrber-sweep/uwagi-ai.tsv"
    printf '#!/bin/sh\necho "$*" >>"%s/zenity"\ncase "$*" in *--list*) echo %s;; esac\n' "$T" "$1" >"$T/bin/zenity"
    printf '#!/bin/sh\npython3 -c "import shlex, sys; print(shlex.split(sys.argv[1])[2])" "$2" >"%s/terminal"\n' "$T" >"$T/bin/ptyxis"
    chmod +x "$T/bin/zenity" "$T/bin/ptyxis"
    PATH=$T/bin:$PATH WAYLAND_DISPLAY=atrapa XDG_STATE_HOME=$T/stan bash "$L/sweep" --report >/dev/null 2>&1 </dev/null
}
okno 1
grep -q 'średnia: słabe Wi-Fi' "$T/zenity" && grep -q 'nmcli dev wifi list' "$T/terminal" 2>/dev/null \
    && grep -q "$(uruchom "t 'Command proposed by AI, check it before pressing Enter'")" "$T/terminal" \
    && ok "A5 okno: przyczyna AI i polecenie AI z ostrzeżeniem" || zle "A5: $(cat "$T/zenity" "$T/terminal" 2>&1)"
okno 2
grep -q 'systemctl reboot' "$T/terminal" && ! grep -q "$(uruchom "t 'Command proposed by AI, check it before pressing Enter'")" "$T/terminal" \
    && ok "A6 wbudowana naprawa bez ostrzeżenia AI" || zle "A6: $(cat "$T/terminal" 2>&1)"

# A7. Polecenie AI z apostrofem nie wychodzi poza cudzysłów: bez Entera nic się nie wykonuje.
okno 1; printf '1\tx\tniska\tls'"'"'; touch %s/ZLE; echo '"'"'\n' "$T" >"$T/stan/cyrber-sweep/uwagi-ai.tsv"
printf '#!/bin/sh\npython3 -c "import shlex, subprocess, sys; subprocess.run(shlex.split(sys.argv[1]), stdin=subprocess.DEVNULL)" "$2"\n' >"$T/bin/ptyxis"
PATH=$T/bin:$PATH WAYLAND_DISPLAY=atrapa XDG_STATE_HOME=$T/stan bash "$L/sweep" --report >/dev/null 2>&1 </dev/null
[ ! -e "$T/ZLE" ] && ok "A7 apostrof w poleceniu AI nie omija potwierdzenia" || zle "A7 polecenie wykonane bez Entera"

# A10. Polecenie dla modelu każe oznaczać przypuszczenia i nie łączyć zdarzeń samą kolejnością
#      (17.12.2026 notatka podała odmowy SELinux z całej doby jako skutek aktualizacji polityki sprzed minuty).
nowy; out=$(uruchom 'zapytanie_ai /dev/null /dev/null')
grep -q 'last 24 hours' <<<"$out" && grep -qi 'guess' <<<"$out" && ok "A10 przypuszczenie oznaczone jako przypuszczenie" || zle "A10: $out"

rm -rf "$S"/t.*; exit $wynik
