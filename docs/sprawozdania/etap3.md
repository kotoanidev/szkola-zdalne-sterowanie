---
zespol: Mikołaj Milcarz, Wiktor Selwon
etap: 3
nazwa: Mostek sieciowy i serwer WWW (Raspberry Pi 5 + Flask)
data: 09.12.2026
---

# Sprawozdanie – etap 3

<!-- Wersja przygotowana przed zajęciami. Uzupełniamy tylko pola [DO UZUPEŁNIENIA] – danymi z rzeczywistych prób (lista w docs/etap3-uruchomienie.md, krok 8). -->
<!-- Prawdziwego adresu IP nie wpisujemy w repozytorium: w .md zostaje [IP_MALINY], adres można wpisać dopiero w pliku .docx. -->

## 1. Cel etapu

Celem etapu było uruchomienie mostka sieciowego: konfiguracja Raspberry Pi w szkolnej sieci LAN, napisanie serwera HTTP w Pythonie (Flask i pyserial) przyjmującego żądania `/on` i `/off` oraz fizyczne połączenie Raspberry Pi z mikrokontrolerem przez konwerter USB-UART, tak aby wywołanie adresu `http://[IP_MALINY]:5000/on` w przeglądarce innego komputera zapalało diodę.

Mikrokontroler i jego program są takie same jak w etapie 2 (płytka ATB 1.05 z ATmega32A, firmware 0.10.0). Raspberry Pi łączy się z płytką jednym kablem USB, przez który płytka jest zasilana i komunikuje się z wbudowanym konwerterem FT232RL.

Raspberry Pi 5 jest wspólne z inną grupą, która ma na nim własny projekt. Nasz serwer działa obok niego i go nie zmienia: [DO UZUPEŁNIENIA: na własnym koncie / na wspólnym koncie w osobnym katalogu], z bibliotekami w osobnym środowisku venv, a port szeregowy jest wskazany po numerze seryjnym naszego konwertera FT232R, żeby serwer nie otworzył konwertera drugiej grupy. Port HTTP: [DO UZUPEŁNIENIA: 5000 / uzgodniony z drugą grupą].

## 2. Wykaz zastosowanych urządzeń, narzędzi i oprogramowania

- **Sprzęt:**
  - Raspberry Pi 5 [DO UZUPEŁNIENIA: wielkość pamięci RAM] z kartą microSD z systemem (wspólne z inną grupą), zasilacz USB-C [DO UZUPEŁNIENIA: moc, np. 27 W],
  - płytka ATB 1.05 z ATmega32A i wbudowanym konwerterem USB-UART FT232RL (układ i program z etapu 2),
  - kabel USB A–B (Raspberry Pi → płytka ATB),
  - połączenie z siecią LAN: [DO UZUPEŁNIENIA: kabel Ethernet / Wi-Fi],
  - komputer ucznia z przeglądarką internetową w tej samej sieci.
- **Oprogramowanie:**
  - Raspberry Pi OS [DO UZUPEŁNIENIA: wersja, wynik `cat /etc/os-release`], 64-bit,
  - Python [DO UZUPEŁNIENIA: wersja, wynik `python3 --version`] w środowisku wirtualnym venv,
  - Flask [DO UZUPEŁNIENIA: wersja] i pyserial [DO UZUPEŁNIENIA: wersja] (wynik `pip freeze`), pytest,
  - serwer z repozytorium projektu (katalog `server/`), usługa systemd `zdalne-sterowanie@.service`,
  - przeglądarka [DO UZUPEŁNIENIA: nazwa] na komputerze ucznia.

## 3. Schemat połączeń / opis ideowy

```
 Komputer ucznia (przeglądarka)
        |  HTTP, port 5000:  http://[IP_MALINY]:5000/on
        v
 sieć LAN pracowni
        |
        v
 Raspberry Pi 5  -  Python + Flask + pyserial  (SERIAL_PORT = nasz FT232R)
        |  kabel USB A-B: zasilanie płytki i port szeregowy
        v
 Płytka ATB 1.05: FT232RL (USB-UART)
        |  UART 9600 bps 8N1 (zworki JP6, JP7)
        v
 ATmega32A @ 11,0592 MHz  --PD5 (PWM)-->  LED8
```

| Połączenie | Skąd | Dokąd | Uwagi |
|---|---|---|---|
| USB | port USB-A Raspberry Pi 5 | gniazdo USB-B płytki ATB | FT232R (`0403:6001`) wskazany zmienną `SERIAL_PORT` jako `/dev/serial/by-id/usb-FTDI_FT232R_USB_UART_...`; na wspólnym Raspberry Pi nie używamy autowykrywania, żeby nie otworzyć konwertera drugiej grupy |
| LAN | Raspberry Pi 5 | sieć pracowni | adres IP: [DO UZUPEŁNIENIA: sposób nadania, np. DHCP z rezerwacją / adres statyczny / przydzielony przez prowadzącego] |
| zasilanie | zasilacz USB-C | Raspberry Pi 5 | płytka ATB zasilana z portu USB Raspberry Pi |

