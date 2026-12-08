---
zespol: Mikołaj Milcarz, Wiktor Selwon
etap: 2
nazwa: Komunikacja szeregowa (UART w ATmega8)
data: 18.11.2026
---

# Sprawozdanie – etap 2

<!-- Konwersja do .docx: tools\md2docx.ps1 docs\sprawozdania\etap2.md -->

## 1. Cel etapu

Celem etapu była konfiguracja interfejsu UART w mikrokontrolerze ATmega8 i nawiązanie dwukierunkowej komunikacji tekstowej z komputerem przez konwerter USB-UART, tak aby mikrokontroler reagował na komendy wysyłane z terminala: `1` – włącz, `0` – wyłącz.

Realizujemy wariant zaawansowany, więc w etapie 2 wykonaliśmy także rozszerzenia z planu projektu:
- **R3** – odbiór i nadawanie na przerwaniach z buforami kołowymi, komendy tekstowe z odpowiedziami oraz zdarzenia wysyłane przez mikrokontroler samodzielnie (specyfikacja w `docs/protokol.md`),
- **R4** – pomiary ADC (potencjometr, fotorezystor, czujnik temperatury) zwracane w odpowiedzi na komendę `GET`,
- **R6** – watchdog oraz zapis ostatniego stanu w pamięci EEPROM i jego przywracanie po zaniku zasilania.

## 2. Wykaz zastosowanych urządzeń, narzędzi i oprogramowania

- **Sprzęt (projekt układu):**
  - układ z etapu 1: ATmega8 (DIP-28) taktowany fabrycznym oscylatorem RC 1 MHz, programator USBasp, dioda główna (PB1) i dioda statusu (PD7) z rezystorami 330 Ω, przycisk (PD2),
  - konwerter USB-UART w wersji uniwersalnej (CH340 / CP2102 / FT232RL / PL2303), ustawiony na poziomy logiczne 5 V,
  - potencjometr 10 kΩ (ADC0), fotorezystor z rezystorem 10 kΩ (ADC1), czujnik temperatury LM35 (ADC2; typ czujnika wybiera stała `TEMP_SENSOR` w `firmware/include/config.h`, alternatywą jest NTC 10 kΩ),
  - kondensatory 100 nF na wyprowadzeniach AVCC i AREF.
- **Oprogramowanie i narzędzia:**
  - avr-gcc 7.3.0, avr-libc 2.0.0, GNU Make – kompilacja poleceniem `make` (standard gnu99, `-Os -Wall -Wextra`, `F_CPU = 1000000UL`),
  - avrdude i USBasp – wgrywanie poleceniem `make flash`,
  - simavr 1.8 z nakładką `sim/avrsim` – emulator ATmega8 1 MHz, który wykonuje ten sam plik `firmware.hex`; UART emulatora jest widoczny w systemie jako port szeregowy, a przycisk, potencjometr, fotorezystor i czujnik temperatury są wirtualne,
  - terminal szeregowy (Python 3.13 z biblioteką pyserial 3.5) oraz pytest 9.2 – testy automatyczne,
  - Git i GitHub – kod w repozytorium projektu.
- **Parametry transmisji:** 9600 bps, 8 bitów danych, bez parzystości, 1 bit stopu (8N1), bez kontroli przepływu. Do mikrokontrolera linie kończy `\n` (znak `\r` jest pomijany), z mikrokontrolera `\r\n`.

## 3. Schemat połączeń / opis ideowy

```
 Komputer – terminal 9600 bps 8N1
        |  USB
 Konwerter USB-UART (zworka 5 V)
   TXD  ---------------------->  PD0 / RXD  (pin 2)
   RXD  <----------------------  PD1 / TXD  (pin 3)
   GND  -----------------------  GND        (piny 8, 22)
                                 ATmega8 @ 1 MHz (RC)
                                  PB1 / OC1A (15) --330 Ω--> dioda główna (PWM)
                                  PD7 (13)        --330 Ω--> dioda statusu
                                  PD2 (4)         <-- przycisk do GND
                                  PC0 / ADC0 (23) <-- suwak potencjometru 10 kΩ
                                  PC1 / ADC1 (24) <-- dzielnik: fotorezystor / 10 kΩ
                                  PC2 / ADC2 (25) <-- wyjście LM35
                                  AVCC (20) = +5 V, 100 nF do GND
                                  AREF (21) -- 100 nF do GND
```

Połączenia dodane w etapie 2 (zgodnie z `docs/sprzet.md` i `firmware/include/pinout.h`):

