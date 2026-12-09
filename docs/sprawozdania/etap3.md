---
zespol: Mikołaj Milcarz, Wiktor Selwon
etap: 3
nazwa: Mostek sieciowy i serwer WWW (Raspberry Pi 5 + Flask)
krotko: Mostek sieciowy i serwer WWW
data: 09.12.2026
---

# Sprawozdanie – etap 3

<!-- Prawdziwego adresu IP nie wpisujemy w repozytorium: w .md zostaje [IP_MALINY], adres można wpisać dopiero w pliku .docx. -->
<!-- Znaczniki pdf-rys / pdf-wzor dotyczą tylko wersji PDF; tools/md2docx.ps1 je pomija i zostawia rysunki ASCII oraz wzory w tekście. -->

## 1. Cel etapu

Celem etapu było uruchomienie mostka sieciowego: konfiguracja Raspberry Pi w szkolnej sieci LAN, napisanie serwera HTTP w Pythonie (Flask i pyserial) przyjmującego żądania `/on` i `/off` oraz fizyczne połączenie Raspberry Pi z mikrokontrolerem przez konwerter USB-UART, tak aby wywołanie adresu `http://[IP_MALINY]:5000/on` w przeglądarce innego komputera zapalało diodę.

Mikrokontroler i jego program są takie same jak w etapie 2 (płytka ATB 1.05 z ATmega32A, firmware 0.10.0). Raspberry Pi łączy się z płytką jednym kablem USB, przez który płytka jest zasilana i komunikuje się z wbudowanym konwerterem FT232RL.

Raspberry Pi 5 jest wspólne z inną grupą, która ma na nim własny projekt. Nasz serwer działa obok niego i go nie zmienia: kod i biblioteki są w katalogu `~/szkola-zdalne-sterowanie` (biblioteki w osobnym środowisku venv, instalacja bez `sudo`), a port szeregowy jest wskazany po numerze seryjnym naszego konwertera FT232R, żeby serwer nie otworzył konwertera drugiej grupy. Port HTTP: 5000, zgodnie z instrukcją.

Rozszerzenia z planu projektu realizowane w tym etapie:

- **R7** – automatyczne wykrywanie konwertera, ponowne łączenie po odłączeniu kabla, osobny wątek odczytu zdarzeń, API JSON,
- **R8** – tryb symulacji bez sprzętu i testy automatyczne pytest,
- **R10** – autostart serwera po włączeniu Raspberry Pi (usługa systemd).

## 2. Wykaz zastosowanych urządzeń, narzędzi i oprogramowania

**Tabela 1.** Sprzęt i oprogramowanie.

| Element | Opis i parametry |
|---|---|
| Raspberry Pi 5 | karta microSD z systemem, zasilacz USB-C; wspólne z inną grupą, podłączone do sieci LAN pracowni |
| Płytka ATB 1.05 | ATmega32A z wbudowanym konwerterem USB-UART FT232RL – układ z etapu 2, program wgrany poleceniem `make clean flash F_CPU=11059200UL` |
| Kabel USB A–B | Raspberry Pi → płytka ATB: zasilanie płytki i port szeregowy |
| Komputer ucznia | przeglądarka internetowa, ta sama sieć |
| System i Python | Raspberry Pi OS (64-bit), Python 3.11 lub nowszy w środowisku venv (wersję sprawdza skrypt instalacyjny) |
| Biblioteki | Flask 3.1.3 (z Werkzeug 3.1.9), pyserial 3.5, pytest 9.2.0 – te same wersje przy próbach na Windows 11 (Python 3.11.9) i na Linuksie (Python 3.13.18) |
| Serwer | katalog `server/`, skrypt instalacyjny `server/deploy/instaluj.sh`, usługa systemd `zdalne-sterowanie@.service` |
| Emulator | simavr 1.8 z nakładką `sim/avrsim` – ATmega32A z zegarem 11,0592 MHz, który wykonuje ten sam plik `firmware.hex` co płytka i ma wirtualny przycisk K1, potencjometr P1 i czujnik DS18B20 |
| Klient HTTP | przeglądarka oraz curl (zapis odpowiedzi i czasów) |

