# sweep: sprzątanie (krok 3).
# Moduł wczytywany przez sweep; sam niczego nie uruchamia.
# shellcheck shell=bash

# W planie (sweep --plan) krok 3 niczego nie usuwa: funkcje opisują, co usunęłyby, a rozmiar
# dolicza do PLAN_BAJTY. Polecenia bez próby na sucho trafiają do NIE_W_PLANIE.
PLAN_BAJTY=0
dolicz() { PLAN_BAJTY=$((PLAN_BAJTY + $(du -sbc -- "$@" 2>/dev/null | tail -1 | cut -f1) + 0)); }

# usun_pliki KATALOG WARUNEK...: usuwa pliki z `find KATALOG -type f WARUNEK...` (w planie tylko je
# liczy) i wypisuje „liczba bajty”; PRZEZ_SUDO=sudo dla katalogów roota.
usun_pliki() {
    local katalog=$1 akcja=(-delete)
    shift
    [ "${PLAN:-0}" -eq 1 ] && akcja=()
    ${PRZEZ_SUDO:-} find "$katalog" -type f "$@" -printf '%s\n' "${akcja[@]}" 2>/dev/null | awk '{ n++; s += $1 } END { print n + 0, s + 0 }'
}

# Stare wpisy npx (MCP i jednorazowe narzędzia). Pomija te, z których działa jakiś proces.
czysc_npx() {
    local katalog="$HOME/.npm/_npx" wpis
    [ -d "$katalog" ] || return 0
    while IFS= read -r -d '' wpis; do
        pgrep -f -- "$wpis" >/dev/null && continue
        if [ "${PLAN:-0}" -eq 1 ]; then dolicz "$wpis"; else rm -rf -- "$wpis"; fi &&
            pozycja "✕" "npx ${wpis##*/}" "$(t 'entry older than 30 days')"
    done < <(find "$katalog" -mindepth 1 -maxdepth 1 -type d -mtime +30 -print0)
}

# Anonimowe wolumeny Dockera po testach: postgres, pgvector, redis i splunk deklarują VOLUME, więc
# kontener testowy usunięty bez -v zostawia pusty wolumen (ok. 48 MB). 30.09.2026 było ich 22,
# 12.11.2026 już 708 (44 GB). Usuwamy wolumen tylko wtedy, gdy jednocześnie:
#   - nie jest podpięty do żadnego kontenera, także zatrzymanego (dangling=true),
#   - ma etykietę com.docker.volume.anonymous i nazwę z 64 znaków hex,
#   - nie należy do projektu compose (wolumeny compose mają nazwy i etykiety),
#   - ma więcej niż DOCKER_WOLUMEN_DNI dni.
# Obrazów nie ruszamy: obraz bez tagu bywa kopią projektu do cofnięcia zmian. Podmana też nie:
# obrazy i wolumeny innych projektów żyją tylko tam, a `podman volume prune` kasuje także nazwane wolumeny.
DOCKER_WOLUMEN_DNI=7
DOCKER_CACHE_DNI=30
DOCKER_ZWOLNIONE=0 WORKTREE_ZWOLNIONE=0
czysc_docker() {
    command -v docker >/dev/null || return 0
    # Zapytanie budzi docker.socket, a dockerd przy starcie podnosi kontenery z restart=unless-stopped.
    if ! systemctl is-active -q docker.service; then
        pokaz "   $(t 'docker is not running, skipping (a query would start it together with the containers)')"
        return 0
    fi
    local wolumeny_lista granica v utworzony klucze sciezka bajty usuniete=0 zostaly=0
    granica=$(date -d "-$DOCKER_WOLUMEN_DNI days" +%s)
    # Jedno zapytanie o wszystkie: 456 wolumenów po kolei zajęło 26.12.2026 większość z 39 s kroku.
    wolumeny_lista=$(docker volume ls -q -f dangling=true -f label=com.docker.volume.anonymous 2>/dev/null | grep -xE '[0-9a-f]{64}')
    while IFS=$'\t' read -r v utworzony sciezka klucze; do
        [ -n "$v" ] || continue
        [[ " $klucze " == *" com.docker.volume.anonymous "* ]] || continue
        [[ " $klucze " == *" com.docker.compose.project "* ]] && continue
        utworzony=$(date -d "$utworzony" +%s 2>/dev/null) || continue
        if [ "$utworzony" -gt "$granica" ]; then
            zostaly=$((zostaly + 1))
            continue
        fi
        bajty=$(sudo -n du -sb "$sciezka" 2>/dev/null | cut -f1)
        # rm odmawia, gdy w międzyczasie ktoś podpiął wolumen; wtedy po prostu zostaje.
        if [ "${PLAN:-0}" -eq 1 ] || docker volume rm "$v" >/dev/null 2>&1; then
            usuniete=$((usuniete + 1))
            DOCKER_ZWOLNIONE=$((DOCKER_ZWOLNIONE + ${bajty:-0}))
        fi
    done < <([ -z "$wolumeny_lista" ] || docker volume inspect \
        -f '{{.Name}}{{"\t"}}{{.CreatedAt}}{{"\t"}}{{.Mountpoint}}{{"\t"}}{{range $k, $w := .Labels}}{{$k}} {{end}}' $wolumeny_lista 2>/dev/null)
    local wolumeny cache
    if [ "$usuniete" -eq 0 ]; then wolumeny=$(t none)
    elif [ "${PLAN:-0}" -eq 1 ]; then wolumeny=$(t 'to remove %s (%s)' "$usuniete" "$(czytelnie "$DOCKER_ZWOLNIONE")")
    else wolumeny=$(t 'removed %s (%s)' "$usuniete" "$(czytelnie "$DOCKER_ZWOLNIONE")"); fi
    [ "$zostaly" -gt 0 ] && wolumeny+=$(t ', %s younger ones stay' "$zostaly")
    zapisz "   $(t 'anonymous volumes older than %s days: %s' "$DOCKER_WOLUMEN_DNI" "$wolumeny")"
    if [ "${PLAN:-0}" -eq 1 ]; then
        PLAN_BAJTY=$((PLAN_BAJTY + DOCKER_ZWOLNIONE))
        NIE_W_PLANIE+=("docker builder prune")
        return 0
    fi
    cache=$(t 'build cache older than %s days:' "$DOCKER_CACHE_DNI")
    # Cache budowania nieużywany od miesiąca; świeże warstwy zostają, więc kolejny build nie zwalnia.
    docker builder prune -f --filter "until=$((DOCKER_CACHE_DNI * 24))h" 2>/dev/null |
        sed -n -e "s/^Total\( reclaimed space\)\{0,1\}:[[:space:]]*0B$/   $cache $(t none)/p" -e 't' -e "s/^Total\( reclaimed space\)\{0,1\}:[[:space:]]*/   $cache $(t freed) /p" |
        while IFS= read -r linia; do zapisz "$linia"; done
}