| Pin | Port / funkcja | Podłączenie |
|---|---|---|
| 2 | PD0 / RXD | ← TXD konwertera USB-UART |
| 3 | PD1 / TXD | → RXD konwertera USB-UART |
| 20 | AVCC | +5 V, kondensator 100 nF do GND |
| 21 | AREF | kondensator 100 nF do GND (odniesienie ADC = AVCC) |
| 23 | PC0 / ADC0 | suwak potencjometru 10 kΩ (skrajne wyprowadzenia: +5 V i GND) |
| 24 | PC1 / ADC1 | fotorezystor od +5 V, rezystor 10 kΩ do GND |
| 25 | PC2 / ADC2 | wyjście czujnika LM35 |

Zasady połączenia:
- linie danych łączymy na krzyż (TXD konwertera do RXD mikrokontrolera i odwrotnie), a masy konwertera i układu są wspólne,
- układ zasilamy z jednego źródła 5 V: z USBasp podczas programowania albo z konwertera, nigdy z obu naraz,
- konwerter ustawiamy na 5 V; konwerter tylko 3,3 V wymaga dzielnika 1 kΩ / 2 kΩ na linii TXD mikrokontrolera, jeśli jego wejście nie toleruje 5 V,
- piny ISP (PB3–PB5, RESET) pozostają wolne, więc program można wgrywać bez rozłączania konwertera.

## 4. Kluczowy fragment kodu / Konfiguracja

**Prędkość transmisji.** Przy zegarze 1 MHz zwykły tryb UART nie pozwala uzyskać 9600 bps z akceptowalnym błędem, dlatego włączyliśmy tryb podwójnej prędkości (U2X):

| Tryb | UBRR | Rzeczywista prędkość | Błąd |
|---|---|---|---|
| zwykły (dzielnik 16) | 6 | 1 000 000 / (16 · 7) = 8929 bps | −7,0 % |
| zwykły (dzielnik 16) | 5 | 1 000 000 / (16 · 6) = 10 417 bps | +8,5 % |
| **U2X (dzielnik 8)** | **12** | **1 000 000 / (8 · 13) = 9615 bps** | **+0,16 %** |

Inicjalizacja i odbiór na przerwaniach (`firmware/src/uart.c`):

```c
#define UBRR_VALUE ((F_CPU + 4 * UART_BAUD) / (8 * UART_BAUD) - 1)   // = 12

void uart_init(void)
{
    UBRRH = (uint8_t)(UBRR_VALUE >> 8);
    UBRRL = (uint8_t)UBRR_VALUE;
    UCSRA = _BV(U2X);                                    // podwójna prędkość
    UCSRC = _BV(URSEL) | _BV(UCSZ1) | _BV(UCSZ0);        // 8N1
    UCSRB = _BV(RXEN) | _BV(TXEN) | _BV(RXCIE);          // odbiór, nadawanie, przerwanie RX
}

ISR(USART_RXC_vect)
{
    char c = UDR;
    uint8_t next = (rx_head + 1) & RX_MASK;

    // Przy przepełnieniu znak przepada, komenda dostanie ERR
    if (next != rx_tail) {
        rx_buf[rx_head] = c;
        rx_head = next;
    }
}
```

Obsługa znaków `1` i `0` zgodnie z instrukcją, bez naciskania Entera (`firmware/src/protocol.c`):

```c
// Zgodność z instrukcją: pojedyncze 1 / 0 działa od razu, bez Entera
if (len == 0 && !too_long && (c == '1' || c == '0')) {
    state_set_on(c == '1');
    reply_on();                 // odpowiedź "OK on=1" albo "OK on=0"
    return 1;
}
```

Pętla główna nie czeka na znaki. Odbiera to, co jest w buforze, mierzy ADC i wykonuje zadania co 1 ms, a watchdog jest kasowany w każdym obiegu (`firmware/src/main.c`):

```c
wdt_enable(WDTO_500MS);
...
for (;;) {
    wdt_reset();
    while (uart_read(&c))
        protocol_rx(c);
    adc_poll();
    now = timer_ms16();
    while (last != now)
        tick(++last);           // przycisk, PWM, zapis EEPROM, dioda statusu, pomiary
}
```