## 3. Schemat połączeń / opis ideowy

### 3.1 Budowa systemu

System tworzą trzy urządzenia połączone szeregowo (rys. 1): komputer ucznia wysyła żądania HTTP przez sieć LAN do serwera na Raspberry Pi, a serwer przekazuje je kablem USB do płytki ATB, gdzie konwerter FT232RL zamienia je na transmisję UART do mikrokontrolera.

<!-- pdf-rys: rys/etap3-system.svg -->
```
 ┌─────────────────────────────────────────────────┐
 │ Komputer ucznia – przeglądarka                  │
 │ GET http://[IP_MALINY]:5000/on                  │
 └────────────────────────┬────────────────────────┘
                          │ HTTP, port 5000, sieć LAN pracowni
 ┌────────────────────────┴────────────────────────┐
 │ Raspberry Pi 5 – Raspberry Pi OS (wspólne)      │
 │ Python + Flask + pyserial, 0.0.0.0:5000         │
 │ SERIAL_PORT = /dev/serial/by-id/…FT232R…        │
 └────────────────────────┬────────────────────────┘
                          │ kabel USB A–B: zasilanie płytki i port szeregowy
 ┌────────────────────────┴────────────────────────┐
 │ Płytka ATB 1.05: FT232RL (USB-UART)             │
 └────────────────────────┬────────────────────────┘
                          │ UART 9600 bps 8N1 (zworki JP6, JP7)
 ┌────────────────────────┴────────────────────────┐
 │ ATmega32A @ 11,0592 MHz, firmware 0.10.0        │
 │ PD5 / OC1A (PWM) ──> LED8                       │
 └─────────────────────────────────────────────────┘
```

**Rys. 1.** Schemat blokowy systemu. Na Raspberry Pi serwer składa się z trzech warstw: adresów HTTP (Flask), obiektu `Device`, który jako jedyny korzysta z portu szeregowego, i transportu pyserial.

**Tabela 2.** Połączenia między urządzeniami.

| Połączenie | Skąd | Dokąd | Uwagi |
|---|---|---|---|
| USB | port USB-A Raspberry Pi 5 | gniazdo USB-B płytki ATB | FT232R (`0403:6001`) wskazany zmienną `SERIAL_PORT` jako `/dev/serial/by-id/usb-FTDI_FT232R_USB_UART_...`; na wspólnym Raspberry Pi nie używamy autowykrywania, żeby nie otworzyć konwertera drugiej grupy |
| LAN | Raspberry Pi 5 | sieć pracowni | adres IP nadaje sieć szkolna; w sprawozdaniu i publicznym repozytorium zapisujemy go jako `[IP_MALINY]` |
| zasilanie | zasilacz USB-C | Raspberry Pi 5 | płytka ATB zasilana z portu USB Raspberry Pi |

GPIO Raspberry Pi nie są połączone z mikrokontrolerem – cała komunikacja idzie przez kabel USB i konwerter FT232RL. Zworka ARST na płytce łączy linie DTR/RTS konwertera z wejściem RESET, więc każde otwarcie portu przez serwer resetuje mikrokontroler (`EVT BOOT reset=EXT`). Serwer to uwzględnia: po otwarciu portu ponawia `PING` do 3 razy.

### 3.2 Obsługa żądania /on

Rys. 2 pokazuje kolejność komunikatów od wywołania adresu do zapalenia diody.

<!-- pdf-rys: rys/etap3-sekwencja.svg -->
```
 Przeglądarka        Flask (routes.py)      Device (device.py)       ATmega32A
      │ 1. GET /on          │                        │                      │
      ├────────────────────>│ 2. set_state(on=True)  │                      │
      │                     ├───────────────────────>│ 3. "ON\n"            │
      │                     │                        ├─────────────────────>│ 4. LED8 świeci
      │                     │                        │ 5. "OK on=1\r\n"     │
      │                     │ 6. aktualny stan       │<─────────────────────┤
      │ 7. HTTP 200 + JSON  │<───────────────────────┤                      │
      │<────────────────────┤                        │                      │
```

