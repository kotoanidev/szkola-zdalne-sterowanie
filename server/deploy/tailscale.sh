#!/usr/bin/env bash
# Tailscale na Raspberry Pi bez roota: dostęp do SSH i serwera spoza szkolnej sieci.
# Tryb userspace (bez TUN, bez sudo, bez zmian w /etc); wszystko w katalogu tailscale/ repozytorium,
# bo Raspberry Pi jest wspólne z inną grupą. Opis: docs/etap3-uruchomienie.md, krok 11.
# Użycie: bash server/deploy/tailscale.sh start|status|autostart|stop|usun
set -euo pipefail

root=$(cd "$(dirname "$0")/../.." && pwd)
dir=$root/tailscale
sock=$dir/tailscaled.sock
ts() { "$dir/bin/tailscale" --socket="$sock" "$@"; }

download() {
    case $(uname -m) in
        aarch64) arch=arm64 ;;
        x86_64) arch=amd64 ;;
        *) echo "Nieobsługiwana architektura: $(uname -m)" >&2; exit 1 ;;
    esac
    base=https://pkgs.tailscale.com/stable
    json=$(curl -fsS "$base/?mode=json") || { echo "Brak dostępu do $base - czy Raspberry Pi ma internet?" >&2; exit 1; }
    name=$(python3 -c "import sys, json; print(json.load(sys.stdin)['Tarballs']['$arch'])" <<<"$json")
    tmp=$(mktemp -d)
    trap 'rm -rf "$tmp"' EXIT
    echo "Pobieram $name"
    curl -fsSo "$tmp/ts.tgz" "$base/$name"
    echo "$(curl -fsS "$base/$name.sha256")  $tmp/ts.tgz" | sha256sum -c --quiet
    tar -xzf "$tmp/ts.tgz" -C "$tmp"
    mkdir -p "$dir/bin" "$dir/state"
    cp "$tmp"/tailscale_*/tailscale "$tmp"/tailscale_*/tailscaled "$dir/bin/"
}

daemon() {
    if [ -f "$dir/pid" ] && kill -0 "$(cat "$dir/pid")" 2>/dev/null; then return; fi
    [ -x "$dir/bin/tailscaled" ] || download
    # --port=0: losowy port UDP, żeby nie kolidować z ewentualnym Tailscale drugiej grupy
    nohup "$dir/bin/tailscaled" --tun=userspace-networking --statedir="$dir/state" \
        --socket="$sock" --port=0 </dev/null >"$dir/tailscaled.log" 2>&1 &
    echo $! >"$dir/pid"
    for _ in $(seq 20); do [ -S "$sock" ] && return; sleep 0.5; done
    echo "tailscaled nie wystartował - log: $dir/tailscaled.log" >&2
    exit 1
}

case ${1:-} in
    start)
        daemon
        echo "Przy pierwszym uruchomieniu otwórz poniższy link i zaloguj się na swoje konto Tailscale."
        ts up --ssh --hostname=zdalne-sterowanie
        ts status
        ;;
    daemon) daemon ;;
    status) ts status; ts ip -4 ;;
    autostart)
        # crontab jest poza naszym katalogiem: na wspólnym koncie tylko za zgodą drugiej grupy
        line="@reboot bash $root/server/deploy/tailscale.sh daemon"
        { crontab -l 2>/dev/null | grep -vF "$root/server/deploy/tailscale.sh" || true; echo "$line"; } | crontab -
        echo "Dodano do crontab: $line"
        ;;
    stop)
        [ -f "$dir/pid" ] && kill "$(cat "$dir/pid")" 2>/dev/null || true
        rm -f "$dir/pid"
        ;;
    usun)
        [ -S "$sock" ] && ts logout 2>/dev/null || true
        bash "$0" stop
        if crontab -l 2>/dev/null | grep -qF "$root/server/deploy/tailscale.sh"; then
            crontab -l | grep -vF "$root/server/deploy/tailscale.sh" | crontab -
        fi
        rm -rf "$dir"
        echo "Usunięto Tailscale (urządzenie wylogowane, crontab i katalog $dir)."
        ;;
    *) echo "Użycie: bash $0 start|status|autostart|stop|usun" >&2; exit 1 ;;
esac
