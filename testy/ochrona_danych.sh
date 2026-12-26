#!/bin/bash
# Testy punktów 1-5 przeglądu sweep. Każdy przypadek w osobnym bash, w sztucznym HOME tam,
# gdzie kod coś przenosi lub kasuje.
L=$(cd "$(dirname "$0")/.." && pwd); S=$(mktemp -d -t sweep-test.XXXXXX); trap 'rm -rf "$S"' EXIT; wynik=0
. "$L/testy/jezyk.sh"
# Konfiguracja i wtyczki z prawdziwego ~ nie mogą trafić do testów.
export XDG_CONFIG_HOME="$S/config"
zaladuj='unset GITHUB_TOKEN; export LOG=$T/log KATALOG_LOGOW=$T; set -u; for m in '"$L"'/*.sh; do . "$m"; done; sudo() { :; }'
ok() { echo "OK   $1"; }; zle() { echo "FAIL $1"; wynik=1; }
nowy() { T=$(mktemp -d "$S/t.XXXX"); export T; }

# 1. Pobranie klucza przez https pada: żaden klucz nie może trafić do usunięcia.
nowy; out=$(bash -c "$zaladuj; curl() { return 7; }; STARE_KLUCZE=(); raport_kluczy_i_repo >/dev/null 2>&1; echo \${#STARE_KLUCZE[@]}")
[ "$out" = 0 ] && ok "1 klucze: awaria https nie usuwa kluczy" || zle "1 klucze: do usunięcia $out kluczy przy awarii https"