**Rys. 2.** Diagram sekwencji żądania `GET /on`. Na dole – odczyt stanu, który wątek serwera wykonuje co 1 s niezależnie od żądań.

1. Przeglądarka wysyła żądanie `GET /on` na port 5000 Raspberry Pi.
2. Flask wywołuje `set_state(on=True)` obiektu `Device`, który jako jedyny obsługuje port szeregowy.
3. `Device` pod blokadą wysyła do mikrokontrolera linię `ON` i czeka na odpowiedź.
4. ATmega32A włącza diodę LED8 i odsyła `OK on=1`.
5. Serwer zapisuje nowy stan i zwraca go przeglądarce w formacie JSON (`"on": true`).

Niezależnie od żądań osobny wątek co 1 s wysyła `GET` i odbiera zdarzenia `EVT` (przycisk, potencjometr), więc serwer zawsze zna aktualny stan układu.

Każdy znak to ramka 10 bitów (etap 2, wzór 2). Komenda `ON` ze znakiem końca linii ma 3 znaki, a odpowiedź `OK on=1` z `\r\n` – 9 znaków, więc najkrótszy możliwy czas samej transmisji przy obsłudze `/on` wynosi:

<!-- pdf-wzor: (1) <math display="block"><msub><mi>t</mi><mtext>min</mtext></msub><mo>=</mo><mfrac><mrow><mn>10</mn><mo>⋅</mo><mi>N</mi></mrow><mtext>BAUD</mtext></mfrac><mo>=</mo><mfrac><mrow><mn>10</mn><mo>⋅</mo><mn>12</mn></mrow><mn>9600</mn></mfrac><mtext>&#8201;s</mtext><mo>=</mo><mn>12,5</mn><mtext>&#8201;ms</mtext></math> -->
t_min = 10 · N / BAUD = 10 · 12 / 9600 s = 12,5 ms     (1)

gdzie N – liczba znaków komendy i odpowiedzi. Odczyt stanu (`GET` i odpowiedź `STATE`, ok. 80 znaków) zajmuje w ten sam sposób ok. 83 ms.

## 4. Kluczowy fragment kodu / Konfiguracja

### 4.1 Adresy /on i /off

Adresy wymagane w instrukcji obsługuje listing 1. Gdy jasność wynosi 0 % (potencjometr skręcony do zera), samo włączenie wyjścia nie zapaliłoby diody, dlatego `/on` ustawia wtedy także 100 %.

**Listing 1.** Adresy `/on` i `/off` (`server/app/routes.py`).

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

### 4.2 Wysłanie komendy do mikrokontrolera

Blokada `_cmd_lock` sprawia, że naraz tylko jedno żądanie korzysta z portu szeregowego, a serwer przyjmuje wyłącznie pasującą odpowiedź albo `ERR` (listing 2).

**Listing 2.** Wysłanie komendy i oczekiwanie na odpowiedź (`server/app/device.py`).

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

Gdy zmienna `SERIAL_PORT` nie jest ustawiona, serwer sam szuka konwertera po identyfikatorach USB (`server/app/transport.py`): CH340 `1a86:7523`, CP2102 `10c4:ea60`, FT232R `0403:6001`, PL2303 `067b:2303`. Tak działał w teście na Windows (port COM8); na wspólnym Raspberry Pi port wskazujemy ręcznie.

### 4.3 Instalacja na Raspberry Pi

Szczegóły instalacji są w `docs/etap3-uruchomienie.md`.

**Listing 3.** Instalacja i uruchomienie serwera.

```bash
git clone https://github.com/kotoanidev/szkola-zdalne-sterowanie.git
bash szkola-zdalne-sterowanie/server/deploy/instaluj.sh   # venv, biblioteki, pytest, wykrycie FT232R
cd szkola-zdalne-sterowanie/server
SERIAL_PORT=/dev/serial/by-id/usb-FTDI_FT232R_USB_UART_<numer>-if00-port0 \
    PORT=5000 .venv/bin/python -m app
```