GPIO Raspberry Pi nie są połączone z mikrokontrolerem – cała komunikacja idzie przez kabel USB i konwerter FT232RL.

Przepływ żądania `/on`:
1. Przeglądarka wysyła żądanie `GET /on` na port 5000 Raspberry Pi.
2. Flask wywołuje `set_state(on=True)` obiektu `Device`, który jako jedyny obsługuje port szeregowy.
3. `Device` pod blokadą wysyła do mikrokontrolera linię `ON` i czeka na odpowiedź.
4. ATmega32A włącza diodę LED8 i odsyła `OK on=1`.
5. Serwer zapisuje nowy stan i zwraca go przeglądarce w formacie JSON (`"on": true`).

Niezależnie od żądań osobny wątek co 1 s wysyła `GET` i odbiera zdarzenia `EVT` (przycisk, potencjometr), więc serwer zawsze zna aktualny stan układu.

## 4. Kluczowy fragment kodu / Konfiguracja

Adresy `/on` i `/off` wymagane w instrukcji (`server/app/routes.py`). Gdy jasność wynosi 0 % (potencjometr skręcony do zera), samo włączenie wyjścia nie zapaliłoby diody, dlatego `/on` ustawia wtedy także 100 %:

```python
# Zgodność z instrukcją (etap 3): http://[IP_MALINY]:5000/on
@bp.get("/on")
def on():
    device = _device()
    state = device.snapshot()
    # Przy jasności 0 % (np. potencjometr skręcony do zera) dioda by nie zaświeciła
    pwm = 100 if state.get("mode") == "MANUAL" and state.get("pwm") == 0 else None
    return jsonify(device.set_state(on=True, pwm=pwm))


@bp.get("/off")
def off():
    return jsonify(_device().set_state(on=False))
```

Wysłanie komendy do mikrokontrolera i oczekiwanie na odpowiedź (`server/app/device.py`). Blokada `_cmd_lock` sprawia, że naraz tylko jedno żądanie korzysta z portu szeregowego:

```python
def command(self, line: str, timeout: float = RESPONSE_TIMEOUT) -> Message:
    if not self._link_open.is_set():
        raise NotConnected("brak połączenia z mikrokontrolerem")
    with self._cmd_lock:
        while not self._responses.empty():
            self._responses.get_nowait()
        try:
            self.transport.write_line(line)
        except TransportError as e:
            self._disconnect(str(e))
            raise NotConnected(str(e)) from e
        expected = EXPECTED_REPLY.get(line.split()[0].upper(), "OK")
        deadline = time.monotonic() + timeout
        while True:
            try:
                msg = self._responses.get(timeout=max(0.0, deadline - time.monotonic()))
            except queue.Empty:
                raise NotConnected(f"brak odpowiedzi na {line}") from None
            if msg.kind in (expected, "ERR"):
                break
            log.debug("pominięto linię %s %s w odpowiedzi na %s", msg.kind, msg.name, line)
    ...
```

Automatyczne wykrywanie konwertera po identyfikatorach USB (`server/app/transport.py`):

```python
KNOWN_CONVERTERS = {
    (0x1A86, 0x7523): "CH340",
    (0x10C4, 0xEA60): "CP2102",
    (0x0403, 0x6001): "FT232R",
    (0x067B, 0x2303): "PL2303",
}

def find_converter() -> str | None:
    for port in sorted(list_ports.comports(), key=lambda p: p.device):
        if (port.vid, port.pid) in KNOWN_CONVERTERS:
            return port.device
    return None
```

Uruchomienie na Raspberry Pi:

```bash
git clone https://github.com/kotoanidev/szkola-zdalne-sterowanie.git
bash szkola-zdalne-sterowanie/server/deploy/instaluj.sh     # venv, biblioteki, pytest, wykrycie FT232R
cd szkola-zdalne-sterowanie/server
SERIAL_PORT=/dev/serial/by-id/usb-FTDI_FT232R_USB_UART_<numer>-if00-port0 PORT=5000 .venv/bin/python -m app
```

Z komputera szkolnego to samo robi jedno polecenie `tools\rpi-tymczasowo.ps1 -Akcja Wgraj`: kopiuje ostatni commit na Raspberry Pi przez SSH (tymczasowy klucz, usuwany po pracy) i uruchamia `instaluj.sh`.

Konfiguracja jest wyłącznie w zmiennych środowiskowych (`SERIAL_PORT`, `PORT`), a dla autostartu – w pliku `/etc/default/zdalne-sterowanie`, więc ten sam kod działa bez zmian na wspólnym Raspberry Pi i w trybie symulacji.

Rozszerzenia etapu 3:
- **R7** – automatyczne wykrywanie konwertera, ponowne łączenie (próba co 2 s) po odłączeniu kabla, osobny wątek odczytu zdarzeń, API JSON (`/api/state`, `/api/health`),
- **R8** – tryb symulacji bez sprzętu (`SIMULATE=1`) i testy automatyczne pytest,
- **R10** – autostart serwera po włączeniu Raspberry Pi (usługa systemd `zdalne-sterowanie@.service`).

