# sweep: diagnostyka sieci (część kroku 4 i tryb --siec).
# Moduł wczytywany przez sweep; sam niczego nie uruchamia.
# shellcheck shell=bash

# pinguj HOST: „strata średnia jitter” (%, ms, ms); bez odpowiedzi „100 - -”.
pinguj() {
    ping -q -n -c 10 -i 0.2 -W 1 "$1" 2>/dev/null | awk -F'[ /,%]+' '
        /packet loss/ { for (i = 1; i < NF; i++) if ($(i + 1) == "packet") strata = $i }
        /^rtt/        { sr = $8; jit = $10 }
        END           { print (strata == "" ? 100 : strata), (sr == "" ? "-" : sr), (jit == "" ? "-" : jit) }'
}
# Liczba z kropką (ping, awk) z jednym miejscem po przecinku i znakiem dziesiętnym języka.
liczba() { if [ "$1" = - ]; then echo -; else LC_ALL=C printf '%.1f\n' "$1" | tr . "$PRZECINEK"; fi; }
wieksze() { [ "$1" != - ] && awk -v a="$1" -v b="$2" 'BEGIN { exit !(a + 0 > b + 0) }'; }
mbps() { awk '$1 > 0 { printf "%.0f", $1 * 8 / 1000000 }'; }
uwaga() { echo "   $ZN_UWAGA $*"; UWAGI=$((UWAGI + 1)); UWAGI_TEKSTY+=("$*"); }

# historia_predkosci POŁĄCZENIE MAC [BIEŻĄCA]: do 8 ostatnich pomiarów pobierania w tej sieci.
historia_predkosci() {
    { [ -f "$HISTORIA_SIECI" ] && awk -F';' -v p="$1" -v m="$2" '$2 == p && $9 == m && $7 ~ /^[0-9]+$/ { print $7 }' "$HISTORIA_SIECI"
      [ -n "${3:-}" ] && echo "$3"; } | tail -8 | paste -sd' '
}

# Mediana pobierania z 10 ostatnich pomiarów w tej samej sieci; potrzebne co najmniej 3.
# Sieć rozpoznajemy po adresie MAC routera (kolumna 9), nie po nazwie połączenia: w domu i w biurze
# kabel nazywa się „wired”, więc biurowe 53 Mb/s porównywało się z domowymi 400 i co przebieg
# świeciła fałszywa UWAGA (17.11.2026). Wiersze sprzed tej zmiany nie mają MAC i się nie liczą.
typowa_predkosc() {
    [ -f "$HISTORIA_SIECI" ] || return 0
    awk -F';' -v p="$1" -v m="$2" '$2 == p && $9 == m && $7 ~ /^[0-9]+$/ { print $7 }' "$HISTORIA_SIECI" | tail -10 | sort -n |
        awk '{ v[NR] = $1 } END { if (NR >= 3) print v[int((NR + 1) / 2)] }'
}

# zapisz_historie_sieci POLA: wiersz historii z bieżącą datą; zapis jako właściciel (pkexec).
zapisz_historie_sieci() {
    [ -f "$HISTORIA_SIECI" ] ||
        echo "data;połączenie;router ms;internet ms;strata %;DNS ms;pobieranie Mb/s;wysyłanie Mb/s;MAC routera" |
        do_pliku_wlasciciela "$HISTORIA_SIECI"
    echo "$(date '+%F %H:%M');$1" | do_pliku_wlasciciela -a "$HISTORIA_SIECI"
}

# Ostatni pomiar pobierania w tej samej sieci (przed bieżącym, bo bieżący trafia do historii na końcu).
poprzednia_predkosc() {
    [ -f "$HISTORIA_SIECI" ] || return 0
    awk -F';' -v p="$1" -v m="$2" '$2 == p && $9 == m && $7 ~ /^[0-9]+$/ { v = $7 } END { print v }' "$HISTORIA_SIECI"
}

