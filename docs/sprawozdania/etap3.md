---
zespol: Mikołaj Milcarz, Wiktor Selwon
etap: 3
nazwa: Integracja z bramką sieciową (Raspberry Pi + serwer WWW)
data: 09.12.2026
---

# Sprawozdanie – etap 3

<!-- Konwersja do .docx: tools\md2docx.ps1 docs\sprawozdania\etap3.md. Prawdziwych adresów IP sieci szkolnej nie podajemy. -->

## 1. Cel etapu

Celem etapu było uruchomienie serwera sieciowego na Raspberry Pi (Python, Flask, pyserial), połączenie Raspberry Pi z konwerterem USB-UART i mikrokontrolerem oraz zdalne sterowanie urządzeniem żądaniami HTTP z dowolnego komputera w szkolnej sieci LAN.

W wariancie zaawansowanym etap obejmował także rozszerzenia z planu projektu:
- **R7** – automatyczne wykrywanie konwertera, ponowne łączenie po odłączeniu, osobny wątek odczytu zdarzeń i API JSON,
- **R8** – tryb symulacji (praca bez sprzętu) i testy automatyczne pytest,
- **R10** – autostart serwera na Raspberry Pi (usługa systemd).

## 2. Wykaz zastosowanych urządzeń, narzędzi i oprogramowania

- **Sprzęt (projekt układu):**
  - układ z etapów 1–2: ATmega8 z firmware 0.9.0, diody, przycisk, potencjometr, fotorezystor, czujnik temperatury,
  - konwerter USB-UART w wersji uniwersalnej (CH340 / CP2102 / FT232RL / PL2303),
  - Raspberry Pi 4 lub 5 z kartą microSD i zasilaczem, system Raspberry Pi OS, połączenie z siecią LAN,
  - komputer w tej samej sieci LAN jako klient (przeglądarka).
- **Oprogramowanie:**
  - Python 3.11 lub nowszy w środowisku wirtualnym venv (próby: Python 3.13.18),
  - Flask 3.1.3 (z Werkzeug 3.1.9), pyserial 3.5, pytest 9.2.0,
  - systemd – autostart serwera (plik usługi sprawdzony poleceniem `systemd-analyze verify`, systemd 255),
  - simavr 1.8 z nakładką `sim/avrsim` – emulator ATmega8 wykonujący ten sam `firmware.hex`, podłączany do serwera jak konwerter USB-UART,
  - klient HTTP: przeglądarka oraz curl (zapis odpowiedzi i czasów).
- **Parametry:** HTTP na porcie 5000 (serwer nasłuchuje na wszystkich interfejsach, `0.0.0.0`), odpowiedzi w JSON, łącze z mikrokontrolerem 9600 bps 8N1.

## 3. Schemat połączeń / opis ideowy

```
 ┌─────────────────────────────────────────────────┐
 │ Komputer ucznia – przeglądarka                  │
 │ GET http://[IP_MALINY]:5000/on                  │
 └────────────────────────┬────────────────────────┘
                          │ HTTP, sieć LAN pracowni
 ┌────────────────────────┴────────────────────────┐
 │ Raspberry Pi 4 / 5 – Raspberry Pi OS            │
 │ Python + Flask, 0.0.0.0:5000, usługa systemd    │
 └────────────────────────┬────────────────────────┘
                          │ USB, np. /dev/ttyUSB0 (wykrywany po VID:PID)
 ┌────────────────────────┴────────────────────────┐
 │ Konwerter USB-UART                              │
 │ CH340 / CP2102 / FT232RL / PL2303               │
 └────────────────────────┬────────────────────────┘
                          │ TXD -> PD0, RXD <- PD1, GND; 9600 bps 8N1
 ┌────────────────────────┴────────────────────────┐
 │ ATmega8, firmware 0.9.0                         │
 │ PB1 ──330 Ω──> dioda główna                     │
 └─────────────────────────────────────────────────┘
```