## 5. Przebieg prac i napotkane problemy

<!-- Wpisać tylko to, co faktycznie się wydarzyło: konto i uzgodnienia z drugą grupą, nadanie adresu IP, instalacja pakietów, pierwsze połączenie z płytką, ewentualne problemy z siecią szkolną (port 5000, izolacja urządzeń), uprawnienia do portu szeregowego. -->

- **Test serwera z płytką przed wgraniem na Raspberry Pi (02.12.2026):** na komputerze szkolnym (Windows 11) serwer uruchomiono z przenośnym Pythonem 3.11.9 (Flask 3.1.3, pyserial 3.5, pytest 9.2.0) i płytką ATB podłączoną kablem USB. `pytest`: 30 testów zaliczonych, 13 pominiętych (testy simavr wymagają Linuksa). Serwer sam znalazł konwerter FT232R (port COM8) i połączył się z firmware 0.10.0; `/api/health` zwrócił `"connected": true`, a mikrokontroler potwierdzał odpowiedzią `OK` każde `/on`, `/off` i zmianę jasności. Temperatura z DS18B20: 24,7–25,2 °C.
- **Co poszło zgodnie z planem:** [DO UZUPEŁNIENIA]
- **Napotkane trudności i sposób ich rozwiązania:**
  - Potencjometr P1 był skręcony do zera, więc jasność wynosiła 0 % i `/on` włączał wyjście, ale dioda nie świeciła. Poprawiliśmy serwer: `/on` w trybie ręcznym przy jasności 0 % ustawia też 100 % (dwa nowe testy w `server/tests/test_api.py`).
  - Podczas testu 02.12.2026 dioda LED8 nie zmieniała jasności przy 10, 50 i 100 %, a naciśnięcie K1 i obrót P1 nie wysyłały zdarzeń `EVT BTN` i `EVT POT`, chociaż UART i czujnik DS18B20 działały. Na zdjęciach płytki okazało się, że końce dwóch przewodów były wpięte w złe miejsca: przewód z PD5 szedł do listwy J39 „PWM1” układu L293D zamiast do LED8, a przewód z potencjometru – do złącza J25 przy LED8 zamiast do PA0 (dioda świeciła wtedy stale słabo, zasilana z suwaka potencjometru). Po przepięciu LED8 gasła i zapalała się na `/off` i `/on` oraz zmieniała jasność 10 / 50 / 100 %, a każde naciśnięcie K1 dawało `EVT BTN`. Potencjometr nadal nie zmieniał odczytu (`pot=0`, brak `EVT POT`). [DO UZUPEŁNIENIA: przyczyna i naprawa potencjometru]
  - Odłączenie kabla USB podczas pracy serwera (przy przepinaniu przewodów): serwer zgłosił utratę połączenia, a po ponownym podłączeniu sam połączył się z płytką (R7).
  - [DO UZUPEŁNIENIA: problemy przy uruchomieniu na Raspberry Pi]

## 6. Wnioski i weryfikacja działania

**Kryterium weryfikacji (instrukcja):** wywołanie w przeglądarce komputera ucznia adresu `http://[IP_MALINY]:5000/on` zapala diodę.

| Test | Oczekiwana reakcja | Wynik |
|---|---|---|
| `http://[IP_MALINY]:5000/api/health` z komputera ucznia | JSON z `"connected": true`, `"port"` = nasz FT232R (`/dev/serial/by-id/...`), `"firmware": "0.10.0"` | [DO UZUPEŁNIENIA] |
| `http://[IP_MALINY]:5000/on` z komputera ucznia | dioda LED8 włączona, w odpowiedzi `"on": true` | [DO UZUPEŁNIENIA] |
| `http://[IP_MALINY]:5000/off` z komputera ucznia | dioda LED8 wyłączona, w odpowiedzi `"on": false` | [DO UZUPEŁNIENIA] |
| `http://[IP_MALINY]:5000/api/state` | JSON ze stanem i temperaturą z DS18B20 | [DO UZUPEŁNIENIA] |
| naciśnięcie K1, potem `/api/state` | zmieniony stan `on` (zdarzenie `EVT BTN` dotarło do serwera) | [DO UZUPEŁNIENIA] |
| odłączenie i ponowne podłączenie kabla USB płytki (R7) | `"connected": false`, a po podłączeniu sam wraca do `true` | [DO UZUPEŁNIENIA] |
| restart Raspberry Pi w czasie uzgodnionym z drugą grupą (`sudo reboot`, R10) | serwer startuje sam, `/on` działa bez logowania na Raspberry Pi | [DO UZUPEŁNIENIA] |
| `pytest` na Raspberry Pi (R8) | wszystkie testy zaliczone (testy simavr pominięte) | [DO UZUPEŁNIENIA] |

**Wynik weryfikacji:** [DO UZUPEŁNIENIA]

**Wnioski:** [DO UZUPEŁNIENIA]