Rozwiązania rozszerzeń:
- **R3:** bufor odbiorczy 32 B i nadawczy 128 B (przerwania `USART_RXC` i `USART_UDRE`). Komenda to linia do 32 znaków, a na każdą przychodzi dokładnie jedna odpowiedź: `OK ...`, `PONG`, `VER ...`, `STATE ...` albo `ERR <kod>`. Zmiany lokalne mikrokontroler zgłasza sam liniami `EVT` (`BOOT`, `BTN`, `POT`, `TEMP`).
- **R4:** ADC z odniesieniem AVCC i preskalerem 8 (125 kHz) mierzy kanały kolejno, bez blokowania programu. Z każdego kanału liczona jest średnia z 16 próbek, a pierwszy pomiar po zmianie kanału jest odrzucany. Temperaturę z LM35 (10 mV/°C) przeliczamy na liczbach całkowitych, w dziesiątych częściach stopnia.
- **R6:** watchdog 500 ms. Przyczynę resetu (`POR`, `EXT`, `WDT`, `BOR`) mikrokontroler podaje w zdarzeniu `EVT BOOT`. Stan (`on`, `pwm`, `mode`, `tlim`) zapisujemy w EEPROM 2 s po ostatniej zmianie, po jednym bajcie na takt i tylko wtedy, gdy bajt się zmienił. Poprawność zapisu sprawdzają znacznik (0x5A) i suma kontrolna; przy błędzie przyjmowane są wartości domyślne.

Zajętość pamięci (`make`, avr-gcc 7.3.0, kompilacja bez ostrzeżeń):

| Pamięć | Zajęte | Dostępne | Wykorzystanie |
|---|---|---|---|
| Flash (program) | 4046 B | 8192 B | 49,4 % |
| RAM (dane) | 246 B | 1024 B | 24,0 % |
| EEPROM | 6 B | 512 B | 1,2 % |

## 5. Przebieg prac i napotkane problemy

- **Co poszło zgodnie z planem:**
  - minimum z instrukcji: mikrokontroler reaguje na znaki `1` i `0` od razu po ich wysłaniu, bez Entera, i potwierdza każdą zmianę odpowiedzią,
  - wszystkie rozszerzenia zaplanowane na etap 2 (R3, R4, R6) zostały wykonane w tym etapie, bez przesuwania do kolejnych,
  - kod podzielony na moduły według peryferiów (`uart`, `protocol`, `adc`, `sensors`, `state`, `timer`, `pwm`, `button`), a piny zdefiniowane w jednym miejscu (`pinout.h`),
  - firmware kompiluje się bez ostrzeżeń i zajmuje połowę pamięci programu, więc zostaje zapas na etap 4,
  - wszystkie testy automatyczne firmware przechodzą: 12 testów prawdziwego `firmware.hex` w emulatorze simavr i 13 testów modelu mikrokontrolera w Pythonie.
- **Napotkane trudności i sposób ich rozwiązania:**
  - **Prędkość UART przy 1 MHz.** W zwykłym trybie błąd prędkości wynosiłby −7,0 % albo +8,5 %, a karta katalogowa ATmega8 zaleca błąd nie większy niż ok. 2 %. Rozwiązanie: tryb U2X i UBRR = 12 (błąd +0,16 %), bez zmiany fusebitów. Na wypadek odchyłki oscylatora RC przygotowaliśmy programową korektę rejestru `OSCCAL` (`OSCCAL_VALUE` w `config.h`).
  - **Kolejność konfiguracji Timer2.** W emulatorze takt 1 ms nie działał poprawnie, gdy rejestr porównania `OCR2` był zapisywany przed ustawieniem trybu CTC. Zmieniliśmy kolejność: najpierw `TCCR2`, potem `OCR2`.
  - **Zapis EEPROM blokowałby program.** Zapis jednego bajtu trwa ok. 8,5 ms, więc zapis całego stanu naraz wstrzymałby UART i płynne zmiany jasności. Rozwiązanie: zapis po jednym bajcie, gdy pamięć jest gotowa (`eeprom_is_ready()`), z opóźnieniem 2 s po ostatniej zmianie. Opóźnienie oszczędza też trwałość EEPROM przy szybkich zmianach suwakiem.
  - **Wolne dzielenie 32-bitowe.** Przy 1 MHz wypisywanie liczb przez dzielenie 32-bitowe byłoby wolne. Funkcja `uart_put_uint` używa dzielenia 16-bitowego, a 32-bitowe tylko dla dużych wartości (czas pracy `up`).
  - **Testowanie resetu w emulatorze.** simavr 1.8 kończył działanie błędem przy resecie (także od watchdoga), a jego wewnętrzny pull-up nadpisywał stan wirtualnego przycisku. Oba problemy poprawiliśmy w symulatorze (`sim/Makefile`, `sim/avrsim.c`), bez zmian w firmware. Dopiero potem można było sprawdzić zanik zasilania i przywracanie stanu z EEPROM.