Połączenie Raspberry Pi z układem idzie wyłącznie przez USB i konwerter USB-UART. GPIO Raspberry Pi (3,3 V) nie łączymy z ATmega8, a masa jest wspólna przez przewód USB. Adres IP Raspberry Pi nadaje sieć szkolna; w sprawozdaniu i publicznym repozytorium zapisujemy go jako `[IP_MALINY]`.

Budowa serwera (`server/app/`):

| Moduł | Zadanie |
|---|---|
| `routes.py` | adresy HTTP: `/on`, `/off`, `/api/state`, `/api/health`, `/api/log`, `/api/events` (SSE) |
| `device.py` | jedyny obiekt obsługujący łącze: blokada komend, wątek odczytu zdarzeń `EVT`, wątek nadzorcy (łączenie, ponowne łączenie, odczyt stanu co 1 s) |
| `transport.py` | port szeregowy 9600 8N1, wykrywanie konwertera po VID:PID (CH340, CP2102, FT232R, PL2303) |
| `protocol.py` | parser odpowiedzi `klucz=wartość` z `docs/protokol.md` |
| `config.py` | konfiguracja ze zmiennych środowiskowych: `SERIAL_PORT`, `HOST`, `PORT`, `POLL_INTERVAL`, `SIMULATE` |
| `mcu_sim.py`, `avrsim.py` | tryby symulacji: model mikrokontrolera w Pythonie (`SIMULATE=1`) i prawdziwy firmware w simavr (`SIMULATE=avr`) |

Przebieg żądania `/on`: przeglądarka → Flask (`/on`) → `Device.set_state(on=True)` → komenda `ON` przez port szeregowy → ATmega8 włącza diodę i odpowiada `OK on=1` → wątek odczytu przekazuje odpowiedź → serwer aktualizuje stan i odsyła go w JSON, a otwarte strony dostają go przez SSE.

## 4. Kluczowy fragment kodu / Konfiguracja

Adresy z instrukcji (`server/app/routes.py`) – oba zwracają aktualny stan w JSON:

```python
# Zgodność z instrukcją (etap 3): http://[IP_MALINY]:5000/on
@bp.get("/on")
def on():
    return jsonify(_device().set_state(on=True))


@bp.get("/off")
def off():
    return jsonify(_device().set_state(on=False))
```

Wysłanie komendy do mikrokontrolera (`server/app/device.py`). Naraz wysyłana jest tylko jedna komenda, a serwer przyjmuje wyłącznie pasującą odpowiedź albo `ERR`:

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
            # Spóźniona odpowiedź albo urwana linia (np. port otwarty w trakcie nadawania)
            if msg.kind in (expected, "ERR"):
                break
    ...
```

Wykrywanie konwertera (`server/app/transport.py`):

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

API serwera (szczegóły w `docs/protokol.md`, rozdz. 5):

| Metoda | Adres | Działanie |
|---|---|---|
| GET | `/on`, `/off` | włączenie / wyłączenie (instrukcja), zwraca stan w JSON |
| GET | `/api/state` | stan i pomiary; `?refresh=1` – odczyt od razu |
| POST | `/api/state` | zmiana stanu, np. `{"on": true, "pwm": 60}` |
| GET | `/api/health` | stan serwera i połączenia, wersja firmware |
| GET | `/api/log` | ostatnie 50 wpisów dziennika |
| GET | `/api/events` | strumień zdarzeń SSE (podgląd na żywo w etapie 4) |

Kody błędów: 400 – zły argument, 502 – mikrokontroler odpowiedział `ERR`, 503 – brak połączenia lub odpowiedzi mikrokontrolera.

Uruchomienie na Raspberry Pi (README, „Serwer na Raspberry Pi”):

```bash
cd szkola-zdalne-sterowanie/server
python3 -m venv .venv
.venv/bin/pip install -r requirements.txt
groups                     # użytkownik musi należeć do grupy dialout
.venv/bin/python -m app    # port 5000, konwerter wykrywany automatycznie
```

Autostart (`server/deploy/zdalne-sterowanie@.service`, instalacja: `sudo systemctl enable --now zdalne-sterowanie@$USER`):

```ini
[Unit]
Description=Zdalne sterowanie LED - serwer Flask
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
User=%i
SupplementaryGroups=dialout
WorkingDirectory=/home/%i/szkola-zdalne-sterowanie/server
Environment=PYTHONUNBUFFERED=1
EnvironmentFile=-/etc/default/zdalne-sterowanie
ExecStart=/home/%i/szkola-zdalne-sterowanie/server/.venv/bin/python -m app
Restart=on-failure
RestartSec=3