# Zerwania z 7 dni z dziennika NetworkManagera, bez uśpienia, przełączenia sieci i rozłączeń
# na żądanie. Linie „liczba powód DD.MM GG:MM” (ostatnie wystąpienie).
zerwania_sieci() {
    journalctl --since -7d -u NetworkManager -o short-iso --no-pager -q 2>/dev/null | awk -v dzien="$FORMAT_DNIA" '
        function data(t,  s) { s = dzien; sub(/%d/, substr(t, 9, 2), s); sub(/%m/, substr(t, 6, 2), s); return s " " substr(t, 12, 5) }
        /device \((wl|en|eth)/ && match($0, /activated -> [a-z]+ \(reason \047[^\047]+\047/) {
            s = substr($0, RSTART, RLENGTH); sub(/.*reason \047/, "", s); sub(/\047$/, "", s)
            if (s ~ /^(new-activation|unmanaged|user-requested|sleeping|connection-removed|removed|none)$/) next
            n[s]++; kiedy[s] = data($1)
        }
        END { for (s in n) print n[s], s, kiedy[s] }' | sort -rn
}

# Okresy bez internetu z 7 dni: NetworkManager schodzi z CONNECTED_GLOBAL na LOCAL/SITE (Wi-Fi
# jest, internetu nie) i wraca, także po przełączeniu na inną sieć. Uśpienie i restart NM nie
# liczą się. Linie „DD.MM GG:MM sekundy sieć”. 16.10.2026 domowa sieć straciła internet na 7,7 min,
# a sekcja zerwań tego nie pokazała, bo Wi-Fi formalnie działało.
utraty_internetu() {
    journalctl --since -7d -u NetworkManager -o short-iso --no-pager -q 2>/dev/null | awk -v dzien="$FORMAT_DNIA" '
        function data(t,  s) { s = dzien; sub(/%d/, substr(t, 9, 2), s); sub(/%m/, substr(t, 6, 2), s); return s " " substr(t, 12, 5) }
        function czas(t) { return mktime(substr(t, 1, 4) " " substr(t, 6, 2) " " substr(t, 9, 2) " " \
                                         substr(t, 12, 2) " " substr(t, 15, 2) " " substr(t, 18, 2)) }
        /device \((wl|en|eth)[^)]*\): Activation: starting connection \047/ {
            s = $0; sub(/.*starting connection \047/, "", s); sub(/\047.*/, "", s); siec = s
        }
        /is starting|exiting \(/ { od = ""; poprz = "" }
        /NetworkManager state is now / {
            st = $NF
            if (st ~ /^CONNECTED_(LOCAL|SITE)$/ && poprz == "CONNECTED_GLOBAL") {
                od = czas($1); kiedy = data($1); gdzie = siec
            } else if (st == "CONNECTED_GLOBAL" && od != "") {
                if (czas($1) - od >= 20) print od, kiedy, czas($1) - od, gdzie
                od = ""
            } else if (st ~ /^(ASLEEP|DISCONNECTED|DISCONNECTING)$/) od = ""
            poprz = st
        }'
}

opis_powodu() {
    case $1 in
        ssid-not-found)        t 'the Wi-Fi network went out of range' ;;
        supplicant-disconnect) t 'the access point disconnected the laptop' ;;
        supplicant-timeout|supplicant-failed) t 'failed to connect to Wi-Fi' ;;
        no-secrets)            t 'no Wi-Fi password' ;;
        carrier-changed)       t 'cable unplugged' ;;
        unmanaged-*)           t 'system start, interface not yet managed by NetworkManager' ;;
        ip-config-unavailable|dhcp-*) t 'no address from DHCP' ;;
        *)                     t 'other reason' ;;
    esac
}

# Łącze, adresy, DNS, VPN, opóźnienia, MTU, prędkość i zerwania. Uwagi z progami, linia do
# podsumowania i wpis w historii. Działa bez sudo.
# opis_kabla URZĄDZENIE: ustawia krotko i opis łącza kablowego wołającego raport_sieci.
opis_kabla() {
    local predkosc_kabla duplex
    predkosc_kabla=$(cat "/sys/class/net/$1/speed" 2>/dev/null)
    duplex=$(cat "/sys/class/net/$1/duplex" 2>/dev/null)
    # Karta wirtualna (virtio) podaje -1 i unknown: to brak danych, a nie prędkość.
    [ "${predkosc_kabla:-0}" -gt 0 ] || predkosc_kabla=""
    krotko="$(t cable)${predkosc_kabla:+ $predkosc_kabla Mb/s}"
    opis=$krotko
    case $duplex in full|half) opis+=", $duplex duplex" ;; esac
    [ -n "$predkosc_kabla" ] && [ "$predkosc_kabla" -lt 1000 ] &&
        uwaga "$(t 'the cable negotiated only %s Mb/s: check the cable, the adapter or the switch port' "$predkosc_kabla")"
}