# 2. Stary cache idzie do kwarantanny, a cache z WYJATKI_HIGIENY (stan innych projektów) zostaje.
nowy; mkdir -p "$T/home/.cache/stary" "$T/home/.cache/projekt-a" "$T/home/.cache/projekt-b"
touch -d '120 days ago' "$T"/home/.cache/*/ "$T/home/.cache"/*
out=$(HOME=$T/home KWARANTANNA=$T/kw bash -c "$zaladuj; WYJATKI_HIGIENY=(projekt-a 'projekt-*'); czysc_pozostalosci" 2>&1)
[ -n "$(find "$T/kw" -path '*.cache/stary' 2>/dev/null)" ] && ok "2a cache: stary w kwarantannie" || zle "2a cache: stary nie trafił do kwarantanny"
[ -d "$T/home/.cache/projekt-a" ] && [ -d "$T/home/.cache/projekt-b" ] && ok "2b cache: wyjątki zostały" || zle "2b cache: zniknął cache z WYJATKI_HIGIENY"

# 3. flatpak list pada: ~/.var/app nie trafia do kwarantanny.
nowy; mkdir -p "$T/home/.var/app/org.example.App"; touch -d '120 days ago' "$T/home/.var/app/org.example.App"
out=$(HOME=$T/home KWARANTANNA=$T/kw bash -c "$zaladuj; flatpak() { return 1; }; czysc_pozostalosci" 2>&1)
[ -d "$T/home/.var/app/org.example.App" ] && ok "3 flatpak: awaria listy nie rusza danych" || zle "3 flatpak: dane trafiły do kwarantanny przy awarii flatpak list"

# 4. Worktree z odłączonym HEAD i commitami na remote.
nowy; git init -q --bare "$T/remote.git"; git clone -q "$T/remote.git" "$T/repo" 2>/dev/null
git -C "$T/repo" -c user.name=t -c user.email=t@t commit -q --allow-empty -m init
printf 'notatki.md\nnode_modules/\n' >"$T/repo/.gitignore"; git -C "$T/repo" add .gitignore
git -C "$T/repo" -c user.name=t -c user.email=t@t commit -q -m ign; git -C "$T/repo" push -q origin HEAD 2>/dev/null
git -C "$T/repo" worktree add -q --detach "$T/wt" HEAD 2>/dev/null
stan() { bash -c "$zaladuj; stan_worktree '$T/wt'; echo \$WT_STAN"; }
[ "$(stan)" != zbedny ] && ok "4a worktree: świeży odłączony HEAD zostaje" || zle "4a worktree: świeży odłączony HEAD uznany za zbędny"
touch -d '3 days ago' "$(git -C "$T/wt" rev-parse --path-format=absolute --git-path HEAD)"
[ "$(stan)" = zbedny ] && ok "4b worktree: stary pusty odłączony HEAD zbędny" || zle "4b worktree: stary pusty worktree nie jest zbędny"
# 4b2. Pliki innego właściciela (np. __pycache__ roota z kontenera): worktree remove skasowałby .git
#      i padł na nich, zostawiając pół katalogu, którego sweep już nie widzi. Atrapa id udaje obcego.
out=$(bash -c "$zaladuj; id() { if [ \"\$*\" = -u ]; then echo 99999; else command id \"\$@\"; fi; }; stan_worktree '$T/wt'; echo \"\$WT_STAN|\$WT_OPIS\"")
[ "${out%%|*}" = zmiany ] && ok "4b2 worktree: pliki obcego właściciela blokują usunięcie" || zle "4b2 worktree: $out"
mkdir "$T/wt/node_modules"; touch "$T/wt/node_modules/x"
[ "$(stan)" = zbedny ] && ok "4c worktree: node_modules nie blokuje" || zle "4c worktree: node_modules zablokował sprzątanie"
# 4c2. node_modules jako dowiązanie (biddesk-wt, 21.12.2026) git podaje bez końcowego „/”.
rm -r "$T/wt/node_modules"; ln -s "$T/repo" "$T/wt/node_modules"; echo node_modules >>"$T/repo/.git/info/exclude"
[ "$(stan)" = zbedny ] && ok "4c2 worktree: dowiązanie node_modules nie blokuje" || zle "4c2 worktree: dowiązanie node_modules zablokowało sprzątanie"
rm "$T/wt/node_modules"
echo plan >"$T/wt/notatki.md"
[ "$(stan)" != zbedny ] && ok "4d worktree: ignorowana notatka chroni" || zle "4d worktree: ignorowana notatka zniknęłaby"
# 4d2. Same pliki ignorowane raport nazywa po imieniu, a nie „niezacommitowaną zmianą”, której
#      git status nie pokazuje (~/Work/.wt-qarun z qa/.auth/, 1.12.2026).
out=$(bash -c "$zaladuj; stan_worktree '$T/wt'; echo \"\$WT_OPIS\"")
grep -q 'notatki.md' <<<"$out" && ! grep -qiE 'uncommitted|niezacommit' <<<"$out" && ok "4d2 worktree: opis wymienia pliki ignorowane" || zle "4d2 worktree: $out"
# 4d4. Przy samych plikach ignorowanych opis podaje też stan gałęzi i PR/MR, a worktree nadal
#      zostaje (~/Work/.wt-qarun z otwartym !320 wyglądał na porzucony, 1.12.2026).
out=$(bash -c "$zaladuj; stan_worktree '$T/wt'; echo \"\$WT_STAN|\$WT_OPIS\"")
[ "${out%%|*}" = zmiany ] && grep -q 'notatki.md.*commity na remote' <<<"$out" && ok "4d4 worktree: pliki ignorowane ze stanem gałęzi" || zle "4d4 worktree: $out"
echo zmiana >"$T/wt/nowy.txt"
out=$(bash -c "$zaladuj; stan_worktree '$T/wt'; echo \"\$WT_OPIS\"")
grep -qiE 'uncommitted|niezacommit' <<<"$out" && ok "4d3 worktree: prawdziwa zmiana to niezacommitowana zmiana" || zle "4d3 worktree: $out"
rm "$T/wt/nowy.txt"
# 4d5. Pliki ignorowane przy gałęzi w toku zostawiają stan „w toku”: stan „zmiany” wyrzucał worktree
#      z otwartym MR poza grupę serwera bez odpowiedzi i krok 5 liczył go do sprawdzenia (21.12.2026).
touch "$(git -C "$T/wt" rev-parse --path-format=absolute --git-path HEAD)"
[ "$(stan)" = w_toku ] && ok "4d5 worktree: pliki ignorowane przy pracy w toku" || zle "4d5 worktree: $(stan)"
touch -d '3 days ago' "$(git -C "$T/wt" rev-parse --path-format=absolute --git-path HEAD)"
rm "$T/wt/notatki.md"; echo zepsuty >"$(git -C "$T/wt" rev-parse --path-format=absolute --git-path index)"
[ "$(stan)" != zbedny ] && ok "4e worktree: uszkodzony index nie daje zbędnego" || zle "4e worktree: uszkodzony index dał zbędny"

# 4f. Własne katalogi skryptu (~/.config/cyrber-sweep, ~/.local/share/cyrber-sweep) to nie sieroty.
nowy; mkdir -p "$T/home/.config/cyrber-sweep" "$T/home/.local/share/cyrber-sweep" "$T/home/.config/obcy-program"
out=$(HOME=$T/home bash -c "$zaladuj; osierocone_katalogi")
! grep -q cyrber-sweep <<<"$out" && grep -q obcy-program <<<"$out" && ok "4f własne katalogi nie są sierotami" || zle "4f własne katalogi uznane za sieroty: $out"
# 4f2. Katalog z ~/.local/share, który ma odpowiednik w /usr/share, to dane systemu, a nie programu
#      (17.12.2026 ~/.local/share/dbus-1 z zamaskowaną usługą D-Bus czekał na kwarantannę).
#      /usr/share/pkgconfig należy do pakietu filesystem, więc jest też w kontenerze CI.
nowy; mkdir -p "$T/home/.local/share/pkgconfig" "$T/home/.local/share/obcy-program"
out=$(HOME=$T/home bash -c "$zaladuj; osierocone_katalogi")
! grep -q pkgconfig <<<"$out" && grep -q obcy-program <<<"$out" && ok "4f2 odpowiednik w /usr/share to nie sierota" || zle "4f2: $out"

# 4g. Jedna strona glab mr list pada: niepełna lista MR-ów to stan nieznany, a nie „bez PR”
#     (sweep 03.12.2026 08:45 podał 17 worktree SOAR bez MR, choć !328 istniał).
nowy; git init -q "$T/repo"; git -C "$T/repo" -c user.name=t -c user.email=t@t commit -q --allow-empty -m a
git -C "$T/repo" remote add origin https://gitlab.example.com/grupa/repo.git; git -C "$T/repo" worktree add -q -b zadanie "$T/wt" 2>/dev/null
out=$(bash -c "$zaladuj; serwer_odpowiada() { :; }; glab() { case \"\$*\" in *'-p 1 '*) echo '[{\"state\":\"merged\",\"source_branch\":\"inna\",\"sha\":\"0\",\"iid\":1}]' ;; *) return 1 ;; esac; }
    stan_worktree '$T/wt'; echo \"\$WT_STAN|\$WT_OPIS\"")
grep -qxE 'w_toku\|(stan PR nieznany|PR state unknown)' <<<"$out" && ok "4g worktree: awaria strony glab to stan nieznany" || zle "4g worktree: $out"

# 4h. Serwer GitLaba nie odpowiada (EMCA bez VPN, 06.12.2026: 44 s na repo, krok 3 czekał 282 s):
#     glab rusza raz na serwer, a raport worktree zamiast wiersza na każdy pokazuje jeden z nazwą serwera.
nowy; for r in a b; do git init -q "$T/$r"; git -C "$T/$r" -c user.name=t -c user.email=t@t commit -q --allow-empty -m a
    git -C "$T/$r" remote add origin "https://gitlab.example.com/grupa/$r.git"; git -C "$T/$r" worktree add -q -b zadanie-$r "$T/wt-$r" 2>/dev/null; done
out=$(bash -c "$zaladuj; serwer_odpowiada() { :; }; glab() { echo x >>'$T/glab'; return 1; }; lista_worktree() { printf '%s\\n' '$T/wt-a' '$T/wt-b'; }; raport_worktree" 2>&1)
[ "$(wc -l <"$T/glab")" = 1 ] && [ "$(grep -c gitlab.example.com <<<"$out")" = 1 ] && ! grep -q wt-a <<<"$out" &&
    ok "4h worktree: niedostępny GitLab pytany raz, jeden wiersz" || zle "4h worktree: glab $(wc -l <"$T/glab")×: $out"

# 4i. Port 443 serwera nie odpowiada w 3 s: glab nie rusza wcale (bez VPN czekał 44 s, 14.12.2026
#     „stare wersje” trwały 56 s).
nowy; git init -q "$T/repo"; git -C "$T/repo" -c user.name=t -c user.email=t@t commit -q --allow-empty -m a
git -C "$T/repo" remote add origin https://gitlab.example.com/grupa/repo.git; git -C "$T/repo" worktree add -q -b zadanie "$T/wt" 2>/dev/null
out=$(bash -c "$zaladuj; serwer_odpowiada() { return 1; }; glab() { echo x >>'$T/glab'; }; stan_worktree '$T/wt'; echo \"\$WT_STAN|\$WT_SERWER\"")
[ ! -e "$T/glab" ] && [ "$out" = "w_toku|gitlab.example.com" ] && ok "4i worktree: niedostępny port bez glab" || zle "4i worktree: glab $([ -e "$T/glab" ] && echo wołany): $out"
# 4j. Bez VPN opis bierze stan MR z ostatniego przebiegu z odpowiedzią serwera, ale scalony MR ze
#     starej listy nie usuwa worktree (14.12.2026: 69 worktree „stan PR nieznany”, dzień wcześniej !N open).
glowa=$(git -C "$T/wt" rev-parse HEAD)
bash -c "$zaladuj; serwer_odpowiada() { :; }; glab() { [[ \$* == *'-p 1 '* ]] && echo '[{\"state\":\"merged\",\"source_branch\":\"zadanie\",\"sha\":\"$glowa\",\"iid\":7}]' || echo '[]'; }; stan_worktree '$T/wt'" >/dev/null
out=$(bash -c "$zaladuj; serwer_odpowiada() { return 1; }; stan_worktree '$T/wt'; echo \"\$WT_STAN|\$WT_OPIS\"")
grep -qE "^w_toku\|!7 (scalony|merged) \((stan z|state from) $(date +%d.%m)\)$" <<<"$out" && ok "4j worktree: stan MR z poprzedniego przebiegu bez usuwania" || zle "4j worktree: $out"
# 4k. Wiersz kroku 5 dla milczącego serwera mówi, że log ma stan z ostatniego połączenia, gdy każdy
#     worktree go ma (14.12.2026 wiersz dalej mówił „stan MR nieznany”).
out=$(bash -c "$zaladuj; serwer_odpowiada() { return 1; }; lista_worktree() { echo '$T/wt'; }; raport_worktree" 2>&1)
grep -qE 'gitlab.example.com: .*(z ostatniego połączenia|from the last connection)' <<<"$out" && ok "4k worktree: wiersz serwera ze stanem z ostatniego połączenia" || zle "4k worktree: $out"
rm -rf "$T/stan-pr"
out=$(bash -c "$zaladuj; serwer_odpowiada() { return 1; }; lista_worktree() { echo '$T/wt'; }; raport_worktree" 2>&1)
grep -qE 'gitlab.example.com: .*(stan MR nieznany|MR state unknown)' <<<"$out" && ok "4k2 worktree: bez zapisanej listy stan nieznany" || zle "4k2 worktree: $out"

# 4l. PR starszy niż 500 ostatnich: lista repo go nie ma, więc sweep pyta o samą gałąź
#     (14.12.2026 ~/cyrber-wt-4750 „bez PR”, a draft #4793 był otwarty; lista zaczynała się od #4953).
nowy; git init -q "$T/repo"; git -C "$T/repo" -c user.name=t -c user.email=t@t commit -q --allow-empty -m a
git -C "$T/repo" remote add origin https://github.com/grupa/repo.git; git -C "$T/repo" worktree add -q -b stara "$T/wt" 2>/dev/null
out=$(bash -c "$zaladuj; gh() { case \"\$*\" in *'--head stara'*) printf 'open\tstara\tx\t#4793\n' ;; *) printf 'open\tinna\tx\t#5000\n' ;; esac; }
    stan_worktree '$T/wt'; echo \"\$WT_STAN|\$WT_OPIS\"")
[ "$out" = "w_toku|#4793 open" ] && ok "4l worktree: stary PR znaleziony po gałęzi" || zle "4l worktree: $out"
git -C "$T/repo" remote set-url origin https://gitlab.example.com/grupa/repo.git
out=$(bash -c "$zaladuj; serwer_odpowiada() { :; }; glab() { case \"\$*\" in *'--source-branch stara'*) echo '[{\"state\":\"opened\",\"source_branch\":\"stara\",\"sha\":\"x\",\"iid\":12}]' ;; *'-p 1 '*) echo '[{\"state\":\"merged\",\"source_branch\":\"inna\",\"sha\":\"0\",\"iid\":1}]' ;; *) echo '[]' ;; esac; }
    stan_worktree '$T/wt'; echo \"\$WT_STAN|\$WT_OPIS\"")
[ "$out" = "w_toku|!12 open" ] && ok "4l2 worktree: stary MR znaleziony po gałęzi" || zle "4l2 worktree: $out"

# 4m. HEAD to wcześniejsza wersja scalonego PR-a (po squashu albo force-pushu z innego miejsca,
#     22.12.2026 ~/Work/.wt-663-cl): wszystkie jego commity są w PR-ze, więc worktree jest zbędny,
#     a commit spoza PR-a zostawia go w toku.
nowy; git init -q "$T/repo"; git -C "$T/repo" -c user.name=t -c user.email=t@t commit -q --allow-empty -m a
git -C "$T/repo" remote add origin https://github.com/grupa/repo.git; git -C "$T/repo" worktree add -q -b zadanie "$T/wt" 2>/dev/null
git -C "$T/wt" -c user.name=t -c user.email=t@t commit -q --allow-empty -m b
git -C "$T/wt" -c user.name=t -c user.email=t@t commit -q --allow-empty -m c; glowa=$(git -C "$T/wt" rev-parse HEAD); git -C "$T/wt" reset -q --hard HEAD~1
stan="gh() { printf 'merged\tzadanie\t%s\t#8\n' $glowa; }; stan_worktree '$T/wt'; echo \"\$WT_STAN|\$WT_OPIS\""
out=$(bash -c "$zaladuj; $stan")
[ "${out%%|*}" = zbedny ] && ok "4m worktree: wcześniejsza wersja scalonego PR-a zbędna" || zle "4m worktree: $out"
git -C "$T/wt" -c user.name=t -c user.email=t@t commit -q --allow-empty -m lokalny
out=$(bash -c "$zaladuj; $stan")
[ "${out%%|*}" = w_toku ] && ok "4m2 worktree: commit spoza scalonego PR-a zostaje" || zle "4m2 worktree: $out"

# 4n. Listy PR/MR kilku repo idą równolegle (22.12.2026: 10 repo po kolei to 16,5 z 22 s sprawdzania
#     worktree), a każde repo dostaje swoją. Atrapa gh śpi 1 s, więc cztery repo po kolei to ponad 4 s.
nowy; for r in 1 2 3 4; do git init -q "$T/r$r"; git -C "$T/r$r" -c user.name=t -c user.email=t@t commit -q --allow-empty -m a
    git -C "$T/r$r" remote add origin "https://github.com/grupa/r$r.git"; git -C "$T/r$r" worktree add -q -b zadanie "$T/wt-$r" 2>/dev/null; done
od=${EPOCHREALTIME//[.,]/}
out=$(bash -c "$zaladuj; gh() { sleep 1; printf 'open\tzadanie\tx\t#%s\n' \"\${PWD##*/r}\"; }; lista_worktree() { printf '%s\\n' $T/wt-{1..4}; }
    raport_worktree >/dev/null; for r in 1 2 3 4; do stan_worktree $T/wt-\$r; echo \"\$WT_OPIS\"; done" 2>&1)
