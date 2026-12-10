# CLAUDE.md – zasady pracy w repozytorium

Projekt szkolny (Pracownia Urządzeń Techniki Komputerowej): **zdalny system sterowania urządzeniem niskonapięciowym przez sieć LAN**. Łańcuch: przeglądarka → Flask na Raspberry Pi 5 → płytka ATNEL ATB 1.05 (wbudowany FT232RL + ATmega32A) → LED (PWM), przycisk, potencjometr, fotorezystor, czujnik DS18B20. Etap 1 był na ATmega8 na płytce stykowej i zostaje bez zmian; od etapu 2 wszystko jest na ATB. Realizujemy wariant zaawansowany: rozszerzenia R1–R11 opisane w `docs/PLAN_PROJEKTU.md`.

Zespół:
- **Mikołaj Milcarz** – implementacja całości (firmware, serwer, front-end, montaż),
- **Wiktor Selwon** – przegląd kodu, weryfikacja, pomiary, dokumentacja i sprawozdania.

| Etap | Termin |
|---|---|
| 1. ATmega8 + GPIO | śr. 04.11.2026 |
| 2. UART | śr. 18.11.2026 |
| 3. Raspberry Pi + Flask | śr. 09.12.2026 |
| 4. Interfejs WWW, testy, dokumentacja | śr. 13.01.2027 |

Źródła prawdy:
- plan i terminy – `docs/PLAN_PROJEKTU.md`,
- sprzęt i piny – `docs/sprzet.md`,
- protokół i API – `docs/protokol.md`.

## Zasada nr 1: nie zgaduj, tylko pytaj

Faktów, których nie ma w repozytorium, nie zgaduj – zatrzymaj się i zapytaj użytkownika. Dotyczy to zwłaszcza:
- parametrów sprzętu: fusebitów i taktowania ATmega32A, polaryzacji diod i stanu zworek płytki ATB, systemu i podłączenia do sieci Raspberry Pi 5,
- przypisania pinów innego niż w `docs/sprzet.md`,
- adresów IP, nazw i zasad sieci szkolnej,
- terminów i wymagań prowadzącego,
- wyników pomiarów, testów, napotkanych problemów i wniosków.

W dokumentach brakujące dane oznaczaj `[DO UZUPEŁNIENIA]`. Otwarte kwestie są w `docs/PLAN_PROJEKTU.md`, sekcja 10.

## Bezpieczeństwo sprzętu

- **Nigdy nie zapisuj fusebitów ani lock bitów** bez wyraźnej zgody użytkownika w czacie. Makefile celowo ma tylko `make read-fuses`. Płytka ATB pracuje na kwarcu 11,0592 MHz (lfuse `0xFF`, hfuse `0xDF`, odczyt 18.11.2026), więc wgrywamy ją **zawsze** poleceniem `make clean flash F_CPU=11059200UL`. Domyślne 1 MHz w Makefile służy symulatorowi i testom.
- `make flash` i `make check` uruchamiaj tylko na prośbę użytkownika, bo układ może być akurat przebudowywany.
- Układ zasilamy z jednego źródła 5 V (na ATB: z kabla USB). GPIO Raspberry Pi nie łączymy bezpośrednio z mikrokontrolerem.

## Komputer szkolny – zero śladów

Komputer z kontem Windows `mikrokontrolery` jest szkolny i współdzielony. Na nim:
- **nie zmieniaj** globalnej konfiguracji gita (`git config --global`), nie uruchamiaj `gh auth setup-git` i nie zapisuj poświadczeń w Menedżerze poświadczeń Windows,
- logowanie do GitHuba i push wyłącznie przez `tools/github-tymczasowo.ps1`: `-Akcja Zaloguj`, potem `-Akcja Wypchnij`,
- **po zakończeniu pracy zawsze** `-Akcja Wyloguj` i sprawdź, że nic nie zostało,
- autor commitów ustawiony jest tylko lokalnie w repozytorium (`git config --local`),
- nie zapisuj pamięci Claude (auto-memory); trwała wiedza trafia do repozytorium (ten plik, `docs/`).

Na prywatnym komputerze domowym te ograniczenia nie obowiązują.

## Raspberry Pi 5 – wspólne z inną grupą

