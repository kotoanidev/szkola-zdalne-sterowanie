#!/usr/bin/env bash
# Instalacja serwera na Raspberry Pi (etap 3): venv, zależności, testy, wykrycie naszego FT232R.
# Bez sudo i bez zmian poza katalogiem server/ - Raspberry Pi jest wspólne z inną grupą.
# Użycie (z katalogu repozytorium): bash server/deploy/instaluj.sh
set -euo pipefail

cd "$(dirname "$0")/.."

if ! python3 -c 'import sys; sys.exit(sys.version_info < (3, 11))'; then
    echo "Potrzebny Python 3.11 lub nowszy (jest: $(python3 --version 2>&1))." >&2
    exit 1
fi

if [ ! -x .venv/bin/python ]; then
    python3 -m venv .venv
fi
.venv/bin/pip install --disable-pip-version-check -q -r requirements-dev.txt

echo "== Testy (pytest)"
.venv/bin/python -m pytest -q -p no:cacheprovider

echo
echo "== Wersje (do sprawozdania)"
python3 --version
.venv/bin/pip freeze | grep -iE '^(flask|pyserial|werkzeug|pytest)=='

echo
echo "== Port szeregowy płytki ATB"
mapfile -t ports < <(ls /dev/serial/by-id/usb-FTDI_FT232R* 2>/dev/null || true)
serial="/dev/serial/by-id/usb-FTDI_FT232R_USB_UART_<numer>-if00-port0"
case ${#ports[@]} in
    0) echo "Nie znaleziono FT232R - podłącz płytkę ATB kablem USB i uruchom skrypt ponownie." ;;
    1) serial=${ports[0]}; echo "$serial" ;;
    *) echo "Kilka konwerterów FT232R - nasz to ten, który znika po odłączeniu płytki:"
       printf '  %s\n' "${ports[@]}" ;;
esac

port=5000
if ss -ltn 2>/dev/null | grep -qE ':5000[[:space:]]'; then
    echo
    echo "Port 5000 jest zajęty (serwer drugiej grupy?) - poniżej PORT=5001; na weryfikację uzgodnić port 5000."
    port=5001
fi

echo
echo "== Uruchomienie"
echo "cd $(pwd)"
echo "SERIAL_PORT=$serial PORT=$port .venv/bin/python -m app"