Z komputera szkolnego to samo robi jedno polecenie `tools\rpi-tymczasowo.ps1 -Akcja Wgraj`: kopiuje ostatni commit na Raspberry Pi przez SSH (tymczasowy klucz, usuwany po pracy) i uruchamia `instaluj.sh`.

### 4.4 Autostart serwera (R10)

Plik `server/deploy/zdalne-sterowanie@.service` kopiujemy do `/etc/systemd/system/`, port szeregowy i port HTTP zapisujemy w `/etc/default/zdalne-sterowanie`, a usługę włączamy poleceniem `sudo systemctl enable --now zdalne-sterowanie@KONTO` (listing 4).

**Listing 4.** Sekcja `[Service]` usługi systemd (`server/deploy/zdalne-sterowanie@.service`).

```ini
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
```

Konfiguracja jest wyłącznie w zmiennych środowiskowych (`SERIAL_PORT`, `PORT`, `POLL_INTERVAL`, `SIMULATE`), więc ten sam kod działa bez zmian na wspólnym Raspberry Pi, na komputerze szkolnym i w trybie symulacji. Usługa i plik ustawień mają własne nazwy, więc nie kolidują z projektem drugiej grupy.

## 5. Przebieg prac i napotkane problemy

### 5.1 Przebieg prac

**Test serwera z płytką ATB (02.12.2026).** Na komputerze szkolnym (Windows 11) serwer uruchomiono z przenośnym Pythonem 3.11.9 (Flask 3.1.3, pyserial 3.5, pytest 9.2.0) i płytką ATB podłączoną kablem USB. `pytest`: 30 testów zaliczonych, 13 pominiętych (testy simavr wymagają Linuksa). Serwer sam znalazł konwerter FT232R (port COM8) i połączył się z firmware 0.10.0; `/api/health` zwrócił `"connected": true`, a mikrokontroler potwierdzał odpowiedzią `OK` każde `/on`, `/off` i zmianę jasności. Temperatura z DS18B20: 24,7–25,2 °C.

**Instalacja tak jak na Raspberry Pi.** Skrypt `instaluj.sh` uruchomiony w świeżej kopii repozytorium na Linuksie utworzył venv, zainstalował biblioteki i uruchomił testy: 30 zaliczonych, 13 pominiętych (bez zbudowanego emulatora); całość trwała ok. 7 s. Skrypt wypisał wersje do sprawozdania, zgłosił brak podłączonego FT232R i podał gotowe polecenie uruchomienia z `SERIAL_PORT` i `PORT=5000`.

**Weryfikacja całego łańcucha na Linuksie.** Serwer pracował w zwykłym trybie z portem szeregowym (`SERIAL_PORT`, bez `SIMULATE`), tak jak na Raspberry Pi. Po drugiej stronie portu był emulator ATmega32A z zegarem 11,0592 MHz i tym samym programem co na płytce: firmware 0.10.0 zbudowany z `F_CPU=11059200UL`, 4728 B, czyli tyle samo, ile wgraliśmy na płytkę. Żądania wysyłał curl przez interfejs sieciowy, nie przez `localhost`. Pełny zestaw testów z emulatorem: 43 z 43 zaliczonych w 21,5 s, w tym 13 testów prawdziwego firmware.

**Co poszło zgodnie z planem:**

- minimum z instrukcji: `/on` i `/off` sterują diodą LED8, a serwer przyjmuje połączenia z innych komputerów (`0.0.0.0:5000`),
- wszystkie rozszerzenia zaplanowane na etap 3 (R7, R8, R10) są wykonane,
- port szeregowy obsługuje jeden obiekt `Device` z blokadą, a Flask korzysta wyłącznie z niego,
- w kodzie nie ma wpisanych portów ani adresów IP – na wspólnym Raspberry Pi wystarczy ustawić `SERIAL_PORT` i `PORT`,
- instalacja nie wymaga `sudo` i nie zmienia niczego poza naszym katalogiem.