Na Raspberry Pi jest projekt innej grupy. Agent łączy się z nim przez SSH tylko tymczasowym kluczem z `tools/rpi-tymczasowo.ps1` (szczegóły i kolejność prac: `docs/etap3-uruchomienie.md`):
- `-Akcja Zaloguj` uruchamia użytkownik w swoim terminalu i sam wpisuje hasło – agent hasła nie wpisuje; potem agent wykonuje polecenia `ssh.exe -F "$env:TEMP\rpi-tymczasowy\ssh_config" -o BatchMode=yes rpi '...'` (albo `-Akcja Wykonaj`),
- **po zakończeniu pracy zawsze** `-Akcja Wyloguj` (usuwa klucz z Raspberry Pi i z `%TEMP%`),
- pracujemy tylko na swoim koncie albo w `~/szkola-zdalne-sterowanie`; cudzych plików, usług i procesów nie ruszamy,
- `sudo`, `apt`, restart, zatrzymanie cudzego serwera, zmiany w `/etc` i instalacja usługi – tylko po wyraźnej zgodzie użytkownika w czacie (na wspólnym koncie `sudo` może działać bez hasła),
- port szeregowy zawsze przez `SERIAL_PORT=/dev/serial/by-id/usb-FTDI_FT232R_USB_UART_...` naszej płytki, nigdy autowykrywanie (mogłoby otworzyć konwerter drugiej grupy),
- adresu IP i nazwy konta na Raspberry Pi nie zapisujemy w repozytorium,
- z laptopa spoza szkolnej sieci: Tailscale bez roota w katalogu repozytorium na malince (`server/deploy/tailscale.sh`, `docs/etap3-uruchomienie.md`, krok 11) – instalacja dopiero po zgodzie prowadzącego.

## Konwencje kodu

Ogólne:
- komentarze są minimalne i po polsku, tylko tam, gdzie kod sam nie wyjaśnia sensu; nazwy w kodzie po angielsku,
- UTF-8 i LF (patrz `.editorconfig`, `.gitattributes`); pliki `.ps1` mają CRLF i **tylko znaki ASCII** (Windows PowerShell 5.1 czyta pliki bez BOM jako ANSI).

Firmware (`firmware/`, C):
- kompilacja **bez ostrzeżeń** (`-Wall -Wextra`) na avr-gcc 7.3 (Arduino IDE) **i** WinAVR 4.3.3: standard gnu99, bez cech C11 (np. `_Static_assert`),
- `F_CPU` definiuje tylko Makefile (domyślnie 1 MHz; kod działa też przy 11,0592 MHz),
- piny wyłącznie według `docs/sprzet.md`, zdefiniowane w jednym miejscu (`firmware/include/pinout.h`); zmiana pinu = zmiana `docs/sprzet.md`, `pinout.h` i `sim/avrsim.c`,
- etap 1 jest zamrożony: `firmware/demo/etap1.c` i jego piny ATmega8 (`firmware/demo/pinout.h`) nie zmieniamy,
- zmienne współdzielone z przerwaniami są `volatile`, a wielobajtowe czytamy w `ATOMIC_BLOCK`; w przerwaniach żadnych opóźnień, w pętli głównej żadnych blokujących opóźnień (wyjątki: demonstracja w etapie 1 oraz mikrosekundowe czasy 1-Wire – co najwyżej reset albo jeden bajt na takt 1 ms),
- obliczenia całkowitoliczbowe, bez `printf` z float (ATmega32A: 32 KB flash, 2 KB RAM),
- kod dzielimy na moduły według peryferiów (UART, PWM, ADC, DS18B20, przycisk, protokół).

Protokół: `docs/protokol.md` to jedyne źródło prawdy. Zmiana protokołu oznacza zmianę firmware, serwera, testów i dokumentu w jednym commicie.

Serwer (`server/`, Python):
- Python 3.11+, Flask i pyserial; na Raspberry Pi tylko w venv (bez `sudo pip`),
- port szeregowy obsługuje jeden obiekt z blokadą; Flask korzysta wyłącznie z niego,
- konfiguracja przez zmienne środowiskowe, bez wpisanych na sztywno portów i adresów,
- tryb symulacji musi działać bez sprzętu (Windows i Linux): `SIMULATE=1` – model w Pythonie (`app/mcu_sim.py`, zachowuje się jak firmware), `SIMULATE=avr` – prawdziwy firmware w simavr (tylko Linux, `sim/`); zmiana logiki firmware = zmiana `mcu_sim.py`,
- testy `pytest` muszą przechodzić przed commitem dotyczącym serwera,
- wersje zależności przypinamy po pierwszym uruchomieniu na Raspberry Pi (etap 3).

Front-end:
- czysty HTML, CSS i JS, bez frameworków i bez CDN, bo strona musi działać w LAN bez internetu; pliki serwuje Flask,
- interfejs po polsku, czytelny także na telefonie.

## Dokumentacja i sprawozdania