## 6. Wnioski i weryfikacja działania

**Kryterium weryfikacji (instrukcja):** dioda reaguje na znaki wysyłane z klawiatury komputera.

**Sposób weryfikacji:** plik `firmware.hex` (ten sam, który wgrywa `make flash`) uruchomiliśmy na emulatorze ATmega8 1 MHz (simavr 1.8, `sim/avrsim`). Do UART emulatora podłączyliśmy terminal 9600 bps 8N1. Stan diody głównej odczytywaliśmy z wyjścia PB1 jako wypełnienie PWM w zakresie 0–1. Przy jasności 50 % wypełnienie wynosi 0,25, bo firmware stosuje korekcję gamma: wypełnienie = jasność².

### Weryfikacja wg instrukcji

| Wysłano | Oczekiwana reakcja | Wynik |
|---|---|---|
| `1` | dioda włączona, odpowiedź `OK on=1` | `OK on=1`, PB1: wypełnienie 0,250 (jasność 50 %) – **zgodny** |
| `0` | dioda wyłączona, odpowiedź `OK on=0` | `OK on=0`, PB1: wypełnienie 0,000 – **zgodny** |
| `1` (powtórnie) | dioda włączona, odpowiedź `OK on=1` | `OK on=1`, PB1: wypełnienie 0,250 – **zgodny** |
| `0` (powtórnie) | dioda wyłączona, odpowiedź `OK on=0` | `OK on=0`, PB1: wypełnienie 0,000 – **zgodny** |

### Testy rozszerzeń R3, R4, R6

| Test | Wysłano / działanie | Odpowiedź mikrokontrolera | Wynik |
|---|---|---|---|
| Start układu | włączenie zasilania | `EVT BOOT reset=POR ver=0.9.0` | zgodny |
| Test łącza | `PING` | `PONG` | zgodny |
| Wersja firmware | `VER` | `VER 0.9.0` | zgodny |
| Włączenie | `ON` | `OK on=1`, PB1: 0,250 | zgodny |
| Jasność 100 % | `PWM 100` | `OK pwm=100`, PB1: 1,000 | zgodny |
| Jasność 50 % | `PWM 50` | `OK pwm=50`, PB1: 0,250 | zgodny |
| Przełączanie | `TOGGLE`, `TOGGLE` | `OK on=0`, `OK on=1` | zgodny |
| Tryb pracy | `MODE AUTO`, `MODE MANUAL` | `OK mode=AUTO`, `OK mode=MANUAL` | zgodny |
| Próg alarmu | `TLIM 30` | `OK tlim=30` | zgodny |
| Pełny stan | `GET` | `STATE on=1 pwm=50 mode=MANUAL pot=512 ldr=500 temp=22.0 alarm=0 tlim=30 up=15` | zgodny |
| Wyłączenie | `OFF` | `OK on=0`, PB1: 0,000 | zgodny |
| Nieznana komenda | `FOO` | `ERR UNKNOWN` | zgodny |
| Zły lub zbędny argument | `PWM`, `PWM 101`, `MODE X`, `TLIM 126`, `PING 1` | `ERR ARG` (każda z pięciu) | zgodny |
| Za długa linia | 33 znaki | `ERR TOOLONG` | zgodny |
| Zanik zasilania (R6) | `ON`, `PWM 70`, `TLIM 40`, po 2,6 s odłączenie zasilania | `EVT BOOT reset=POR ver=0.9.0`, następnie `GET`: `on=1 pwm=70 ... tlim=40` | zgodny – stan przywrócony z EEPROM |
| Reset przyciskiem (R6) | stan niski na RESET | `EVT BOOT reset=EXT ver=0.9.0` | zgodny |
| Watchdog (R6) | ok. 30 s ciągłej pracy z komendami i pomiarami | licznik `up` rośnie bez przerw (15 → 30 s), brak `EVT BOOT reset=WDT` | zgodny – brak niezamierzonych resetów |

Pomiary ADC (R4) – zadane napięcia na wejściach wirtualnych i odczyt komendą `GET`:

| Potencjometr (ADC0) | Fotorezystor (ADC1) | Temperatura zadana | Odczyt `GET` |
|---|---|---|---|
| 0 | 0 | 20,0 °C | `pot=0 ldr=0 temp=19.5`, jasność `pwm=0` |
| 512 | 500 | 22,0 °C | `pot=512 ldr=500 temp=22.0`, jasność `pwm=50` |
| 1023 | 1023 | 30,0 °C | `pot=1023 ldr=1023 temp=29.8`, jasność `pwm=100` |