[Install]
WantedBy=multi-user.target
```

## 5. Przebieg prac i napotkane problemy

- **Co poszło zgodnie z planem:**
  - minimum z instrukcji: adresy `/on` i `/off` sterują diodą przez sieć, a serwer działa na porcie 5000 i przyjmuje połączenia z innych komputerów (`0.0.0.0`),
  - wszystkie rozszerzenia zaplanowane na etap 3 (R7, R8, R10) zostały wykonane w tym etapie,
  - port szeregowy obsługuje jeden obiekt `Device` z blokadą, a Flask korzysta wyłącznie z niego,
  - konfiguracja wyłącznie przez zmienne środowiskowe – w kodzie nie ma wpisanych portów ani adresów IP,
  - oba tryby symulacji działają bez sprzętu: `SIMULATE=1` (Windows i Linux) i `SIMULATE=avr` (Linux),
  - wszystkie 40 testów pytest przechodzi (12,4 s), w tym 12 testów prawdziwego firmware w simavr; jeden z nich sprawdza cały łańcuch od żądania HTTP do wyjścia PB1,
  - serwer udostępnia już API JSON i strumień SSE, z których skorzysta interfejs WWW w etapie 4.
- **Napotkane trudności i sposób ich rozwiązania:**
  - **Urwana linia po otwarciu portu.** Gdy port otwierano w chwili, gdy mikrokontroler nadawał, do kolejki odpowiedzi trafiał fragment linii i przesuwał dopasowanie (np. `VER` dostawał spóźnione `PONG`). Rozwiązanie: `command()` przyjmuje tylko oczekiwany typ odpowiedzi (`PING` → `PONG`, `VER` → `VER`, `GET` → `STATE`, pozostałe → `OK`) albo `ERR`, a `PING` przy łączeniu jest ponawiany do 3 razy. Przypadek sprawdza test `test_stale_and_broken_lines_are_skipped`.
  - **Wiele źródeł komend, jeden port.** Komendy wysyłają jednocześnie przeglądarki i wątek odczytu stanu. Bez blokady odpowiedzi mogłyby trafić do niewłaściwego żądania. Rozwiązanie: jedna komenda naraz (`_cmd_lock`), limit odpowiedzi 500 ms, osobny wątek odczytu, który rozdziela zdarzenia `EVT` od odpowiedzi.
  - **Odłączenie konwertera.** Po odłączeniu urządzenia pyserial zgłasza błąd odczytu (`device reports readiness to read but returned no data`). Serwer oznacza wtedy brak połączenia i na `/on` odpowiada od razu kodem 503 z opisem błędu, zamiast czekać. Wątek nadzorcy próbuje łączyć się ponownie co 2 s.
  - **Zajęty port 5000.** Podczas prób drugi egzemplarz serwera nie uruchomił się (`Address already in use`), bo na porcie 5000 działał jeszcze poprzedni. Wniosek dla Raspberry Pi: przy włączonej usłudze systemd serwer uruchamiany ręcznie wymaga wcześniejszego `sudo systemctl stop zdalne-sterowanie@$USER`.
  - **Dostęp do portu szeregowego bez uprawnień administratora.** Użytkownik Raspberry Pi musi należeć do grupy `dialout`; usługa systemd dodaje tę grupę (`SupplementaryGroups=dialout`), dzięki czemu serwer nie działa jako root.

## 6. Wnioski i weryfikacja działania

**Kryterium weryfikacji (instrukcja):** wywołanie w przeglądarce komputera ucznia adresu `http://[IP_MALINY]:5000/on` zapala diodę.