- Sprawozdanie z etapu powstaje jako `docs/sprawozdania/etapN.md` (sekcje 1–6 jak w szablonie). Do `.docx` zamieniamy je poleceniem `tools/md2docx.ps1`; data w nagłówku = termin etapu.
- **Nigdy nie wymyślaj** wyników pomiarów, testów, zrzutów, problemów ani wniosków. Wpisuj tylko dane podane przez zespół.
- Po zmianie planu lub terminów aktualizuj razem `docs/PLAN_PROJEKTU.md`, ten plik i README, a potem wygeneruj ponownie `docs/PLAN_PROJEKTU.docx`.
- Materiały prowadzącego (`docs/materialy/`) są tylko lokalne (`.gitignore`) – nie publikujemy ich.
- Repozytorium jest publiczne: nie umieszczaj w nim adresów IP ani nazw sieci szkolnej, haseł, tokenów ani danych osobowych poza imionami i nazwiskami autorów.

## Git i GitHub

- Repozytorium: https://github.com/kotoanidev/szkola-zdalne-sterowanie (publiczne, wszelkie prawa zastrzeżone – `LICENSE`).
- Autor commitów: adres noreply GitHuba (`317747506+kotoanidev@users.noreply.github.com`), żeby prywatny e-mail nie był publiczny.
- `main` zawsze działa. Prace prowadzimy na gałęziach `etapN-krotki-opis`, a na komputerze domowym na jednej gałęzi `pelny-kod`; do `main` trafiają przez PR z listą kontrolną, przegląd Wiktora i merge.
- Commity po polsku, krótko, w trybie rozkazującym (np. „Dodaj obsługę UART”).
- Przed commitem: `make` w `firmware/` bez ostrzeżeń, a od etapu 3 także `pytest` w `server/`.
- Commit i push tylko na prośbę użytkownika, bo repozytorium jest publiczne. Wyjątek: na komputerze domowym, na gałęzi `pelny-kod`, commit i push po każdej istotnej zmianie bez pytania (komputer szkolny pobiera kod przez `git pull`). Merge do `main` i PR tylko na prośbę.

## Polecenia

```
cd firmware
make             # kompilacja -> build/firmware.hex
make clean flash F_CPU=11059200UL  # wgranie na płytkę ATB przez USBasp (kwarc 11,0592 MHz)
make check       # test programatora (sygnatura)
make read-fuses  # odczyt fusebitów (tylko odczyt)
make toolchain   # który avr-gcc / avrdude jest używany
make demo        # program demonstracyjny etapu 1 dla ATmega8 (make flash-demo – wgranie)

cd server
.venv/bin/python -m pytest          # testy (firmware w simavr tylko po make -C sim)
SIMULATE=1 .venv/bin/python -m app  # serwer z symulatorem, http://localhost:5000
SIMULATE=avr .venv/bin/python -m app

make -C sim       # tylko Linux: simavr + sim/build/avrsim (raz)
make -C sim test  # testy prawdziwego firmware w simavr

powershell -NoProfile -ExecutionPolicy Bypass -File tools\md2docx.ps1 docs\sprawozdania\etap1.md
powershell -NoProfile -ExecutionPolicy Bypass -File tools\rpi-tymczasowo.ps1 -Akcja Zaloguj -Adres ADRES -Uzytkownik KONTO
powershell -NoProfile -ExecutionPolicy Bypass -File tools\rpi-tymczasowo.ps1 -Akcja Wgraj    # kod (HEAD) na Raspberry Pi + server/deploy/instaluj.sh
powershell -NoProfile -ExecutionPolicy Bypass -File tools\rpi-tymczasowo.ps1 -Akcja Status
powershell -NoProfile -ExecutionPolicy Bypass -File tools\rpi-tymczasowo.ps1 -Akcja Wyloguj
powershell -NoProfile -ExecutionPolicy Bypass -File tools\github-tymczasowo.ps1 -Akcja Zaloguj
powershell -NoProfile -ExecutionPolicy Bypass -File tools\github-tymczasowo.ps1 -Akcja Wypchnij
powershell -NoProfile -ExecutionPolicy Bypass -File tools\github-tymczasowo.ps1 -Akcja Wyloguj
```

Komputer szkolny (stan na 28.10.2026):
- jest WinAVR 20100110 (make 3.81, avr-gcc 4.3.3, avrdude 5.10) w PATH, Arduino IDE (avr-gcc 7.3, avrdude 8.0) i Git,
- nie ma Pythona, Worda ani zainstalowanego `gh`; `gh` uruchamiamy tylko tymczasowo skryptem,
- Makefile sam wybiera toolchain z Arduino IDE, a gdy go nie ma, korzysta z PATH.