### 5.2 Napotkane problemy i ich rozwiązanie

**Dioda nie świeciła przy jasności 0 %.** Potencjometr P1 był skręcony do zera, więc jasność wynosiła 0 % i `/on` włączał wyjście, ale dioda nie świeciła. Poprawiliśmy serwer: `/on` w trybie ręcznym przy jasności 0 % ustawia też 100 % (dwa nowe testy w `server/tests/test_api.py`).

**Źle wpięte przewody.** Podczas testu 02.12.2026 dioda LED8 nie zmieniała jasności przy 10, 50 i 100 %, a naciśnięcie K1 i obrót P1 nie wysyłały zdarzeń `EVT BTN` i `EVT POT`, chociaż UART i czujnik DS18B20 działały. Na zdjęciach płytki okazało się, że końce dwóch przewodów były wpięte w złe miejsca: przewód z PD5 szedł do listwy J39 „PWM1” układu L293D zamiast do LED8, a przewód z potencjometru – do złącza J25 przy LED8 zamiast do PA0 (dioda świeciła wtedy stale słabo, zasilana z suwaka potencjometru). Po przepięciu LED8 gasła i zapalała się na `/off` i `/on` oraz zmieniała jasność 10 / 50 / 100 %, a każde naciśnięcie K1 dawało `EVT BTN`.

**Potencjometr nadal bez odczytu.** Po przepięciu potencjometr nadal nie zmieniał odczytu (`pot=0`, brak `EVT POT`), chociaż w etapie 2 działał. Kryterium etapu 3 (`/on`, `/off`) to nie dotyczy. Przed etapem 4 (pomiary, tryb AUTO) sprawdzimy przewód POT → PA0 i napięcie na pinie POT przy obrocie P1 (`docs/sprzet.md`, rozdz. 6).

**Odłączenie kabla USB podczas pracy.** Przy przepinaniu przewodów serwer zgłosił utratę połączenia, a po ponownym podłączeniu sam połączył się z płytką (R7). W emulacji po odłączeniu `/on` od razu zwraca kod 503 z opisem błędu, zamiast czekać, a po podłączeniu serwer łączy się sam po ok. 1,8 s.

**Wspólne Raspberry Pi.** Autowykrywanie konwertera mogłoby otworzyć konwerter drugiej grupy, a samo otwarcie portu może zresetować ich mikrokontroler. Dlatego na Raspberry Pi port wskazujemy zawsze ścieżką `/dev/serial/by-id/` z numerem seryjnym naszego FT232R, a `instaluj.sh` sprawdza, czy port 5000 jest wolny.

**Brak temperatury tuż po resecie.** Pierwsza odpowiedź `STATE` tuż po resecie ma `temp=ERR`, bo pomiar DS18B20 (konwersja 750 ms, pomiar co 1 s) nie jest jeszcze gotowy; serwer pokazuje wtedy `"temp": null`. Kolejny odczyt stanu, po 1 s, podaje już temperaturę.

## 6. Wnioski i weryfikacja działania

### 6.1 Weryfikacja działania

**Kryterium weryfikacji (instrukcja):** wywołanie w przeglądarce komputera ucznia adresu `http://[IP_MALINY]:5000/on` zapala diodę.

**Sposób weryfikacji:** sterowanie diodą LED8 przez serwer sprawdziliśmy na płytce ATB (02.12.2026). Cały łańcuch od żądania HTTP z osobnego klienta przez port szeregowy do wyjścia PD5 sprawdziliśmy na Linuksie z emulowanym ATmega32A (opis w rozdz. 5.1). Stan diody w emulacji to wypełnienie PWM na PD5 w zakresie 0–1; jasność 50 % daje wypełnienie 0,25 (korekcja gamma, `docs/protokol.md`).

**Tabela 3.** Wyniki weryfikacji na płytce ATB i w emulacji.