czas=$(( (${EPOCHREALTIME//[.,]/} - od) / 1000 ))
[ "$out" = $'#1 open\n#2 open\n#3 open\n#4 open' ] && [ "$czas" -lt 3000 ] && ok "4n worktree: listy PR kilku repo równolegle" || zle "4n worktree ($czas ms): $out"

# 4o. git status kilku worktree idzie równolegle (26.12.2026: 118 katalogów, krok 3 trwał 134 s). Atrapa
#     zapisuje początek i koniec, więc przy równoległych drugi początek wyprzedza pierwszy koniec.
bash -c "$zaladuj; gh() { printf 'open\tzadanie\tx\t#1\n'; }
    git() { [[ \$* == *' status '* ]] || { command git \"\$@\"; return; }; echo start >>'$T/kolejnosc'; sleep 1; command git \"\$@\"; echo koniec >>'$T/kolejnosc'; }
    lista_worktree() { printf '%s\\n' $T/wt-{1..4}; }; czysc_worktree" >/dev/null 2>&1
[ "$(head -2 "$T/kolejnosc" | paste -sd' ')" = "start start" ] && [ "$(grep -c start "$T/kolejnosc")" = 4 ] && [ -d "$T/wt-1" ] &&
    ok "4o worktree: git status równolegle" || zle "4o worktree: $(paste -sd' ' "$T/kolejnosc")"

# 4p. Stan zebrany z góry starzeje się w trakcie kroku, więc przed usunięciem katalog jest sprawdzany
#     jeszcze raz: plik zapisany po pierwszym sprawdzeniu zostaje. Bez niego ten sam worktree znika.
for plik in nowy.txt ""; do
    nowy; git init -q "$T/repo"; git -C "$T/repo" -c user.name=t -c user.email=t@t commit -q --allow-empty -m a
    git -C "$T/repo" remote add origin https://github.com/grupa/repo.git; git -C "$T/repo" worktree add -q -b zadanie "$T/wt" 2>/dev/null
    glowa=$(git -C "$T/wt" rev-parse HEAD)
    out=$(bash -c "$zaladuj; gh() { [ -z '$plik' ] || echo praca >'$T/wt/$plik'; printf 'merged\tzadanie\t%s\t#8\n' $glowa; }
        lista_worktree() { echo '$T/wt'; }; czysc_worktree" 2>&1)
    if [ -n "$plik" ]; then [ -f "$T/wt/$plik" ] && ok "4p worktree: świeża zmiana chroni katalog" || zle "4p worktree: świeży plik usunięty: $out"
    else [ ! -e "$T/wt" ] && ok "4p2 worktree: scalony usunięty" || zle "4p2 worktree: $out"; fi
done

# 4r. Wolumeny Dockera: jedno zapytanie o wszystkie (26.12.2026: 456 zapytań po kolei, krok trwał 39 s).
#     Usuwany jest tylko stary i anonimowy, młody i wolumen compose zostają.
nowy; w() { printf "$1%.0s" {1..64}; }; stary=$(w a) mlody=$(w b) compose=$(w c)
out=$(bash -c "$zaladuj; systemctl() { :; }; docker() { echo \"\$*\" >>'$T/docker'; case \"\$1 \$2\" in
    'volume ls') printf '%s\n' $stary $mlody $compose nazwany ;;
    'volume inspect') local v; for v in \"\${@:5}\"; do case \$v in
        $stary) printf '%s\t2026-01-01T00:00:00Z\t/x\tcom.docker.volume.anonymous \n' \$v ;;
        $mlody) printf '%s\t%s\t/x\tcom.docker.volume.anonymous \n' \$v \$(date -Is) ;;
        $compose) printf '%s\t2026-01-01T00:00:00Z\t/x\tcom.docker.volume.anonymous com.docker.compose.project \n' \$v ;; esac; done ;; esac; }; czysc_docker" 2>&1)
[ "$(grep -c 'volume inspect' "$T/docker")" = 1 ] && [ "$(grep 'volume rm' "$T/docker")" = "volume rm $stary" ] &&
    ok "4r docker: wolumeny jednym zapytaniem" || zle "4r docker: $(cut -c1-60 "$T/docker") $out"

# 5. Token GitHuba nie trafia do procesów potomnych.
nowy; out=$(bash -c "$zaladuj; bash -c 'echo \${GITHUB_TOKEN:+jest}'")
[ -z "$out" ] && ok "5 token: dzieci go nie widzą" || zle "5 token: proces potomny widzi GITHUB_TOKEN"

# 6. Pusty katalog domowy (świeża Fedora, VM 29.11.2026): wzorzec bez dopasowania nie może wrócić
#    jako ścieżka „~/.cache/*”, a brak ~/.bash_history to zero linii, nie błąd na ekranie. Atrapa
#    flatpak i uv, bo prawdziwe zakładają swoje katalogi w ~/.cache.
nowy; mkdir -p "$T/home/.cache" "$T/home/.config" "$T/home/.local/share" "$T/home/.var/app"
out=$(HOME=$T/home bash -c "$zaladuj; flatpak() { :; }; uv() { :; }; czysc_pozostalosci; osierocone_katalogi; osierocone_flatpaki; regula_historii; echo BLEDY=\${#BLEDY[@]}" 2>&1)
! grep -qE '\*|cannot stat|No such file' <<<"$out" && grep -q 'BLEDY=0' <<<"$out" && grep -q 'ma 0 linii' <<<"$out" &&
    ok "6 pusty katalog domowy bez błędów" || zle "6 pusty katalog domowy: $out"

# 7. Higiena pyta flatpak o aplikacje, a prawdziwy flatpak idzie po nie systemową szyną D-Bus,
#    więc wynik testów zależałby od hosta (sonda przecieków Probatora, 05.12.2026).
[ "$(command -v flatpak)" = "$S/bin/flatpak" ] && ok "7 test nie pyta systemu o flatpaki" ||
    zle "7 test woła prawdziwy flatpak: $(command -v flatpak)"

rm -rf "$S"/t.*; exit $wynik
