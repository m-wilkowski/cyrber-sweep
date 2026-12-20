# shellcheck shell=bash
# Analiza AI (07.12.2026): po przebiegu ze sprawami Claude Code z abonamentu właściciela (claude -p)
# dostaje sprawy i log bez danych sieci, a zwraca dla każdej sprawy przyczynę, pilność i polecenie
# naprawy. Włącza ją ANALIZA_AI=claude w konfiguracji; okno spraw czyta wynik z uwagi-ai.tsv.
ANALIZA_AI=${ANALIZA_AI:-}

# maskuj: tekst bez adresów IP i MAC, wiersza z dostawcą internetu, nazw zapisanych sieci Wi-Fi
# (także nieaktywnych, bo log wspomina sieć sprzed przełączenia na kabel) i katalogu domowego.
maskuj() {
    local tekst siec
    tekst=$(grep -v '^ *Internet: ' | sed -E \
        -e 's/\b([0-9]{1,3}\.){3}[0-9]{1,3}(\/[0-9]+)?\b/<IP>/g' \
        -e 's/\b([0-9a-fA-F]{2}:){5}[0-9a-fA-F]{2}\b/<MAC>/g' \
        -e 's/[0-9a-fA-F]*::[0-9a-fA-F:]*/<IPv6>/g')
    if command -v nmcli >/dev/null; then
        # Tylko sieci Wi-Fi: nazwa połączenia „lo” zamieniłaby każde „lo” w tekście (np. w „log”).
        while IFS= read -r siec; do tekst=${tekst//"$siec"/<$(t network)>}; done < <(nmcli -t -f NAME,TYPE connection show | sed -n "s/:802-11-wireless$//p")
    fi
    printf '%s\n' "${tekst//"$HOME"/\~}"
}

# zapytanie_ai PLIK_UWAG LOG: polecenie dla modelu, ponumerowane sprawy i log przebiegu.
zapytanie_ai() {
    cat <<EOF
You analyse the result of a maintenance run of Sweep on Fedora Linux. For each numbered item give the
most likely cause, the urgency and one shell command that fixes it, run by the owner in a terminal
(sudo allowed), or nothing when no single command fixes it. Never propose deleting data, formatting,
dd or anything irreversible. Answer only with lines: NUMBER<TAB>CAUSE<TAB>URGENCY<TAB>COMMAND, where
URGENCY is $(t 'low'), $(t 'medium') or $(t 'high'), and write the cause in the language of the items.
State a cause as fact only when the items or the log show it, otherwise mark it as a guess. Do not link
events by their order alone: journal checks cover a time window, not only this run (failed services:
the last 24 hours, SELinux denials: since the previous run).

Items (label, text, built-in fix):
EOF
    awk -F'\t' '{ print NR ". " $1 ": " $2 ($3 != "" ? " [fix: " $3 "]" : "") }' "$1"
    echo; echo "Run log:"
    head -2000 "$2"
}

# filtr_ai ILE: z odpowiedzi modelu tylko wiersze NR<TAB>PRZYCZYNA<TAB>PILNOŚĆ<TAB>POLECENIE dla spraw
# 1..ILE, każdy numer raz, z poleceniem w drukowalnym ASCII (bez ESC i znaków kierunku tekstu)
# i bez poleceń usuwających dane.
filtr_ai() {
    LC_ALL=C awk -F'\t' -v ile="$1" -v p="$(t 'low')|$(t 'medium')|$(t 'high')" -v OFS='\t' '
        BEGIN { split(p, lista, "|"); for (i in lista) pilnosc[lista[i]] = 1 }
        NF == 4 && $1 ~ /^[0-9]+$/ && $1 >= 1 && $1 <= ile && !($1 in byl) && $2 != "" && ($3 in pilnosc) &&
        $2 !~ /[[:cntrl:]]/ && $4 ~ /^[ -~]*$/ &&
        $4 !~ /(^|[;&|[:space:]])(rm|dd|mkfs[.a-z0-9]*|shred|wipefs|fdisk|parted)([[:space:]]|$)|>[[:space:]]*\/dev\// {
            byl[$1] = 1; print }'
}

# kontrola_logowania_ai: przy ANALIZA_AI=claude krok 4 sprawdza logowanie Claude Code właściciela.
# Analiza biegnie w tle po podsumowaniu, więc wygasłe logowanie dawało tylko brak opisów AI, bez powodu.
# stdin z /dev/null: timeout puszcza claude w tle, a w terminalu odczyt stdin zatrzymuje go na SIGTTIN.
kontrola_logowania_ai() {
    [ "$ANALIZA_AI" = claude ] || return 0
    if jako_wlasciciel timeout 20 claude auth status --json </dev/null 2>/dev/null | grep -q '"loggedIn": *true'; then
        echo "-- $(t 'Claude Code for the AI analysis: logged in')"
    else
        echo "-- $(t 'Claude Code for the AI analysis:')"
        uwaga_stanu Zdrowie "$(t 'Claude Code is not logged in, the AI analysis of issues will not run: claude auth login')"
    fi
}

# analiza_ai: w tle, bez roota (claude i jego logowanie należą do właściciela); w trakcie leży plik .trwa.
analiza_ai() {
    local cel="$KATALOG_LOGOW/uwagi-ai.tsv" uwagi="$KATALOG_LOGOW/uwagi.tsv"
    [ "$ANALIZA_AI" = claude ] && [ "$(id -u)" -ne 0 ] && [ -s "$uwagi" ] && command -v claude >/dev/null || return 0
    : >"$cel.trwa"
    (
        trap '' HUP
        katalog=$(mktemp -d)
        zapytanie_ai "$uwagi" "${LOG_CEL:-$LOG}" | maskuj |
            (cd "$katalog" && timeout 300 claude -p --tools "" --strict-mcp-config --no-session-persistence \
                --settings '{"disableAllHooks": true}' 2>>"${LOG_CEL:-$LOG}") | filtr_ai "$(grep -c . "$uwagi")" >"$cel.nowy"
        mv -f -- "$cel.nowy" "$cel"
        rm -rf -- "$cel.trwa" "$katalog"
    ) &
}

# opis_ai NR: „pilność: przyczyna” z analizy dla sprawy NR, „analysis in progress” w trakcie, inaczej nic.
opis_ai() {
    local cel="$KATALOG_LOGOW/uwagi-ai.tsv"
    [ -e "$cel.trwa" ] && { echo "$(t 'analysis in progress')"; return 0; }
    [ -f "$cel" ] && awk -F'\t' -v nr="$1" '$1 == nr { print $3 ": " $2 }' "$cel"
}
polecenie_ai() { [ -f "$KATALOG_LOGOW/uwagi-ai.tsv" ] && awk -F'\t' -v nr="$1" '$1 == nr { print $4 }' "$KATALOG_LOGOW/uwagi-ai.tsv"; }