| Test | Oczekiwana reakcja | Wynik |
|---|---|---|
| `/api/health` | `"connected": true`, port naszego konwertera, `"firmware": "0.10.0"` | ✅ płytka: `"connected": true` (FT232R, COM8); emulacja: `"connected": true`, `"firmware": "0.10.0"`, połączenie 0,23 s po starcie serwera |
| `/on` | dioda LED8 włączona, w odpowiedzi `"on": true` | ✅ płytka: LED8 świeci, odpowiedź `OK`; emulacja: HTTP 200 w 21 ms, `"on": true`, PD5: wypełnienie 0,2502 (jasność 50 %) |
| `/off` | dioda LED8 wyłączona, w odpowiedzi `"on": false` | ✅ płytka: LED8 gaśnie; emulacja: HTTP 200 w 22 ms, `"on": false`, PD5: wypełnienie 0 |
| zmiana jasności | LED8 świeci z jasnością 10 / 50 / 100 % | ✅ płytka: LED8 zmienia jasność (po poprawieniu przewodów) |
| `/on` przy jasności 0 % | dioda świeci | ✅ emulacja: `"pwm": 100`, PD5: wypełnienie 1,0 |
| 20 żądań na przemian `/on` i `/off` | każda odpowiedź poprawna | ✅ emulacja: 0 błędów; czas odpowiedzi średnio 28 ms (min. 20 ms, maks. 153 ms), rys. 3 |
| `/api/state` | stan i temperatura z DS18B20 | ✅ płytka: 24,7–25,2 °C; emulacja: `"temp": 24.8` (zadane 24,8 °C) |
| naciśnięcie K1, potem `/api/state` | zmieniony stan `on` (zdarzenie `EVT BTN`) | ✅ płytka: każde naciśnięcie K1 daje `EVT BTN`; emulacja: `"on": true`, w dzienniku `EVT BTN on=1` |
| odłączenie i podłączenie kabla USB (R7) | `"connected": false`, potem sam wraca do `true` | ✅ płytka: serwer sam połączył się ponownie; emulacja: `"connected": false`, `/on` – HTTP 503 w 1 ms, ponowne połączenie po 1,8 s |
| strona `/` | strona WWW | ✅ emulacja: HTTP 200, `text/html` (pełny interfejs to etap 4) |
| `pytest` (R8) | testy zaliczone | ✅ Windows: 30 zaliczonych, 13 pominiętych; Linux po `instaluj.sh`: 30 / 13; Linux z emulatorem: 43 z 43 |
| plik usługi (R10) | poprawny plik systemd | ✅ `systemd-analyze verify` (systemd 255): brak błędów |

Czasy odpowiedzi w serii 20 przełączeń pokazuje rys. 3. Poza jednym żądaniem wszystkie trwały 19,8–23,3 ms (mediana 21,2 ms). Sama transmisja UART zajmuje z tego 12,5 ms przy `/on` (wzór 1) i 13,5 ms przy `/off` (komenda `OFF` ma o jeden znak więcej), więc na pozostałą obsługę żądania przypada ok. 7–10 ms.

<!-- pdf-rys: rys/etap3-czasy.svg -->
```
 żądanie:   1     2     3     4     5     6     7     8     9    10
 czas ms: 20,7  22,4  20,5  23,3  20,1  21,2  20,2  21,1  19,8  21,5
 żądanie:  11    12    13    14    15    16    17    18    19    20
 czas ms: 19,9  22,1  20,3  21,4  20,1  21,3 153,0  22,2  19,9  21,9
```

**Rys. 3.** Czasy odpowiedzi serwera na 20 kolejnych żądań w emulacji (nieparzyste – `/on`, parzyste – `/off`; pomiar curl). Słupek żądania 17 (153 ms) jest przerwany. Linia przerywana – minimalny czas transmisji UART dla `/on` ze wzoru (1).

**Listing 5.** Zapis odpowiedzi serwera w emulacji (fragment).

