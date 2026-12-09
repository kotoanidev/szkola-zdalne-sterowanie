---
zespol: Mikołaj Milcarz, Wiktor Selwon
etap: 2
nazwa: Komunikacja szeregowa (UART w ATmega32A na płytce ATB 1.05)
krotko: Komunikacja szeregowa UART
data: 18.11.2026
---

# Sprawozdanie – etap 2

<!-- Znaczniki pdf-rys / pdf-wzor dotyczą tylko wersji PDF; tools/md2docx.ps1 je pomija i zostawia rysunki ASCII oraz wzory w tekście. -->

## 1. Cel etapu

Celem etapu była konfiguracja interfejsu UART mikrokontrolera i nawiązanie dwukierunkowej komunikacji tekstowej z komputerem przez konwerter USB-UART, tak aby mikrokontroler reagował na komendy wysyłane z terminala (`1` – włącz, `0` – wyłącz).

Od tego etapu układ działa na płytce uruchomieniowej ATNEL ATB 1.05 z mikrokontrolerem ATmega32A zamiast ATmega8 na płytce stykowej z etapu 1. Płytka ma wbudowany konwerter USB-UART i programator, więc jeden kabel USB zasila układ, wgrywa program i przenosi komunikację szeregową. Rejestry UART, Timer1, Timer2, ADC i watchdoga mają w ATmega32A te same nazwy co w ATmega8, więc przeniesienie programu polegało głównie na zmianie pinów.

## 2. Wykaz zastosowanych urządzeń, narzędzi i oprogramowania

**Tabela 1.** Sprzęt, oprogramowanie i parametry pracy układu.

| Element | Opis i parametry |
|---|---|
| Płytka uruchomieniowa | ATNEL ATB rev 1.05 z mikrokontrolerem ATmega32A-PU (DIP-40) |
| Konwerter i programator | FT232RL (USB-UART) i USBasp wbudowane w płytkę, wspólne gniazdo USB-B |
| Elementy na płytce | diody LED1 i LED8, przycisk K1, potencjometr P1 (20 kΩ), czujnik temperatury DS18B20 (1-Wire) |
| Akcesoria | przewody połączeniowe, kabel USB |
| Narzędzia | avr-gcc 7.3.0 (z Arduino IDE), avrdude 8.0, GNU Make – komputer z Linuxem |
| Program | katalog `firmware/`, wersja 0.10.0 (4728 B flash, 14,4 %), wgrany poleceniem `make clean flash F_CPU=11059200UL` |
| Terminal szeregowy | skrypt w Pythonie z biblioteką pyserial, port `/dev/ttyUSB0` |
| Transmisja | 9600 bps, 8N1, bez kontroli przepływu, U2X = 1 |
| Zegar | kwarc 11,0592 MHz, `F_CPU = 11059200UL`, UBRR = 143 – prędkość 9600 bps bez błędu |
| Fusebity (odczyt) | lfuse `0xFF`, hfuse `0xDF`, lock `0xFF` |

## 3. Schemat połączeń / opis ideowy

### 3.1 Połączenia na płytce ATB 1.05

Komputer łączy się z płytką jednym kablem USB (rys. 1). Układ FT232RL na płytce zamienia USB na UART i jest połączony z wyprowadzeniami RXD (PD0) i TXD (PD1) mikrokontrolera przez zworki JP7 i JP6. Zworka VCCIO jest w pozycji TTL, więc linie UART mają poziom 5 V. Pozostałe elementy płytki łączy się z mikrokontrolerem zworkami albo przewodami (tabela 2).