raport_sieci() {
    local UWAGI=0 UWAGI_TEKSTY=() nazwa typ urz lacze="" typ_lacza="" urz_lacza="" vpn=() opis krotko komorkowe=0
    while IFS=: read -r nazwa typ urz; do
        case $typ in
            802-11-wireless|802-3-ethernet)
                [ -z "$lacze" ] && { lacze=$nazwa; typ_lacza=$typ; urz_lacza=$urz; } ;;
            # Tap maszyny wirtualnej (libvirt vnet0) NetworkManager też podaje jako „tun”.
            vpn|wireguard|tun)
                [ "$urz" = tailscale0 ] || ip -d link show "$urz" 2>/dev/null | grep -q 'tun type tap' || vpn+=("$nazwa") ;;
        esac
    done < <(nmcli -t -f NAME,TYPE,DEVICE connection show --active 2>/dev/null)
    if [ -z "$lacze" ]; then
        uwaga "$(t 'no active Wi-Fi or wired connection')"
        wynik uwaga Sieć "$(t 'no connection')"
        return 0
    fi

    if [ "$typ_lacza" = 802-11-wireless ]; then
        local link bssid dbm czest pasmo szybkosc sygnal kanal
        link=$(iw dev "$urz_lacza" link 2>/dev/null)
        bssid=$(awk '/^Connected to/ { print $3 }' <<<"$link")
        dbm=$(awk '/signal:/ { print $2 }' <<<"$link")
        czest=$(awk '/freq:/ { printf "%d", $2 }' <<<"$link")
        szybkosc=$(awk '/tx bitrate:/ { printf "%d", $3 }' <<<"$link")
        read -r sygnal kanal < <(nmcli -t -f IN-USE,SIGNAL,CHAN device wifi list ifname "$urz_lacza" --rescan no 2>/dev/null |
            awk -F: '$1 == "*" { print $2, $3; exit }')
        if [ "${czest:-0}" -ge 5925 ]; then pasmo="6 GHz"
        elif [ "${czest:-0}" -ge 4900 ]; then pasmo="5 GHz"
        else pasmo="2${PRZECINEK}4 GHz"; fi
        opis="Wi-Fi $pasmo, $(t 'channel %s, signal %s%%, %s dBm, radio link %s Mb/s, access point %s' "${kanal:-?}" "${sygnal:-?}" "${dbm:-?}" "${szybkosc:-?}" "${bssid:-?}")"
        krotko="Wi-Fi $pasmo, $(t 'signal %s%%' "${sygnal:-?}")"
        [ -n "$sygnal" ] && [ "$sygnal" -lt 40 ] &&
            uwaga "$(t 'weak Wi-Fi signal (%s%%): the laptop is far from the access point or behind a wall' "$sygnal")"
        [ "$pasmo" = "2${PRZECINEK}4 GHz" ] && echo "   ($(t '%s: a slower band, usually a sign of weak 5 GHz coverage' "$pasmo"))"
    elif [ "$(basename "$(readlink "/sys/class/net/$urz_lacza/device/driver" 2>/dev/null)")" = ipheth ]; then
        # 23.10.2026 hotspot iPhone'a po USB udawał „kabel ? Mb/s”, a 82 ms z sieci komórkowej
        # dawało uwagę o opóźnieniu.
        krotko=$(t 'iPhone over USB')
        opis="$krotko, $(t 'mobile internet')"
        komorkowe=1
    else
        opis_kabla "$urz_lacza"
    fi
    echo "   $(t 'Connection: %s (%s)' "$lacze" "$opis")"

    local ip brama dns siec_id
    ip=$(nmcli -g IP4.ADDRESS device show "$urz_lacza" 2>/dev/null | head -1 | sed 's/ |.*//')
    brama=$(nmcli -g IP4.GATEWAY device show "$urz_lacza" 2>/dev/null | head -1)
    echo "   $(t 'Address: %s, router %s' "${ip:-$(t 'no IPv4')}" "${brama:-$(t none)}")"
    # Odcisk sieci do historii prędkości: MAC routera (inny w domu, inny w biurze).
    siec_id=$(ip neigh show "${brama:-0.0.0.0}" dev "$urz_lacza" 2>/dev/null |
        awk '{ for (i = 1; i < NF; i++) if ($i == "lladdr") print $(i + 1) }' | head -1)
    siec_id=${siec_id:-${brama:--}}
    dns=$(resolvectl status "$urz_lacza" 2>/dev/null | sed -n 's/^ *Current DNS Server: //p')
    [ -n "$dns" ] || dns=$(resolvectl status 2>/dev/null | sed -n 's/^ *Current DNS Server: //p' | head -1)
    resolvectl status "$urz_lacza" 2>/dev/null | grep -q '+DNSOverTLS' && dns="$dns, DNS over TLS"
    echo "   DNS: ${dns:-$(t unknown)}"

    # Druga linia od pythona: termin klucza (KeyExpiry), gdy węzeł go ma; po terminie laptop wypada z tailnetu.
    local ts="" klucz_ts=""
    command -v tailscale >/dev/null &&
        { read -r ts; read -r klucz_ts; } < <(tailscale status --json 2>/dev/null | DZIALA="$(t running)" ZATRZYMANY="$(t stopped)" LOGOWANIE="$(t 'needs login')" python3 -c '
import json, os, sys
d = json.load(sys.stdin)
stan = d.get("BackendState", "?")
nazwa = (d.get("CurrentTailnet") or {}).get("Name")
opis = {"Running": os.environ["DZIALA"], "Stopped": os.environ["ZATRZYMANY"], "NeedsLogin": os.environ["LOGOWANIE"]}.get(stan, stan)
print(opis + (" (" + nazwa + ")" if stan == "Running" and nazwa else ""))
print((d.get("Self") or {}).get("KeyExpiry", ""))' 2>/dev/null)
    echo "   VPN: ${vpn[*]:-$(t none)}${ts:+; Tailscale: $ts}"
    local koniec_ts dni_ts
    if [ -n "$klucz_ts" ] && koniec_ts=$(date -d "$klucz_ts" +%s 2>/dev/null); then
        dni_ts=$(( (koniec_ts - $(date +%s)) / 86400 ))
        if [ "$koniec_ts" -lt "$(date +%s)" ]; then
            uwaga "$(t 'the Tailscale key expired %s: tailscale up --force-reauth' "$(date -d "@$koniec_ts" "+$FORMAT_DNIA")")"
        elif [ "$dni_ts" -lt 7 ]; then
            uwaga "$(t 'the Tailscale key expires %s, in %s days: tailscale up --force-reauth' "$(date -d "@$koniec_ts" "+$FORMAT_DNIA")" "$dni_ts")"
        fi
    fi

    local meta
    meta=$(curl -fsS --max-time 10 -H 'Referer: https://speed.cloudflare.com/' https://speed.cloudflare.com/meta 2>/dev/null |
        SERWER="$(t 'Cloudflare test server')" python3 -c '
import json, os, sys
d = json.load(sys.stdin)
c = d.get("colo")
c = c.get("iata", "?") if isinstance(c, dict) else c
print("%s, %s (AS%s), %s %s" % (d["clientIp"], d.get("asOrganization", "?"), d.get("asn", "?"), os.environ["SERWER"], c))' 2>/dev/null)
    echo "   Internet: ${meta:-$(t 'could not determine the public address')}"

    # Bez `check` nmcli oddaje stan zapamiętany przy ostatnim teście NetworkManagera; 27.10.2026
    # pokazał „ograniczona” przy działającym pingu i teście prędkości.
    case $(nmcli networking connectivity check 2>/dev/null) in
        portal)  uwaga "$(t 'NetworkManager sees a login portal (hotel, train): open the browser')" ;;
        limited) uwaga "$(t 'limited connectivity: the local network works, the internet does not')" ;;
        none)    uwaga "$(t 'no connectivity according to NetworkManager')" ;;
    esac

    local r_strata=0 r_sr=- r_jit=- i_strata i_sr i_jit
    if [ -n "$brama" ]; then
        read -r r_strata r_sr r_jit < <(pinguj "$brama")
        echo "   $(t 'Ping to the router: %s ms, jitter %s ms, loss %s%%' "$(liczba "$r_sr")" "$(liczba "$r_jit")" "$r_strata")"
    fi
    read -r i_strata i_sr i_jit < <(pinguj 1.1.1.1)
    echo "   $(t 'Ping to %s: %s ms, jitter %s ms, loss %s%%' 1.1.1.1 "$(liczba "$i_sr")" "$(liczba "$i_jit")" "$i_strata")"
    if wieksze "$r_strata" 0; then
        uwaga "$(t 'the router loses %s%% of packets: a problem in the home network (Wi-Fi coverage, access point, cable)' "$r_strata")"
    elif wieksze "$i_strata" 0; then
        uwaga "$(t '%s%% of packets get lost beyond the router: a problem on the provider side' "$i_strata")"
    fi
    wieksze "$r_sr" 20 && uwaga "$(t 'the router answers after %s ms: Wi-Fi disturbed or overloaded' "$(liczba "$r_sr")")"
    wieksze "$i_jit" 15 && uwaga "$(t 'jitter %s ms: video calls may break up' "$(liczba "$i_jit")")"
    if [ "$komorkowe" -eq 1 ]; then
        wieksze "$i_sr" 150 && uwaga "$(t 'latency to the internet %s ms (mobile network, weak coverage?)' "$(liczba "$i_sr")")"
    else
        wieksze "$i_sr" 80 && uwaga "$(t 'latency to the internet %s ms' "$(liczba "$i_sr")")"
    fi

    local t0 dns_ms=-
    t0=$EPOCHREALTIME
    if resolvectl query --cache=no --legend=no fedoraproject.org >/dev/null 2>&1; then
        dns_ms=$(( (${EPOCHREALTIME//[.,]/} - ${t0//[.,]/}) / 1000 ))
        echo "   $(t 'DNS query bypassing the cache: %s ms' "$dns_ms")"
        [ "$dns_ms" -gt 300 ] && uwaga "$(t 'DNS answers slowly (%s ms)' "$dns_ms")"
    else
        uwaga "$(t 'DNS did not resolve %s' fedoraproject.org)"
    fi

    # 08.10.2026 domowa sieć miała dziurę PMTU do DDG: pełne pakiety ginęły, strony wisiały.
    local urz_trasy mtu
    urz_trasy=$(ip -4 route get 1.1.1.1 2>/dev/null | sed -n 's/.* dev \([^ ]*\).*/\1/p')
    mtu=$(cat "/sys/class/net/${urz_trasy:-$urz_lacza}/mtu" 2>/dev/null)
    if [ -n "$mtu" ]; then
        # Dwie próby: 23.10.2026 na hotspocie jedna seria zginęła, a pięć kolejnych przeszło.
        if ping -q -n -M 'do' -s $((mtu - 28)) -c 2 -W 2 1.1.1.1 >/dev/null 2>&1 ||
            ping -q -n -M 'do' -s $((mtu - 28)) -c 3 -W 3 1.1.1.1 >/dev/null 2>&1; then
            echo "   MTU $mtu: $(t 'full packets get through')"
        elif [ "$i_strata" != 100 ]; then
            uwaga "$(t 'packets with MTU %s do not get through (PMTU black hole, pages may hang): lower the MTU of connection %s' "$mtu" "$lacze")"
        fi
    fi

    local pobieranie="" wysylanie="" typowo
    typowo=$(typowa_predkosc "$lacze" "$siec_id")
    if [ "$BEZ_PREDKOSCI" -eq 1 ]; then
        echo "   $(t 'Speed: skipped (--no-speed)')"
    elif nmcli -g GENERAL.METERED device show "$urz_lacza" 2>/dev/null | grep -q '^yes'; then
        echo "   $(t 'Speed: skipped, metered connection (e.g. a phone hotspot)')"
    else
        pobieranie=$(curl -sS -o /dev/null --max-time 15 -w '%{speed_download}' \
            'https://speed.cloudflare.com/__down?bytes=50000000' 2>/dev/null | mbps)
        wysylanie=$(head -c 20000000 /dev/zero | curl -sS -o /dev/null --max-time 15 --data-binary @- \
            -w '%{speed_upload}' https://speed.cloudflare.com/__up 2>/dev/null | mbps)
        echo "   $(t 'Speed: download %s Mb/s, upload %s Mb/s' "${pobieranie:-?}" "${wysylanie:-?}") $([ -n "$typowo" ] && t '(typically %s Mb/s in this network)' "$typowo" || t '(the norm for this network after 3 measurements)')"
        if [ -z "$pobieranie" ] || [ -z "$wysylanie" ]; then
            uwaga "$(t 'the speed test failed (%s)' speed.cloudflare.com)"
        elif [ -n "$typowo" ] && [ $((pobieranie * 2)) -lt "$typowo" ]; then
            # Jeden pomiar ma duży rozrzut (25-28.11.2026 ten sam kabel: 440, potem 92 Mb/s), więc
            # uwaga dopiero, gdy poprzedni pomiar w tej sieci też był ponad dwa razy wolniejszy.
            local poprzednio
            poprzednio=$(poprzednia_predkosc "$lacze" "$siec_id")
            if [ -n "$poprzednio" ] && [ $((poprzednio * 2)) -lt "$typowo" ]; then
                if [ "$typ_lacza" = 802-11-wireless ]; then
                    uwaga "$(t 'download %s Mb/s, the second measurement in a row more than twice as slow as usual (%s Mb/s); on Wi-Fi this is usually interference or a busy access point, compare with a measurement over a cable or closer to the access point' "$pobieranie" "$typowo")"
                else
                    uwaga "$(t 'download %s Mb/s, the second measurement in a row more than twice as slow as usual (%s Mb/s); check the cable and the port in the router or switch' "$pobieranie" "$typowo")"
                fi
            else
                echo "   $(t '(download more than twice as slow as usual; a warning if the next measurement shows the same)')"
            fi
        fi
    fi

    local zerwania n powod kiedy
    zerwania=$(zerwania_sieci)
    if [ -n "$zerwania" ]; then
        echo "   $(t 'Connection drops in 7 days:')"
        while read -r n powod kiedy; do
            echo "      ${n}× $(opis_powodu "$powod") ($powod), $(t 'last %s' "$kiedy")"
        done <<<"$zerwania"
        # Do uwagi nie liczą się wyjęcie kabla (dokowanie rano i wieczorem) ani start systemu:
        # 16.11.2026 uwaga świeciła w 14 z 20 przebiegów, zawsze z tych dwóch powodów.
        # Kabel liczy się dopiero przy ponad 30 odłączeniach w tygodniu (luźna wtyczka).
        local istotne
        istotne=$(awk '$2 ~ /^unmanaged-/ { next } $2 == "carrier-changed" { if ($1 > 30) s += $1; next } { s += $1 } END { print s + 0 }' <<<"$zerwania")
        if [ "$istotne" -ge 3 ]; then
            uwaga "$(t 'the connection dropped this week:') journalctl -u NetworkManager --since -7d"
        elif [ "$istotne" -lt "$(awk '{ s += $1 } END { print s }' <<<"$zerwania")" ]; then
            echo "      $(t '(cable unplugs and system start do not count as failures)')"
        fi
    else
        echo "   $(t 'Connection drops in 7 days: none')"
    fi
    local utraty od dzien godz sek siec
    utraty=$(utraty_internetu)
    if [ -n "$utraty" ]; then
        echo "   $(t 'Periods without internet in 7 days (local network connected, internet not):')"
        while read -r od dzien godz sek siec; do
            echo "      $dzien $godz, $siec, $((sek / 60)) min $((sek % 60)) s"
        done <<<"$utraty"
        # Starsze przerwy zostają na liście, ale nie zapalają uwagi: 20.10.2026 przerwa z 16.10
        # świeciła na żółto przez tydzień, także na kablu w innej sieci.
        # Czas z dziennika, nie z „DD.MM”: z bieżącym rokiem przerwa z 30.12 wypadała w styczniu w przyszłości.
        local swieze=0
        while read -r od dzien godz sek siec; do
            [ "$sek" -ge 60 ] && [ $(( $(date +%s) - od )) -lt 172800 ] && swieze=1
        done <<<"$utraty"
        [ "$swieze" -eq 1 ] && uwaga "$(t 'within 2 days the internet was gone for more than a minute (list above)')"
    else
        echo "   $(t 'Periods without internet in 7 days: none')"
    fi
    if [ "$typ_lacza" = 802-11-wireless ]; then
        local zaniki
        zaniki=$(journalctl --since -7d -u wpa_supplicant --no-pager -q 2>/dev/null | grep -c CTRL-EVENT-BEACON-LOSS)
        [ "$zaniki" -gt 0 ] && echo "   $(t 'Brief access point signal losses in 7 days (beacon loss): %s' "$zaniki")"
    fi

    zapisz_historie_sieci "$lacze;$r_sr;$i_sr;$i_strata;$dns_ms;${pobieranie:--};${wysylanie:--};$siec_id"

    local opis_wyniku
    # Liczby z pomiaru pokazuje obraz maszyny w podsumowaniu, tu zostaje stan łącza i trend pobierania.
    opis_wyniku="$lacze, $krotko"
    [ -n "$pobieranie" ] && opis_wyniku="$opis_wyniku, $(t 'download trend') $(wykres "$(historia_predkosci "$lacze" "$siec_id")")"
    if [ "$UWAGI" -gt 0 ]; then
        wynik uwaga Sieć "$opis_wyniku; $(tn "$UWAGI" '%d warning' '%d warnings' "$UWAGI")" "$(printf '%s; ' "${UWAGI_TEKSTY[@]}" | sed 's/; $//')"
    else
        wynik ok Sieć "$opis_wyniku"
    fi
}

# Strony z klucza STRONY: kod HTTP i termin certyfikatu TLS, oglądane z zewnątrz jak przez użytkownika.
# 20.12.2026 produkcja CYRBER nie miała monitoringu dostępności stron, a laptop widzi je z zewnątrz, jak użytkownik.
# Bez internetu kontrola się nie odbywa, bo każda strona dałaby fałszywą uwagę.
kontrola_stron() {
    [ ${#STRONY[@]} -eq 0 ] && return 0
    blok "$(t Websites)"
    case $(nmcli networking connectivity check 2>/dev/null) in
        none|limited|portal) echo "   $(t 'Skipped: no internet connection.')"; return 0 ;;
    esac
    local adres host port kod powod koniec dni min="" najblizszy="" dobre=0
    for adres in "${STRONY[@]}"; do
        host=${adres#https://}; host=${host%%/*}; port=${host##*:}; host=${host%%:*}
        [ "$port" = "$host" ] && port=443
        # Kod HTTP z -w trafia na koniec wyjścia, a przed nim powód błędu curl (odmowa połączenia, zły certyfikat).
        # Druga próba po 5 s: 20.12.2026 app i meet raz odmówiły połączenia, a chwilę później odpowiadały.
        kod=$(curl -sS -o /dev/null --max-time 10 -w '%{http_code}' "$adres" 2>&1)
        [ "${kod: -3}" = 000 ] && sleep 5 && kod=$(curl -sS -o /dev/null --max-time 10 -w '%{http_code}' "$adres" 2>&1)
        powod=$(head -1 <<<"$kod" | sed -n 's/^curl: ([0-9]*) //p' | cut -c1-80) kod=${kod: -3}
        if [ "$kod" = 000 ]; then
            uwaga_stanu Strony "$(t '%s does not respond: %s (curl -I %s)' "$host" "${powod:-$(t 'no answer')}" "$adres")"; continue
        elif ! [[ $kod =~ ^[23] ]]; then
            uwaga_stanu Strony "$(t '%s answers with HTTP code %s (curl -I %s)' "$host" "$kod" "$adres")"; continue
        fi
        koniec=$(timeout 10 openssl s_client -connect "$host:$port" -servername "$host" </dev/null 2>/dev/null |
            openssl x509 -noout -enddate 2>/dev/null | sed -n 's/^notAfter=//p')
        if ! koniec=$(LC_ALL=C date -d "$koniec" +%s 2>/dev/null) || [ -z "$koniec" ]; then
            uwaga_stanu Strony "$(t '%s: could not read the TLS certificate' "$host")"; continue
        fi
        dni=$(( (koniec - $(date +%s)) / 86400 ))
        # 21 dni: certbot odnawia na 30 dni przed końcem, więc tydzień później odnowienie na pewno nie wyszło.
        if [ "$dni" -lt 21 ]; then
            uwaga_stanu Strony "$(t '%s: TLS certificate expires %s, in %s days' "$host" "$(date -d "@$koniec" "+$FORMAT_DNIA")" "$dni")"; continue
        fi
        dobre=$((dobre + 1))
        if [ -z "$min" ] || [ "$dni" -lt "$min" ]; then min=$dni najblizszy="$host, $(date -d "@$koniec" "+$FORMAT_DNIA")"; fi
    done
    [ "$dobre" -gt 0 ] && echo "   $(t '%s of %s respond, certificates valid for at least %s days (%s)' "$dobre" "${#STRONY[@]}" "$min" "$najblizszy")"
    return 0
}