```
> GET /on                                   HTTP 200, 0,021 s
  {"connected":true,"on":true,"pwm":50,"mode":"MANUAL","pot":512,"ldr":0,
   "temp":24.8,"alarm":false,"tlim":50,"uptime_s":1}
  PD5 (LED8): wypełnienie 0,2502
> GET /off                                  HTTP 200, 0,022 s
  {"connected":true,"on":false,"pwm":50,"mode":"MANUAL","pot":512,"ldr":0,
   "temp":24.8,"alarm":false,"tlim":50,"uptime_s":2}
  PD5 (LED8): wypełnienie 0
[naciśnięcie K1]
  mcu     EVT BTN on=1
[odłączenie płytki]
> GET /on                                   HTTP 503, 0,001 s
  {"error":"brak połączenia z mikrokontrolerem"}
  server  Utracono połączenie: device reports readiness to read but returned
          no data (device disconnected or multiple access on port?)
[ponowne podłączenie – połączono po 1,8 s]
  server  Połączono z mikrokontrolerem
> GET /on                                   HTTP 200
```

**Wynik weryfikacji:** pozytywny. Żądanie `/on` zapala diodę LED8, a `/off` ją gasi; serwer potwierdza każdą zmianę stanem w JSON. Rozszerzenia R7, R8 i R10 działają zgodnie z planem.

### 6.2 Wnioski

1. **Łańcuch działa, a opóźnienie jest niezauważalne.** Łańcuch przeglądarka → Flask → UART → ATmega32A działa. Odpowiedź na `/on` przychodzi po ok. 20–22 ms. Większość tego czasu to sama transmisja 9600 bps: komenda `ON` i odpowiedź `OK on=1` to 12 znaków, czyli co najmniej 12,5 ms (wzór 1). Dla użytkownika reakcja jest natychmiastowa.
2. **Jeden obiekt z blokadą porządkuje dostęp do portu.** Dopasowywanie odpowiedzi do komend sprawia, że odpowiedzi się nie mieszają: w serii 20 przełączeń nie było błędu, mimo że w tle wątek co sekundę odczytywał stan komendą `GET`. Najdłuższe żądanie (153 ms) prawdopodobnie czekało na koniec takiego odczytu: `GET` z odpowiedzią `STATE` to ok. 80 znaków, czyli ok. 83 ms transmisji.
3. **Odłączenie kabla nie wymaga restartu serwera.** Przy braku połączenia serwer od razu odpowiada kodem 503 z opisem, a po podłączeniu sam wraca do pracy. Strona WWW w etapie 4 może więc pokazać „brak połączenia” zamiast się zawieszać.
4. **Na wspólnym Raspberry Pi port wskazujemy po numerze seryjnym.** Port szeregowy trzeba wskazywać ścieżką `/dev/serial/by-id/`, a nie przez autowykrywanie. Zmienne środowiskowe zamiast wpisanych na sztywno portów pozwalają uruchomić ten sam kod na Raspberry Pi, na Windows i w trybie symulacji.
5. **Reset przy otwarciu portu jest obsłużony.** Zworka ARST resetuje mikrokontroler przy każdym otwarciu portu. Dzięki ponawianiu `PING` serwer łączy się poprawnie mimo resetu, a stan zapisany w EEPROM wraca po starcie układu.
6. **Najpierw przewody, potem program.** Na płytce uruchomieniowej przed szukaniem błędu w programie trzeba sprawdzić przewody i zworki: dwa źle wpięte przewody dawały objawy podobne do błędu w firmware.
7. **Usługa systemd działa bez uprawnień administratora.** Usługa uruchamia serwer z uprawnieniami zwykłego konta (grupa `dialout`) i restartuje go po awarii (`Restart=on-failure`). Ma własną nazwę, więc nie koliduje z usługami drugiej grupy.
8. **Emulator pozwala testować bez sprzętu.** Emulator z tym samym plikiem `firmware.hex` i zegarem 11,0592 MHz pozwolił sprawdzić cały system, w tym odłączenie płytki, bez zajmowania sprzętu. Serwer ma już API JSON, dziennik zdarzeń i strumień SSE, więc etap 4 może się skupić na interfejsie WWW, testach i pomiarach.