<!-- pdf-rys: rys/etap2-schemat.svg -->
```
 Komputer – terminal 9600 bps 8N1
       │ kabel USB: zasilanie, port szeregowy, programator
 ┌─────┴────────────┐          ┌──────────────────────────────────────┐
 │ FT232RL          │          │ ATmega32A-PU (DIP-40)                │
 │ na płytce ATB    │          │ kwarc 11,0592 MHz                    │
 │                  │   JP7    │                                      │
 │              TXD ├─────────>┤ 14 PD0/RXD               PD5/OC1A 19 ├──> LED8 – dioda główna (PWM)
 │              RXD ├<─────────┤ 15 PD1/TXD               PC0      22 ├──> LED1 – dioda statusu
 │ VCCIO: TTL (5 V) │   JP6    │                          PD2      16 ├<── K1 (KEY1)
 └──────────────────┘          │                          PA0/ADC0 40 ├<── potencjometr P1
                               │                          PD3      17 ├<─> DS18B20 (1-Wire)
                               │                          PA1/ADC1 39 ├<── fotorezystor (etap 4)
                               └──────────────────────────────────────┘
```

**Rys. 1.** Schemat połączeń płytki ATB 1.05. Jeden kabel USB obsługuje konwerter FT232RL i programator USBasp; linia przerywana – wejście fotorezystora, podłączane w etapie 4.

**Tabela 2.** Przypisanie wyprowadzeń ATmega32A.

| Pin ATmega32A | Funkcja | Połączenie na płytce ATB |
|---|---|---|
| PD0 / RXD | odbiór UART | TXD FT232RL, zworka JP7 |
| PD1 / TXD | nadawanie UART | RXD FT232RL, zworka JP6 |
| PD5 / OC1A | dioda główna (PWM) | przewód do LED8, zworka J25 przy PC7 zdjęta |
| PC0 | dioda statusu | LED1, zworka J25 |
| PD2 | przycisk | przewód z J26 KEY1 (K1) |
| PA0 / ADC0 | potencjometr | przewód z pinu POT, zworka J30 nr 0 zdjęta |
| PD3 | czujnik DS18B20 | przewód z pinu 1Wire |

Wejście PA1 / ADC1 jest zarezerwowane dla fotorezystora, który dołożymy w etapie 4 (tryb AUTO). W etapie 2 nie był podłączony, dlatego odczyt `ldr` wynosił 0.

### 3.2 Ramka transmisji 8N1

Każdy znak jest przesyłany w ramce 8N1: bit startu (0), 8 bitów danych od najmłodszego, bez bitu parzystości, bit stopu (1). W spoczynku linia ma stan wysoki. Przy prędkości 9600 bps czas trwania jednego bitu i całej ramki wynosi:

<!-- pdf-wzor: (1) <math display="block"><msub><mi>t</mi><mtext>bit</mtext></msub><mo>=</mo><mfrac><mn>1</mn><mtext>BAUD</mtext></mfrac><mo>=</mo><mfrac><mn>1</mn><mn>9600</mn></mfrac><mtext>&#8201;s</mtext><mo>≈</mo><mn>104,2</mn><mtext>&#8201;µs</mtext></math> -->
t_bit = 1 / BAUD = 1 / 9600 s ≈ 104,2 µs     (1)

<!-- pdf-wzor: (2) <math display="block"><msub><mi>t</mi><mtext>ramki</mtext></msub><mo>=</mo><mn>10</mn><mo>⋅</mo><msub><mi>t</mi><mtext>bit</mtext></msub><mo>=</mo><mfrac><mn>10</mn><mn>9600</mn></mfrac><mtext>&#8201;s</mtext><mo>≈</mo><mn>1,04</mn><mtext>&#8201;ms</mtext></math> -->
t_ramki = 10 · t_bit = 10 / 9600 s ≈ 1,04 ms     (2)

Na rys. 2 pokazano przebieg na linii TXD komputera dla znaku `1` z instrukcji (kod ASCII 0x31).

<!-- pdf-rys: rys/etap2-ramka-uart.svg -->
```
 spocz. start b0 b1 b2 b3 b4 b5 b6 b7 stop spocz.
   1      0   1  0  0  0  1  1  0  0   1     1      znak „1” = 0x31 = 0011 0001b
```

**Rys. 2.** Ramka UART 8N1 dla znaku „1” (0x31) przy 9600 bps. Bity danych są nadawane od najmłodszego (LSB).

## 4. Kluczowy fragment kodu / Konfiguracja

### 4.1 Prędkość transmisji