**Sposób weryfikacji:** serwer uruchomiliśmy jako osobny proces (`python -m app`, port 5000). Mikrokontrolerem był plik `firmware.hex` w emulatorze ATmega8 (simavr 1.8), podłączony do serwera przez port szeregowy tak samo jak przez konwerter USB-UART. Żądania wysyłał osobny klient HTTP (curl), a stan diody odczytywaliśmy z emulowanego wyjścia PB1 jako wypełnienie PWM w zakresie 0–1. W sieci szkolnej ten sam adres ma postać `http://[IP_MALINY]:5000/on`.

### Weryfikacja wg instrukcji

| Żądanie | Oczekiwana reakcja | Wynik |
|---|---|---|
| `GET /on` | dioda włączona | HTTP 200, `"on": true`; PB1: wypełnienie 0,2502 (jasność 50 %); czas odpowiedzi 21 ms – **zgodny** |
| `GET /off` | dioda wyłączona | HTTP 200, `"on": false`; PB1: wypełnienie 0,0 (dioda zgaszona); czas odpowiedzi 23 ms – **zgodny** |

### Testy rozszerzeń R7, R8, R10

| Test | Działanie | Wynik |
|---|---|---|
| Stan serwera | `GET /api/health` | `"connected": true`, `"firmware": "0.9.0"` – zgodny |
| Seria przełączeń | 20 żądań na przemian `/on` i `/off` | 20 poprawnych odpowiedzi, 0 błędów – zgodny |
| Zmiana jasności (API JSON) | `POST /api/state {"on": true, "pwm": 60}` | `"pwm": 60`, PB1: wypełnienie 0,3607 (≈ 0,6², jasność 60 %) – zgodny |
| Odczyt stanu | `GET /api/state?refresh=1` | pełny stan z pomiarami: `pot`, `ldr`, `temp`, `alarm`, `tlim`, `uptime_s` – zgodny |
| Błędny argument | `POST /api/state {"pwm": 101}` | HTTP 400, `pwm poza zakresem 0–100` – zgodny |
| Nieznane pole | `POST /api/state {"color": "red"}` | HTTP 400, `nieznane pola: color` – zgodny |
| Dziennik | `GET /api/log` | wpisy komend ze strony (`ON`, `OFF`, `PWM 60`) i zdarzeń połączenia – zgodny |
| Odłączenie mikrokontrolera (R7) | zatrzymanie układu po drugiej stronie portu | `/api/health`: `"connected": false`; `/on`: HTTP 503, `brak połączenia z mikrokontrolerem` – zgodny |
| Ponowne podłączenie (R7) | ponowne uruchomienie układu na tym samym porcie | serwer połączył się sam po 1,9 s, `/on` znowu HTTP 200 – zgodny |
| Tryb symulacji (R8) | `SIMULATE=1` (model w Pythonie) i `SIMULATE=avr` (firmware w simavr) | w obu trybach serwer startuje, `/api/health` zwraca `"connected": true`, a `/on` i `/off` – HTTP 200 – zgodny |
| Testy automatyczne (R8) | `python -m pytest` | 40 z 40 testów zaliczonych w 12,4 s – zgodny |
| Plik usługi (R10) | `systemd-analyze verify` | brak błędów – zgodny |

Testy odłączenia i ponownego podłączenia wykonaliśmy z serwerem w trybie pracy z prawdziwym portem szeregowym (bez `SIMULATE`), z portem wskazanym zmienną `SERIAL_PORT`.

Zapis odpowiedzi serwera (fragment):