Testy automatyczne (`pytest`): 12 testów firmware w simavr (komendy i błędy, znaki `1` / `0`, PWM z korekcją gamma i płynnym przejściem, przycisk, potencjometr, tryb AUTO, alarm temperatury, zanik zasilania, przyczyna resetu, połączenie z serwerem) oraz 13 testów modelu w Pythonie – wszystkie zaliczone.

Zapis sesji z terminala (`>` – wysłano, `<` – odebrano):

```
< EVT BOOT reset=POR ver=0.9.0
> 1              < OK on=1          PB1: wypełnienie 0,250
> 0              < OK on=0          PB1: wypełnienie 0,000
> 1              < OK on=1          PB1: wypełnienie 0,250
> 0              < OK on=0          PB1: wypełnienie 0,000
> PING           < PONG
> VER            < VER 0.9.0
> ON             < OK on=1
> PWM 100        < OK pwm=100
> PWM 50         < OK pwm=50
> TOGGLE         < OK on=0
> TOGGLE         < OK on=1
> MODE AUTO      < OK mode=AUTO
> MODE MANUAL    < OK mode=MANUAL
> TLIM 30        < OK tlim=30
> GET            < STATE on=1 pwm=50 mode=MANUAL pot=512 ldr=500 temp=22.0 alarm=0 tlim=30 up=15
> OFF            < OK on=0
> FOO            < ERR UNKNOWN
> PWM 101        < ERR ARG
```

**Wynik weryfikacji:** kryterium z instrukcji jest spełnione. Dioda włącza się po wysłaniu znaku `1` i wyłącza po `0`, a mikrokontroler potwierdza każdą zmianę odpowiedzią. Rozszerzenia R3, R4 i R6 działają zgodnie ze specyfikacją w `docs/protokol.md`.

**Wnioski:**
- Przy fabrycznym taktowaniu 1 MHz transmisja 9600 bps wymaga trybu U2X. Bez niego błąd prędkości (7–8,5 %) uniemożliwiłby odbiór znaków, a zmiana fusebitów nie była potrzebna.
- Odbiór na przerwaniach z buforem kołowym sprawia, że program nie czeka na znaki: pomiary, płynne zmiany jasności i przycisk działają w trakcie transmisji. Bufor nadawczy 128 B mieści najdłuższą odpowiedź (`STATE ...`, ok. 90 znaków), więc wysłanie odpowiedzi nie zatrzymuje pętli głównej.
- Tryb pojedynczych znaków `1` / `0` i komendy tekstowe działają jednocześnie: pojedynczy znak na początku linii działa od razu, a dłuższe komendy kończy Enter. W Serial Monitorze Arduino IDE `1` / `0` działają przy każdym ustawieniu zakończenia linii, a komendy wymagają „Newline” lub „Both NL & CR”.
- Znak `1` przywraca ostatnią ustawioną jasność, a nie zawsze 100 %. Domyślne 50 % daje wypełnienie 25 %, bo korekcja gamma wyrównuje odczuwalne zmiany jasności.
- Rozdzielczość pomiaru temperatury z LM35 przy odniesieniu 5 V wynosi ok. 0,5 °C (1 LSB = 5000 mV / 1024 ≈ 4,9 mV), stąd odczyty 19,5 °C i 29,8 °C dla 20,0 °C i 30,0 °C. Do sygnalizacji przekroczenia progu to wystarcza. Dokładniejszy pomiar dałoby odniesienie 2,56 V, ale potencjometr i fotorezystor potrzebują pełnego zakresu 0–5 V, więc zostajemy przy AVCC.
- Zapis do EEPROM z opóźnieniem 2 s chroni pamięć przed zużyciem. Zmiana wprowadzona w ostatnich 2 s przed zanikiem zasilania nie zostanie jednak zapamiętana – przyjmujemy to świadomie.
- Emulator wykonuje ten sam plik `firmware.hex` co układ, dlatego pozwolił sprawdzić logikę i taktowanie programu, w tym reset i zanik zasilania, których nie da się wygodnie powtarzać na płytce. Zapas wobec tolerancji oscylatora RC zapewniają tryb U2X (+0,16 %) i przygotowana korekta `OSCCAL`.
- Protokół z odpowiedziami `klucz=wartość` i zdarzeniami `EVT` jest gotowy do użycia przez serwer na Raspberry Pi w etapie 3.