Przy włączonym podwajaniu prędkości (U2X = 1) wartość rejestru UBRR i rzeczywistą prędkość transmisji opisują wzory:

<!-- pdf-wzor: (3) <math display="block"><mtext>UBRR</mtext><mo>=</mo><mfrac><msub><mi>f</mi><mtext>CPU</mtext></msub><mrow><mn>8</mn><mo>⋅</mo><mtext>BAUD</mtext></mrow></mfrac><mo>−</mo><mn>1</mn><mo>=</mo><mfrac><mrow><mn>11&#8201;059&#8201;200</mn></mrow><mrow><mn>8</mn><mo>⋅</mo><mn>9600</mn></mrow></mfrac><mo>−</mo><mn>1</mn><mo>=</mo><mn>143</mn></math> -->
UBRR = f_CPU / (8 · BAUD) − 1 = 11 059 200 / (8 · 9600) − 1 = 143     (3)

<!-- pdf-wzor: (4) <math display="block"><msub><mtext>BAUD</mtext><mtext>rz</mtext></msub><mo>=</mo><mfrac><msub><mi>f</mi><mtext>CPU</mtext></msub><mrow><mn>8</mn><mo>⋅</mo><mo>(</mo><mtext>UBRR</mtext><mo>+</mo><mn>1</mn><mo>)</mo></mrow></mfrac><mo>=</mo><mfrac><mrow><mn>11&#8201;059&#8201;200</mn></mrow><mrow><mn>8</mn><mo>⋅</mo><mn>144</mn></mrow></mfrac><mo>=</mo><mn>9600</mn><mtext>&#8201;bps</mtext></math> -->
BAUD_rz = f_CPU / (8 · (UBRR + 1)) = 11 059 200 / (8 · 144) = 9600 bps     (4)

Częstotliwość kwarcu 11,0592 MHz to dokładnie 1152 · 9600 Hz, więc dzielnik jest liczbą całkowitą, a prędkość nie ma błędu. W programie UBRR liczy się z `F_CPU` podanego w Makefile, z zaokrągleniem do najbliższej liczby całkowitej. Tabela 3 pokazuje, dlaczego `F_CPU` musi odpowiadać rzeczywistemu zegarowi układu.

**Tabela 3.** Wartość UBRR i prędkość transmisji (obliczenia ze wzorów 3 i 4).

| Wariant | F_CPU w programie | Zegar układu | UBRR | Prędkość rzeczywista | Błąd |
|---|---|---|---|---|---|
| symulator i testy (domyślnie w Makefile) | 1 MHz | 1 MHz | 12 | 9615 bps | +0,16 % |
| płytka ATB – program z `F_CPU=11059200UL` | 11,0592 MHz | 11,0592 MHz | 143 | 9600 bps | 0 % |
| płytka ATB – program dla 1 MHz | 1 MHz | 11,0592 MHz | 12 | 106 338 bps | +1008 % |

### 4.2 Inicjalizacja i odbiór UART

Odbiór działa na przerwaniach: każdy znak trafia do bufora kołowego, a pętla główna odczytuje go funkcją `uart_read()` (listing 1).

**Listing 1.** Inicjalizacja UART i przerwanie odbioru (`firmware/src/uart.c`).