# Stare wersje, które zostają po aktualizacjach (higiena od 17.11.2026). Każda funkcja usuwa tylko
# to, czego nic już nie używa; dane programów zgłasza krok 5, a decyzję podejmuje człowiek.

# usun_nieuruchomione OPIS PLIK...: dla wtyczek narzędzi, które po samoaktualizacji zostawiają
# poprzednią binarkę. Usuwa każdy PLIK, z którego nie działa żaden proces.
usun_nieuruchomione() {
    local opis=$1 f dzialajace
    shift
    dzialajace=$(for p in /proc/[0-9]*; do readlink "$p/exe"; done 2>/dev/null)
    for f in "$@"; do
        [ -f "$f" ] || continue
        grep -qxF -- "$f" <<<"$dzialajace" && continue
        rm -- "$f" && pozycja "✕" "$opis ${f##*/}" "$(t 'previous version after a self-update')"
    done
    return 0
}

# Pythony z uv: `uv python upgrade` dokłada nową łatkę i zostawia starą (3.13.12 obok 3.13.18).
# Środowiska wskazują na katalog wersji głównej (cpython-3.13-…), więc stara łatka jest zbędna.
czysc_pythony_uv() {
    command -v uv >/dev/null || return 0
    local stare
    stare=$(uv python list --only-installed --managed-python --output-format json 2>/dev/null | python3 -I -c '
import json, sys
naj = {}
for p in json.load(sys.stdin):
    v = p["version_parts"]; k = (p["implementation"], v["major"], v["minor"])
    naj.setdefault(k, []).append((v["patch"], p["key"]))
for wersje in naj.values():
    for _, klucz in sorted(wersje)[:-1]:
        print(klucz)
' 2>/dev/null)
    [ -n "$stare" ] || return 0
    if [ "${PLAN:-0}" -eq 1 ]; then
        # shellcheck disable=SC2046
        dolicz $(sed "s|^|$HOME/.local/share/uv/python/|" <<<"$stare")
        pozycja "✕" "$(t 'Python from uv')" "$(t 'old patch releases: %s' "${stare//$'\n'/ }")"
        return 0
    fi
    # shellcheck disable=SC2086
    uv python uninstall $stare >/dev/null 2>&1 && pozycja "✕" "$(t 'Python from uv')" "$(t 'old patch releases: %s' "${stare//$'\n'/ }")" ||
        blad "uv python uninstall $stare"
}

# Kopie modułów sweep sprzed zmian: zostaje 5 najnowszych.
czysc_kopie_sweep() {
    local katalog="$HOME/.local/share/cyrber-sweep/kopie" stare stare_pliki ile
    [ -d "$katalog" ] || return 0
    # shellcheck disable=SC2012
    stare=$(ls -1t "$katalog"/moduly-*.tgz 2>/dev/null | tail -n +6)
    [ -n "$stare" ] || return 0
    if [ "${PLAN:-0}" -eq 1 ]; then
        mapfile -t stare_pliki <<<"$stare"; dolicz "${stare_pliki[@]}"
    else
        xargs -r -d '\n' rm -f -- <<<"$stare"
    fi
    ile=$(grep -c . <<<"$stare")
    [ "$ile" -gt 0 ] && pozycja "✕" "$(t 'sweep copies')" "$(tn "$ile" '%d oldest copy, 5 stay' '%d oldest copies, 5 stay' "$ile")"
    return 0
}

# Klucze GPG bez repozytorium (Fedora N-1 i N-2 po upgrade, odinstalowane repo), wyłączone pliki
# repo bez pakietów i puste katalogi w /opt. Listę ustala raport_kluczy_i_repo z kroku 5; klucz
# usunięty przez pomyłkę dnf zaimportuje ponownie przy pierwszej instalacji z tego repo.
czysc_klucze_i_repo() {
    raport_kluczy_i_repo >/dev/null 2>&1
    local wpis
    if [ ${#STARE_KLUCZE[@]} -gt 0 ]; then
        # rpm 6: `rpm -e gpg-pubkey-…` działa, ale jest przestarzałe; rpmkeys bierze sam identyfikator.
        { [ "${PLAN:-0}" -eq 1 ] || sudo rpmkeys --delete "${STARE_KLUCZE[@]#gpg-pubkey-}" 2>/dev/null; } &&
            pozycja "✕" "$(t 'GPG keys')" "$(tn ${#STARE_KLUCZE[@]} '%d key without a repository' '%d keys without a repository' ${#STARE_KLUCZE[@]})" || blad "rpmkeys --delete ${STARE_KLUCZE[*]#gpg-pubkey-}"
    fi
    for wpis in "${STARE_REPO[@]}"; do
        case $wpis in
            /etc/yum.repos.d/*.repo) { [ "${PLAN:-0}" -eq 1 ] || sudo rm -f -- "$wpis"; } && pozycja "✕" "${wpis##*/}" "$(t 'disabled repository without packages')" ;;
            /opt/*/) { [ "${PLAN:-0}" -eq 1 ] || sudo rmdir -- "$wpis" 2>/dev/null; } && pozycja "✕" "${wpis%/}" "$(t 'empty directory')" ;;
        esac
    done
    return 0
}

# Worktree po zadaniach (wszystkie dodatkowe worktree repozytoriów z KATALOGI_PROJEKTOW): przy pracy z worktree
# katalog na każde zadanie zostaje po merge'u (28.11.2026: 92 katalogi, 66 po scalonych PR-ach, ok. 10 GB). Wiek commita
# nic nie mówi, a squash-merge ukrywa scalenie przed gitem, więc o stanie decyduje PR/MR z gh i glab.
# Zbędny jest worktree bez zmian, z HEAD równym głowie scalonego PR-a albo z odłączonym HEAD,
# którego commity są na remote. stan_worktree ustawia WT_REPO, WT_GALAZ, WT_STAN i WT_OPIS,
# a WT_SERWER, gdy serwer GitLaba nie odpowiedział (bez VPN glab czeka 44 s na każde repo).
# Listę PR/MR z udanego zapytania zapisuje do stan-pr/, a bez odpowiedzi serwera opis podaje stan z niej.
declare -A WT_PR=() WT_MILCZY=() WT_ODPOWIADA=()
# serwer_odpowiada SERWER: port 443 przyjmuje połączenie w 3 s; bez VPN adres EMCA nie odpowiada wcale.
serwer_odpowiada() { timeout 3 bash -c 'exec 3<>"/dev/tcp/$1/443"' _ "$1" 2>/dev/null; }
lista_worktree() {
    local k d
    for k in "${KATALOGI_PROJEKTOW[@]}"; do
        for d in "$k"/*/.git; do
            [ -d "$d" ] && jako_wlasciciel git --git-dir="$d" worktree list --porcelain | sed -n 's/^worktree //p' | tail -n +2
        done
    done
}
# sprawdz_pliki_worktree WORKTREE...: git status i pliki innego właściciela z góry do WT_PLIKI, po sześć
# katalogów naraz (26.12.2026: 118 po kolei trwało przy zimnej pamięci ponad minutę).
WT_PLIKI=""
zmiany_worktree() { jako_wlasciciel git -C "$1" status --porcelain --ignored; }
obce_pliki_worktree() { jako_wlasciciel find "$1" ! -uid "$(jako_wlasciciel id -u)" -print -quit 2>/dev/null; }
sprawdz_pliki_worktree() {
    local wt n=0
    WT_PLIKI=$(mktemp -d -t sweep-wt.XXXXXX)
    # Podpowłoka z tego samego powodu co w pobierz_listy_pr.
    (for wt; do
        { for f in zmiany_worktree obce_pliki_worktree; do
            plik="$WT_PLIKI/$f${wt//\//%}"; $f "$wt" >"$plik" 2>/dev/null; echo $? >"$plik.kod"
        done; } &
        n=$((n + 1)); [ $((n % 6)) -ne 0 ] || wait
    done; wait)
}
# z_gory FUNKCJA WORKTREE: wynik i kod z WT_PLIKI, a bez nich sprawdzenie na miejscu.
z_gory() {
    local plik="$WT_PLIKI/$1${2//\//%}"
    if [ -z "$WT_PLIKI" ] || [ ! -e "$plik.kod" ]; then "$1" "$2"; return; fi
    cat "$plik"; return "$(<"$plik.kod")"
}
stan_worktree() {
    local wt=$1 g=(jako_wlasciciel git -C "$1") zmiany
    WT_GALAZ=""; WT_SERWER=""
    # Uszkodzony plik .git (repo główne przeniesione): git milczy, więc bez tego wyszedłby „zbędny”.
    if ! WT_REPO=$("${g[@]}" rev-parse --path-format=absolute --git-common-dir 2>/dev/null); then
        WT_STAN=w_toku; WT_OPIS=$(t 'git cannot read the repo, check by hand'); return
    fi
    WT_REPO=$(dirname "$WT_REPO")
    WT_GALAZ=$("${g[@]}" branch --show-current)
    # worktree remove --force kasuje też pliki ignorowane (.env, notatki), więc liczą się
    # jak zmiany, poza katalogami, które odtworzy build.
    if ! zmiany=$(z_gory zmiany_worktree "$wt"); then
        WT_STAN=w_toku; WT_OPIS=$(t 'git status does not work, check by hand'); return
    fi
    zmiany=$(grep -vE '^!! (.*/)?(node_modules|target|\.venv|venv|__pycache__|\.pytest_cache|\.mypy_cache|\.ruff_cache|dist|build|\.next|project/project)/?$' <<<"$zmiany")
    if grep -q '^[^!]' <<<"$zmiany"; then
        zmiany=$(grep -c '^[^!]' <<<"$zmiany")
        WT_STAN=zmiany; WT_OPIS=$(tn "$zmiany" '%d uncommitted change' '%d uncommitted changes' "$zmiany"); return
    fi
    # Same pliki ignorowane: git status ich nie pokazuje, więc opis je wymienia razem ze stanem
    # gałęzi i PR/MR, a worktree zostaje niezależnie od tego stanu. Gałąź w toku zostaje w toku,
    # bo krok 5 liczy takie worktree razem z innymi z otwartym PR/MR.
    if [ -n "$zmiany" ]; then
        zmiany=${zmiany//'!! '/}
        stan_galezi "$wt"
        [ "$WT_STAN" = zbedny ] && WT_STAN=zmiany
        WT_OPIS="$(t 'ignored files: %s' "${zmiany//$'\n'/ }"), $WT_OPIS"; return
    fi
    # Pliki innego właściciela (__pycache__ roota z kontenera): worktree remove skasowałby .git i padł
    # na nich, a pół katalogu bez .git zostałoby poza zasięgiem sweep.
    if [ -n "$(z_gory obce_pliki_worktree "$wt")" ]; then
        WT_STAN=zmiany; WT_OPIS=$(t 'files of another owner, e.g. root from a container'); return
    fi
    stan_galezi "$wt"
}
# lista_pr URL [GAŁĄŹ]: PR/MR repo z bieżącego katalogu (stan, gałąź, sha, numer), najwyżej 500 ostatnich;
# z GAŁĘZIĄ tylko jej, bo starszy PR wypada poza 500 (CYRBER 14.12.2026: lista od #4953, draft #4793).
lista_pr() {
    local strony p ostatnia=5
    if [[ $1 == *github.com* ]]; then
        jako_wlasciciel gh pr list --state all --limit 500 ${2:+--head "$2"} --json state,headRefName,headRefOid,number \
            --jq '.[] | [(.state | ascii_downcase), .headRefName, .headRefOid, "#\(.number)"] | @tsv'
    else
        # Awaria jednej strony daje niepełną listę i fałszywe „bez PR”, więc przerywa całość,
        # a awaria pierwszej (kod 2) to serwer, który nie odpowiada, więc reszta jego repo go nie pyta.
        [ -n "${2:-}" ] && ostatnia=1
        strony=$(for ((p = 1; p <= ostatnia; p++)); do jako_wlasciciel glab mr list --all -P 100 -p "$p" ${2:+--source-branch "$2"} -F json || exit $((p == 1 ? 2 : 1)); done) &&
            python3 -Ic 'import json,sys
s, i, d = sys.stdin.read(), 0, json.JSONDecoder()
while (i := s.find("[", i)) >= 0:
    lista, i = d.raw_decode(s, i)
    for m in lista:
        print(m["state"], m["source_branch"], m["sha"], "!%d" % m["iid"], sep="\t")' <<<"$strony"
    fi
}
adres_repo() { (cd "$1" && jako_wlasciciel git remote get-url origin 2>/dev/null); }
serwer_z_adresu() { sed -E 's#^[a-z+]+://##; s#^[^@/]*@##; s#[:/].*##' <<<"$1"; }
# pobierz_listy_pr REPO...: listy PR/MR do WT_PR, po osiem repo naraz (22.12.2026 po kolei trwało to 16,5 s).
# Serwer GitLaba, który jeszcze nie odpowiedział, dostaje najpierw jedno repo, żeby milczący czekał raz.
pobierz_listy_pr() {
    local repo url serwer plik kod kat n=0 dalej=()
    local -A teraz=() pytany=()
    for repo; do
        [ -z "${WT_PR[$repo]+x}" ] || continue
        url=$(adres_repo "$repo")
        [ -n "$url" ] || { WT_PR[$repo]=""; continue; }
        if [[ $url != *github.com* ]]; then
            serwer=$(serwer_z_adresu "$url")
            if [ -z "${WT_ODPOWIADA[$serwer]+x}${WT_MILCZY[$serwer]+x}" ]; then
                [ -z "${pytany[$serwer]+x}" ] || { dalej+=("$repo"); continue; }
                if serwer_odpowiada "$serwer"; then pytany[$serwer]=1; else WT_MILCZY[$serwer]=1; fi
            fi
            [ -z "${WT_MILCZY[$serwer]+x}" ] || { WT_PR[$repo]=""; continue; }
        fi
        teraz[$repo]=$url
    done
    [ ${#teraz[@]} -gt 0 ] || return 0
    kat=$(mktemp -d -t sweep-pr.XXXXXX)
    # Podpowłoka, bo wait nie może czekać na pętlę sudo, a do_logu potrzebuje niezmienionego $!.
    (for repo in "${!teraz[@]}"; do
        plik="$kat/${repo//\//%}"
        { (cd "$repo" && lista_pr "${teraz[$repo]}") >"$plik" 2>/dev/null; echo $? >"$plik.kod"; } &
        n=$((n + 1)); [ $((n % 8)) -ne 0 ] || wait
    done; wait)
    for repo in "${!teraz[@]}"; do
        plik="$kat/${repo//\//%}"; kod=$(<"$plik.kod"); WT_PR[$repo]=""
        if [[ ${teraz[$repo]} != *github.com* ]]; then
            serwer=$(serwer_z_adresu "${teraz[$repo]}")
            if [ "$kod" -eq 2 ]; then WT_MILCZY[$serwer]=1; else WT_ODPOWIADA[$serwer]=1; fi
        fi
        [ "$kod" -eq 0 ] || continue
        WT_PR[$repo]=$(<"$plik")
        jako_wlasciciel mkdir -p "$KATALOG_LOGOW/stan-pr"
        printf '%s\n' "${WT_PR[$repo]}" | do_pliku_wlasciciela "$KATALOG_LOGOW/stan-pr/${repo//\//%}"
    done
    rm -rf "$kat"
    [ ${#dalej[@]} -eq 0 ] || pobierz_listy_pr "${dalej[@]}"
}
# pobierz_listy_worktree WORKTREE...: listy PR/MR ich repo z góry, zanim pętla zapyta o każde osobno.
pobierz_listy_worktree() {
    local wt repo
    local -A repa=()
    for wt; do
        repo=$(jako_wlasciciel git -C "$wt" rev-parse --path-format=absolute --git-common-dir 2>/dev/null) && repa[$(dirname "$repo")]=1
    done
    pobierz_listy_pr "${!repa[@]}"
}
# Stan czystego worktree z gałęzi i PR/MR: zbędny tylko po scaleniu, gdy HEAD jest głową PR/MR
# albo jej przodkiem (wcześniejsza wersja po force-pushu z innego miejsca), albo z odłączonym HEAD,
# którego commity są na remote.
stan_galezi() {
    local g=(jako_wlasciciel git -C "$1") wiersz stan sha nr url serwer lista
    if [ -z "$WT_GALAZ" ]; then
        # Świeży `worktree add --detach` to zwykle początek pracy w innym oknie.
        if [ -n "$(find "$("${g[@]}" rev-parse --path-format=absolute --git-path HEAD)" -mmin -2880)" ]; then
            WT_STAN=w_toku; WT_OPIS=$(t 'detached HEAD from the last 2 days')
        elif [ -z "$("${g[@]}" log --oneline -1 HEAD --not --remotes)" ]; then
            WT_STAN=zbedny; WT_OPIS=$(t 'commits on the remote')
        else
            WT_STAN=w_toku; WT_OPIS=$(t 'commits only local')
        fi
        return
    fi
    url=$(adres_repo "$WT_REPO"); serwer=$(serwer_z_adresu "$url")
    lista="$KATALOG_LOGOW/stan-pr/${WT_REPO//\//%}"
    pobierz_listy_pr "$WT_REPO"
    [ -n "$serwer" ] && [ -n "${WT_MILCZY[$serwer]+x}" ] && WT_SERWER=$serwer
    wiersz=$(awk -F'\t' -v b="$WT_GALAZ" '$2 == b' <<<"${WT_PR[$WT_REPO]}" | head -1)
    [ -z "$wiersz" ] && [ -n "${WT_PR[$WT_REPO]}" ] &&
        wiersz=$(cd "$WT_REPO" && lista_pr "$url" "$WT_GALAZ" 2>/dev/null | awk -F'\t' -v b="$WT_GALAZ" '$2 == b' | head -1)
    IFS=$'\t' read -r stan _ sha nr <<<"$wiersz"
    if [ -z "${WT_PR[$WT_REPO]}" ]; then
        WT_STAN=w_toku; WT_OPIS=$(t 'PR state unknown')
        # Stara lista tylko opisuje: scalenie z niej nie usuwa worktree.
        # Plik leży w ~, więc pod pkexec czyta go właściciel: dowiązanie nie odsłoni pliku roota.
        [ -n "$WT_SERWER" ] && jako_wlasciciel test -f "$lista" &&
            IFS=$'\t' read -r stan _ _ nr < <(jako_wlasciciel awk -F'\t' -v b="$WT_GALAZ" '$2 == b' "$lista" | head -1) && [ -n "$stan" ] &&
            WT_OPIS="$(if [ "$stan" = merged ]; then t '%s merged' "$nr"; else echo "$nr ${stan/opened/open}"; fi) $(t '(state from %s)' "$(jako_wlasciciel date -r "$lista" +%d.%m)")"
    elif [ "$stan" = merged ] && "${g[@]}" merge-base --is-ancestor HEAD "$sha" 2>/dev/null; then
        WT_STAN=zbedny; WT_OPIS=$(t '%s merged' "$nr")
    elif [ "$stan" = merged ]; then
        WT_STAN=w_toku; WT_OPIS="$(t '%s merged' "$nr")$(t ', but HEAD differs from the PR')"
    elif [ -n "$stan" ]; then
        WT_STAN=w_toku; WT_OPIS="$nr ${stan/opened/open}"
    else
        WT_STAN=w_toku; WT_OPIS=$(t 'no PR')
    fi
}

# Usuwa zbędne worktree, chyba że jakiś proces ma w nim katalog roboczy.
czysc_worktree() {
    local wt pliki zajete ile=0 bajty=0 rozmiar lista="" wszystkie
    zajete=$(for p in /proc/[0-9]*; do readlink "$p/cwd"; done 2>/dev/null | sort -u)
    wszystkie=$(lista_worktree)
    sprawdz_pliki_worktree $wszystkie
    pobierz_listy_worktree $wszystkie
    pliki=$WT_PLIKI
    for wt in $wszystkie; do
        [ -d "$wt" ] || continue
        stan_worktree "$wt"
        [ "$WT_STAN" = zbedny ] || continue
        # Od sprawdzenia z góry mogły dojść pliki, a usunięcia nie da się cofnąć, więc przed nim stan jest liczony od nowa.
        WT_PLIKI=""; stan_worktree "$wt"; WT_PLIKI=$pliki
        [ "$WT_STAN" = zbedny ] || continue
        grep -q -e "^$wt\$" -e "^$wt/" <<<"$zajete" && continue
        rozmiar=$(du -sb "$wt" 2>/dev/null | cut -f1)
        if [ "${PLAN:-0}" -eq 1 ]; then
            PLAN_BAJTY=$((PLAN_BAJTY + ${rozmiar:-0}))
            lista+="      ${wt/#$HOME/\~} ($WT_OPIS)"$'\n'
            ile=$((ile + 1)); bajty=$((bajty + ${rozmiar:-0}))
        elif git -C "$WT_REPO" worktree remove --force "$wt" 2>>"$LOG"; then
            [ -n "$WT_GALAZ" ] && git -C "$WT_REPO" branch -D "$WT_GALAZ" >/dev/null 2>&1
            lista+="      ${wt/#$HOME/\~} ($WT_OPIS)"$'\n'
            ile=$((ile + 1)); bajty=$((bajty + ${rozmiar:-0}))
        else
            blad "git worktree remove $wt"
        fi
    done
    [ "$ile" -gt 0 ] && pozycja "✕" "worktree" "$(tn "$ile" '%d merged directory (%s)' '%d merged directories (%s)' "$ile" "$(czytelnie "$bajty")")"
    printf '%s' "$lista" | tylko_do_logu
    rm -rf "$pliki"; WT_PLIKI=""
    WORKTREE_ZWOLNIONE=$bajty
    return 0
}

# Migawka post zamyka parę z kroku 1; bez migawki pre (brak snappera) nie ma czego zamykać.
migawka_post() {
    [ -n "${MIGAWKA_PRE:-}" ] || return 0
    if MIGAWKA_POST=$(sudo snapper -c root create -t post --pre-number "$MIGAWKA_PRE" -p \
        --cleanup-algorithm number -d "sweep $(date '+%F %H:%M')"); then
        pokaz "-- $(t 'post snapshot no. %s' "$MIGAWKA_POST")"
    else
        MIGAWKA_POST=""
        blad "$(t 'post snapshot')"
    fi
}

# Miejsce zajęte przez to, co krok 3 czyści. df tego nie pokaże od razu: migawki snappera / i /home
# trzymają usunięte pliki do wygaśnięcia (20.10.2026 cargo-cache zwolnił 1,2 GB, df: zero).
# Bez .cache/libdnf5: `dnf -C` w krokach 4 i 5 odtwarzał go w tej samej minucie, więc każdy przebieg
# meldował 220-310 MB „zwolnione”, których nie było (16.11.2026).
SPRZATANE_KATALOGI=(.cache/thumbnails .cache/uv .cache/pip .npm/_cacache .npm/_npx .cargo/registry .cargo/git
    .local/share/uv/python)
rozmiar_sprzatanych() {
    local kat=() k
    for k in "${SPRZATANE_KATALOGI[@]}"; do [ -d "$HOME/$k" ] && kat+=("$HOME/$k"); done
    { du -sb "${kat[@]}" 2>/dev/null; sudo -n du -sb /var/log/journal /var/lib/systemd/coredump 2>/dev/null; } |
        awk '{ s += $1 } END { print s + 0 }'
}

# Krok 3: zbędne pakiety, migawka post, pamięć podręczna, stare logi, zrzuty awarii i śmieci Dockera.
usun_nieuzywane_flatpaki() {
    local flatpaki ile
    command -v flatpak >/dev/null || return 0
    # flatpak nie ma próby na sucho dla nieużywanych środowisk.
    [ "${PLAN:-0}" -eq 1 ] && { NIE_W_PLANIE+=("flatpak uninstall --unused"); return 0; }
    pokaz "-- flatpak uninstall --unused"
    flatpaki=$(flatpak list --columns=ref 2>/dev/null | grep -c .)
    flatpak uninstall --unused -y || blad "flatpak uninstall --unused"
    ile=$(( flatpaki - $(flatpak list --columns=ref 2>/dev/null | grep -c .) ))
    if [ "$ile" -gt 0 ]; then pozycja "✕" "flatpak" "$(tn "$ile" '%d unused package' '%d unused packages' "$ile")"; else pozycja "✓" "flatpak" "$(t 'nothing unused')"; fi
}

sprzatanie() {
    local przed po zysk pliki_przed pliki_po transakcja zmiany dziennik ile bajty rozmiary CZASY=() t
    t=$EPOCHREALTIME
    przed=$(wolne_miejsce)
    pliki_przed=$(rozmiar_sprzatanych)
    rozmiary=$(( ${EPOCHREALTIME//[.,]/} - ${t//[.,]/} ))
    t=$EPOCHREALTIME
    # Wynik dnf i flatpaka widać tylko na ekranie, więc do logu idzie lista usuniętych pakietów.
    NIE_W_PLANIE=()
    if [ "${PLAN:-0}" -eq 1 ]; then pokaz "-- dnf autoremove --assumeno $(t '(dnf stops before the transaction)')"; else pokaz "-- dnf autoremove"; fi
    transakcja=$(ostatnia_transakcja_dnf)
    if [ "${PLAN:-0}" -eq 1 ]; then
        # dnf przerywa transakcję kodem 1 i sam podaje zwalniane miejsce.
        sudo dnf autoremove --assumeno
    elif ! sudo_z_pytaniem dnf autoremove "${TAK[@]}"; then
        blad "dnf autoremove"
    elif [ "$(ostatnia_transakcja_dnf)" != "$transakcja" ]; then
        zmiany=$(dnf history info "$(ostatnia_transakcja_dnf)" 2>/dev/null | awk '$1 == "Remove" {print "      " $2}')
        pozycja "✕" "dnf autoremove" "$(tn "$(grep -c . <<<"$zmiany")" '%d package without dependents' '%d packages without dependents' "$(grep -c . <<<"$zmiany")")"
        echo "$zmiany" >>"$LOG"
    else
        pozycja "✓" "dnf autoremove" "$(t 'nothing unneeded')"
    fi
    # Dalej sweep nie zmienia już pakietów, więc krok 4 zastanie gotowy wynik.
    [ "${PLAN:-0}" -eq 1 ] || w_tle dnf-check problemy_dnf
    odmierz dnf "$t"; t=$EPOCHREALTIME
    usun_nieuzywane_flatpaki
    odmierz flatpak "$t"; t=$EPOCHREALTIME
    migawka_post
    odmierz "$(t snapshot)" "$t"; t=$EPOCHREALTIME

    pokaz "-- $(t 'system journal, crash dumps and thumbnails older than 2 weeks')"
    if [ "${PLAN:-0}" -eq 1 ]; then
        # --vacuum-time usuwa archiwalne pliki dziennika, których wpisy są starsze niż 2 tygodnie.
        read -r _ dziennik < <(PRZEZ_SUDO=sudo usun_pliki /var/log/journal -name '*@*.journal*' -mtime +14)
        PLAN_BAJTY=$((PLAN_BAJTY + dziennik))
    else
        dziennik=$(sudo -n du -sb /var/log/journal 2>/dev/null | cut -f1)
        sudo journalctl --vacuum-time=2weeks -q 2>/dev/null
        po=$(sudo -n du -sb /var/log/journal 2>/dev/null | cut -f1)
        dziennik=$(( ${dziennik:-0} - ${po:-0} ))
    fi
    if [ "$dziennik" -ge 1048576 ]; then pozycja "✕" "$(t 'system journal')" "$(t '%s older than 2 weeks' "$(czytelnie "$dziennik")")"; else pozycja "✓" "$(t 'system journal')" "$(t 'nothing older than 2 weeks')"; fi
    read -r ile bajty < <(PRZEZ_SUDO=sudo usun_pliki /var/lib/systemd/coredump -mtime +14); PLAN_BAJTY=$((PLAN_BAJTY + bajty))
    [ "$ile" -gt 0 ] && pozycja "✕" "$(t 'crash dumps')" "$(czytelnie "$bajty") · $(tn "$ile" '%d file older than 2 weeks' '%d files older than 2 weeks' "$ile")"
    # Miniatury nieoglądane od miesiąca; świeże zostają, żeby Nautilus nie generował ich od nowa.
    read -r ile bajty < <(usun_pliki "$HOME/.cache/thumbnails" -atime +30); PLAN_BAJTY=$((PLAN_BAJTY + bajty))
    [ "$ile" -gt 0 ] && pozycja "✕" "$(t thumbnails)" "$(czytelnie "$bajty") · $(tn "$ile" '%d file not viewed for 30 days' '%d files not viewed for 30 days' "$ile")"
    odmierz "$(t journal)" "$t"; t=$EPOCHREALTIME
    cicho uv uv cache prune
    cicho npm npm cache verify
    # Rejestr cargo trzymał 1 GB rozpakowanych źródeł (20.10.2026); autoclean zostawia archiwa,
    # więc kolejna kompilacja nie pobiera ich od nowa.
    cicho cargo-cache cargo-cache --autoclean
    naglowek "-- $(t 'npx and pip cache unused for 30 days')"
    czysc_npx
    # pip nie ma przycinania po wieku; wheel nieużyty od miesiąca pobierze się w razie potrzeby.
    read -r ile bajty < <(usun_pliki "$HOME/.cache/pip" -atime +30); PLAN_BAJTY=$((PLAN_BAJTY + bajty))
    [ "$ile" -gt 0 ] && pozycja "✕" "$(t 'pip cache')" "$(czytelnie "$bajty") · $(tn "$ile" '%d file unused for 30 days' '%d files unused for 30 days' "$ile")"
    odmierz "$(t caches)" "$t"; t=$EPOCHREALTIME
    # Pełny przebieg pokazuje nagłówek od razu, bo wtyczki piszą pod nim własne wiersze.
    if [ "${PLAN:-0}" -eq 1 ]; then naglowek "-- $(t 'old program versions')"; else pokaz "-- $(t 'old program versions')"; fi
    if [ "${PLAN:-0}" -eq 1 ]; then
        wtyczki eval 'declare -F wtyczka_sprzatanie >/dev/null && NIE_W_PLANIE+=("$NAZWA")'
    else
        wtyczki hak_wtyczki wtyczka_sprzatanie
    fi
    czysc_pythony_uv
    czysc_kopie_sweep
    czysc_klucze_i_repo
    odmierz "$(t 'old versions')" "$t"; t=$EPOCHREALTIME
    czysc_worktree
    odmierz worktree "$t"; t=$EPOCHREALTIME
    pokaz "-- $(t 'hygiene: leftovers without a program and unchanged for %s days' "$HIGIENA_DNI")"
    czysc_pozostalosci
    if [ "$HIGIENA_KWARANTANNA" -gt 0 ] && [ "${PLAN:-0}" -eq 1 ]; then
        wynik ok Higiena "$(tn "$HIGIENA_KWARANTANNA" '%d item would go to quarantine (%s)' '%d items would go to quarantine (%s)' "$HIGIENA_KWARANTANNA" "$(czytelnie "$HIGIENA_BAJTY")")"
    elif [ "$HIGIENA_KWARANTANNA" -gt 0 ]; then
        wynik ok Higiena "$(tn "$HIGIENA_KWARANTANNA" '%d item to quarantine (%s), sweep --quarantine' '%d items to quarantine (%s), sweep --quarantine' "$HIGIENA_KWARANTANNA" "$(czytelnie "$HIGIENA_BAJTY")")"
    elif [ "$HIGIENA_BAJTY" -gt 0 ]; then
        wynik ok Higiena "$(t 'old cache and dead links removed (%s)' "$(czytelnie "$HIGIENA_BAJTY")")"
    else
        wynik ok Higiena "$(t 'no leftovers unused for %s days' "$HIGIENA_DNI")"
    fi
    odmierz "$(t hygiene)" "$t"; t=$EPOCHREALTIME
    pokaz "-- Docker: $(t 'anonymous volumes after tests and old build cache')"
    czysc_docker
    odmierz docker "$t"; t=$EPOCHREALTIME
    if [ "${PLAN:-0}" -eq 1 ]; then
        [ ${#NIE_W_PLANIE[@]} -gt 0 ] && pokaz "-- $(t 'not in the plan: %s' "$(printf '%s, ' "${NIE_W_PLANIE[@]}" | sed 's/, $//')")"
        wynik ok Sprzątanie "$(t 'about %s to free, without packages' "$(czytelnie "$PLAN_BAJTY")")"
        return 0
    fi

    po=$(wolne_miejsce)
    # Wolumeny Dockera i worktree leżą poza katalogami z rozmiar_sprzatanych, więc liczymy je osobno.
    pliki_po=$(( $(rozmiar_sprzatanych) - DOCKER_ZWOLNIONE - WORKTREE_ZWOLNIONE ))
    # Rozmiar katalogów (du) liczy się na początku i na końcu kroku; odmierz dostaje start cofnięty o pierwszy pomiar.
    odmierz "$(t sizes)" "$(( ${t//[.,]/} - rozmiary ))"
    zapisz "-- $(t 'Step time: %s' "$(printf '%s, ' "${CZASY[@]}" | sed 's/, $//')")"
    # Pakiety (autoremove, flatpak) widać w df, pamięć podręczną w rozmiarze katalogów; bierzemy więcej.
    zysk=$(( po - przed > pliki_przed - pliki_po ? po - przed : pliki_przed - pliki_po ))
    if [ "$zysk" -ge 1048576 ]; then
        wynik ok Sprzątanie "$(t 'freed %s' "$(czytelnie "$zysk")")$([ $((po - przed)) -lt $((zysk / 2)) ] && t ' (df shows it after the snapshots expire)')"
    else
        wynik ok Sprzątanie "$(t 'nothing to remove')"
    fi
}