```
> GET /api/health
  {"ok":true,"connected":true,"simulated":true,"simulator":"avr",
   "port":"/dev/pts/0","firmware":"0.9.0","server_uptime_s":0}
> GET /on                                   HTTP 200, 0,021 s
  {"connected":true,"on":true,"pwm":50,"mode":"MANUAL","pot":512,"ldr":500,
   "temp":22.0,"alarm":false,"tlim":50,"uptime_s":0}
  PB1: wypełnienie 0,2502 (jasność 50 %)
> GET /off                                  HTTP 200, 0,023 s
  {"connected":true,"on":false,"pwm":50,"mode":"MANUAL","pot":512,"ldr":500,
   "temp":22.0,"alarm":false,"tlim":50,"uptime_s":1}
  PB1: wypełnienie 0,0
[odłączenie mikrokontrolera]
> GET /on                                   HTTP 503
  {"error":"brak połączenia z mikrokontrolerem"}
[ponowne podłączenie – połączono po 1,9 s]
> GET /on                                   HTTP 200
  {"connected":true,"on":true,"pwm":50,"mode":"MANUAL","pot":511,"ldr":511,
   "temp":22.0,"alarm":false,"tlim":50,"uptime_s":1}
```

Dziennik serwera (`/api/log`) z próby odłączenia:

```
server  Połączono z mikrokontrolerem (…/sim/build/uart)
web     ON
server  Utracono połączenie: device reports readiness to read but returned no data
        (device disconnected or multiple access on port?)
server  Połączono z mikrokontrolerem (…/sim/build/uart)
web     ON
```

**Wynik weryfikacji:** kryterium z instrukcji jest spełnione. Żądanie `/on` wysłane z osobnego klienta HTTP włącza diodę, a `/off` ją wyłącza; serwer potwierdza każdą zmianę stanem w JSON. Rozszerzenia R7, R8 i R10 działają zgodnie z planem.

**Wnioski:**
- Łańcuch przeglądarka → Flask → UART → ATmega8 działa. Odpowiedź na `/on` przychodzi po ok. 21–24 ms. Większość tego czasu to sama transmisja 9600 bps: komenda `ON` i odpowiedź `OK on=1` to 12 znaków, czyli co najmniej 12,5 ms. Dla użytkownika reakcja jest natychmiastowa.
- Jeden obiekt z blokadą i dopasowywaniem odpowiedzi do komend sprawia, że odpowiedzi się nie mieszają: w serii 20 przełączeń nie było żadnego błędu, mimo że w tle wątek nadzorcy co sekundę odczytywał stan komendą `GET`.
- Odłączenie konwertera nie wymaga restartu serwera. Przy braku połączenia serwer od razu odpowiada kodem 503 z opisem, a po ponownym podłączeniu sam wraca do pracy (próba co 2 s). Strona WWW w etapie 4 może więc pokazać „brak połączenia” zamiast się zawieszać.
- Adresy `/on` i `/off` zwracają pełny stan w JSON, więc ten sam adres służy do testu z przeglądarki i jako API.
- Brak adresów i portów wpisanych w kodzie pozwala uruchomić ten sam serwer na Raspberry Pi, komputerze domowym i w trybie symulacji. Zmienia się tylko konfiguracja (`SERIAL_PORT`, `PORT`, `SIMULATE`).
- Usługa systemd uruchamia serwer po starcie sieci, bez uprawnień administratora (grupa `dialout`), i restartuje go po awarii (`Restart=on-failure`). Przy ręcznych próbach trzeba ją zatrzymać, bo port 5000 może zajmować tylko jeden proces.
- Tryb symulacji z prawdziwym firmware pozwolił sprawdzić cały system bez sprzętu, w tym odłączenie i ponowne podłączenie mikrokontrolera. Testy pytest można powtórzyć przed każdą zmianą w kodzie.
- Serwer ma już API JSON, dziennik zdarzeń i strumień SSE, więc etap 4 może się skupić na interfejsie WWW, testach stabilności i pomiarach.