```c
#define UBRR_VALUE ((F_CPU + 4 * UART_BAUD) / (8 * UART_BAUD) - 1)  // 143 przy 11,0592 MHz

void uart_init(void)
{
    UBRRH = (uint8_t)(UBRR_VALUE >> 8);
    UBRRL = (uint8_t)UBRR_VALUE;
    UCSRA = _BV(U2X);                                   // podwójna prędkość
    UCSRC = _BV(URSEL) | _BV(UCSZ1) | _BV(UCSZ0);       // 8N1
    UCSRB = _BV(RXEN) | _BV(TXEN) | _BV(RXCIE);         // odbiór, nadawanie, przerwanie RX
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

### 4.3 Obsługa znaków 1 i 0

Gdy bufor linii jest pusty, pojedynczy znak `1` albo `0` z instrukcji działa od razu, bez Entera (listing 2).

**Listing 2.** Obsługa pojedynczych znaków (`firmware/src/protocol.c`).

```c
if (len == 0 && !too_long && (c == '1' || c == '0')) {
    state_set_on(c == '1');
    reply_on();        // odpowiedź "OK on=1" lub "OK on=0"
    return 1;
}
```

### 4.4 Rozszerzenia zrealizowane w etapie 2

Opis komend i odpowiedzi jest w `docs/protokol.md`.

- **R3** – odbiór i nadawanie na przerwaniach z buforami kołowymi, komendy tekstowe (`PING`, `VER`, `ON`, `OFF`, `TOGGLE`, `PWM`, `MODE`, `TLIM`, `GET`), jedna linia odpowiedzi na komendę, zdarzenia `EVT` (start, przycisk, potencjometr, alarm temperatury).
- **R4** – pomiary ADC (potencjometr; kanał fotorezystora jest gotowy w programie, czujnik dołożymy w etapie 4, średnia z 16 próbek) oraz temperatura z czujnika DS18B20 (1-Wire, pomiar co 1 s, suma kontrolna CRC; `temp=ERR` przy braku odczytu), zwracane komendą `GET`.
- **R6** – watchdog (500 ms) oraz zapis stanu w EEPROM 2 s po ostatniej zmianie i przywrócenie go po restarcie.

## 5. Przebieg prac i napotkane problemy

### 5.1 Przebieg prac

1. Płytkę podłączono do komputera kablem USB. Zgłosiła się w systemie jako dwa urządzenia na jednym kablu: FT232R i USBasp.
2. Odczytano sygnaturę układu `1E 95 02`, która potwierdziła ATmega32A, oraz fusebity (bez ich zmiany).
3. Program zbudowano dla kwarcu 11,0592 MHz i wgrano poleceniem `make clean flash F_CPU=11059200UL`. Zapis przeszedł weryfikację (4728 B).
4. Zworki i przewody ustawiono według tabeli 2 (zworka J30 – patrz rozdz. 5.2).
5. W terminalu (9600 bps, 8N1) sprawdzono znaki `1` i `0`, komendy tekstowe, przycisk K1, potencjometr P1, czujnik DS18B20 i zapis stanu w EEPROM (tabela 4).

Komunikacja 9600 bps działała bez błędów od pierwszego uruchomienia. Dioda LED8 reagowała na znaki `1` i `0` z klawiatury, przycisk K1 przełączał diodę, obrót potencjometru P1 płynnie zmieniał jasność, a czujnik DS18B20 podał 25,9 °C. Stan zapisany w EEPROM wracał po resecie i po odłączeniu zasilania.

### 5.2 Napotkane problemy i ich rozwiązanie

**Inne fusebity niż zakładane.** Zamiast fabrycznego oscylatora RC 1 MHz układ pracuje na kwarcu 11,0592 MHz (lfuse `0xFF`), a JTAG jest wyłączony (hfuse `0xDF`). Przy programie zbudowanym dla 1 MHz UART nie działałby (tabela 3). Częstotliwość potwierdziliśmy bez zmiany fusebitów: sygnatura odczytuje się przy zegarze ISP 1,5 MHz, a to wymaga zegara układu powyżej 6 MHz. Program budujemy z `F_CPU=11059200UL`.

**Przypadkowe zdarzenia potencjometru.** Przed przełożeniem przewodów układ wysyłał ciągle zdarzenia `EVT POT` z jasnością skaczącą między 7 a 16 %. Wejście PA0 było wtedy połączone zworką J30 z wyświetlaczem 7-segmentowym, a potencjometr nie był podłączony. Po zdjęciu zworki J30 nr 0 i podłączeniu pinu POT do PA0 zdarzenia ustały.

## 6. Wnioski i weryfikacja działania

### 6.1 Weryfikacja działania

**Kryterium weryfikacji (instrukcja):** dioda reaguje na znaki wysyłane z klawiatury komputera.

**Tabela 4.** Wyniki weryfikacji w terminalu (9600 bps, 8N1).

| Wysłano | Oczekiwana reakcja | Wynik |
|---|---|---|
| (podłączenie USB / reset) | `EVT BOOT reset=... ver=0.10.0` | ✅ `EVT BOOT reset=EXT ver=0.10.0` – otwarcie portu resetuje układ przez zworkę ARST |
| `1` | dioda LED8 włączona, odpowiedź `OK on=1` | ✅ zgodnie z oczekiwaniem |
| `0` | dioda LED8 wyłączona, odpowiedź `OK on=0` | ✅ zgodnie z oczekiwaniem |
| `PING` | `PONG` | ✅ `PONG` |
| `VER` | `VER 0.10.0` | ✅ `VER 0.10.0` |
| `ON`, potem `PWM 30` | jasność płynnie zmienia się na 30 %, `OK pwm=30` | ✅ `OK on=1`, `OK pwm=30`, jasność zmienia się płynnie; po `PWM 100` LED8 świeci pełną jasnością |
| `GET` | linia `STATE on=... pwm=... pot=... ldr=... temp=...` z temperaturą z DS18B20 | ✅ `STATE on=0 pwm=50 mode=MANUAL pot=0 ldr=0 temp=25.9 alarm=0 tlim=50 up=4` |
| obrót potencjometru P1 | `EVT POT pwm=...`, zmiana jasności | ✅ zdarzenia `EVT POT`, jasność LED8 zmienia się płynnie |
| naciśnięcie K1 | `EVT BTN on=...`, zmiana stanu diody | ✅ zgodnie z oczekiwaniem |
| `ABC` | `ERR UNKNOWN` | ✅ `ERR UNKNOWN` |
| `PWM 150` | `ERR ARG` | ✅ `ERR ARG` |
| `PWM 60`, odczekać 2 s, odłączyć i podłączyć USB, `GET` | `EVT BOOT reset=POR ...`, w `STATE` `pwm=60` (stan z EEPROM) | ✅ zgodnie z oczekiwaniem; także po resecie z portu (`reset=EXT`) wrócił zapisany stan `on=1 pwm=30` |

**Wynik weryfikacji:** pozytywny. Dioda LED8 włącza się i wyłącza po wysłaniu z klawiatury znaków `1` i `0`, a mikrokontroler potwierdza każdą komendę odpowiedzią. Etap został zaliczony przez prowadzącego na płytce ATB 1.05 z ATmega32A.

### 6.2 Wnioski

1. **Zegar trzeba sprawdzić przed pierwszym wgraniem.** Przed pierwszym wgraniem programu trzeba odczytać fusebity. Wartość `F_CPU` musi odpowiadać rzeczywistemu zegarowi układu – na płytce ATB jest to kwarc 11,0592 MHz, a nie fabryczny oscylator RC 1 MHz. Przy tym kwarcu prędkość 9600 bps uzyskuje się bez błędu (UBRR = 143).
2. **Przeniesienie na ATmega32A było proste.** Wymagało tylko zmiany pinów i typu układu, bo rejestry UART, timerów, ADC i watchdoga mają te same nazwy co w ATmega8.
3. **Przerwania nie blokują programu.** Odbiór na przerwaniach z buforem kołowym pozwala jednocześnie przyjmować komendy, mierzyć temperaturę i obsługiwać przycisk bez blokowania pętli głównej. Pojedyncze znaki `1` / `0` spełniają wymaganie instrukcji, a komendy tekstowe z odpowiedziami przygotowują komunikację z serwerem w etapie 3.
4. **Zworki płytki trzeba sprawdzić przed użyciem pinu.** Wejście ADC połączone z innym układem na płytce uruchomieniowej daje przypadkowe odczyty.
5. **Stan przetrwa reset i zanik zasilania.** Zapis stanu w EEPROM i watchdog sprawiają, że po resecie i zaniku zasilania układ wraca do ostatniego stanu.
6. **Otwarcie portu resetuje układ.** Zworka ARST resetuje mikrokontroler przy każdym otwarciu portu szeregowego. Serwer w etapie 3 musi to uwzględnić – po otwarciu portu ponawia `PING` (do 3 razy), aż układ odpowie.
