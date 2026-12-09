# Etap 3 – uruchomienie na wspólnym Raspberry Pi 5

Lista kroków na zajęcia z Raspberry Pi (termin etapu: **śr. 09.12.2026**). Po każdym kroku zapisujemy wynik – lista danych do sprawozdania jest w kroku 8. Ogólny opis serwera: README, rozdz. „Serwer na Raspberry Pi”.

## Stan prac (02.12.2026)

Zrobione na komputerze szkolnym z płytką ATB podłączoną przez USB (Windows, przenośny Python 3.11.9 w `%TEMP%`, usunięty po pracy):
- `pytest`: 30 testów zaliczonych, 13 pominiętych (simavr tylko na Linuksie),
- serwer sam wykrył FT232R i połączył się z firmware 0.10.0; po odłączeniu i podłączeniu USB połączył się ponownie (R7),
- LED8 reaguje na `/on`, `/off` i jasność 10 / 50 / 100 %; `/on` przy jasności 0 % ustawia 100 % (poprawka serwera z tego dnia),
- K1 wysyła `EVT BTN`, DS18B20 podaje temperaturę,
- przewody na płytce poprawione (opis w `docs/sprzet.md`, rozdz. 3).

Zostało:
1. **Potencjometr P1:** brak odczytu (`pot=0`, brak `EVT POT`) – sprawdzić pomarańczowy przewód POT → PA0 (`docs/sprzet.md`, rozdz. 6).
2. **Raspberry Pi** – kroki 0–7 poniżej: ustalenia z drugą grupą, dostęp SSH, `-Akcja Wgraj`, weryfikacja z komputera ucznia, autostart.
3. Wyniki z Raspberry Pi do `docs/sprawozdania/etap3.md`, przypięcie wersji bibliotek w `server/requirements.txt` (CLAUDE.md), `.docx` sprawozdania.
4. **Tailscale** (dodane 09.12.2026): zdalny dostęp do Raspberry Pi z laptopa spoza szkolnej sieci – krok 11; najpierw zgoda prowadzącego.

## Raspberry Pi jest wspólne z inną grupą

Na Raspberry Pi 5 jest już projekt innej grupy. Dlatego:
- **nie** wgrywamy nowego systemu na kartę, nie robimy `apt upgrade`, nie restartujemy Raspberry Pi i nie zatrzymujemy cudzych usług bez zgody drugiej grupy,
- pracujemy na własnym koncie, a jeśli go nie dostaniemy – wyłącznie w katalogu `~/szkola-zdalne-sterowanie`; cudzych plików nie ruszamy,
- port szeregowy wskazujemy **zawsze** zmienną `SERIAL_PORT` po numerze seryjnym naszego FT232R (`/dev/serial/by-id/...`). Autowykrywanie mogłoby otworzyć konwerter drugiej grupy, a otwarcie portu może zresetować ich mikrokontroler,
- port HTTP 5000 wymaga instrukcja; jeśli zajmuje go serwer drugiej grupy, uzgadniamy podział (krok 0).

## 0. Przed zajęciami – ustalić z prowadzącym i drugą grupą

- Adres albo nazwa Raspberry Pi w sieci, połączenie (Ethernet / Wi-Fi) i sposób nadania adresu IP.
- Czy dostaniemy własne konto (np. `zdalne`, w grupie `dialout`) i kto ma uprawnienia `sudo` – potrzebne raz: do usługi autostartu i ewentualnie do `apt install git python3-venv`.
- Na jakim porcie działa serwer drugiej grupy i czy ma autostart. Propozycja: na co dzień nasz serwer na porcie 5001, na weryfikację etapu – port 5000 po czasowym zatrzymaniu ich serwera albo zgoda prowadzącego na 5001.
- Jakie konwertery USB-UART podłącza druga grupa i czy ich program sam wyszukuje porty szeregowe.
- Czy i kiedy wolno zrestartować Raspberry Pi (test autostartu R10).
- Czy Raspberry Pi ma dostęp do internetu (`git clone`, `pip install`).

Odpowiedzi zapisujemy poza repozytorium – nie publikujemy adresów ani nazw sieci szkolnej.

## 1. Własne konto (robi osoba z `sudo`, za zgodą drugiej grupy)

```bash
sudo adduser zdalne
sudo usermod -aG dialout zdalne
```

Bez własnego konta pracujemy na wspólnym, tylko w `~/szkola-zdalne-sterowanie`. Dalej `KONTO` oznacza konto, na którym działa nasz serwer.

## 2. Dostęp SSH dla nas i agenta Claude Code

Na komputerze szkolnym, w PowerShell, z katalogu repozytorium:

```
powershell -NoProfile -ExecutionPolicy Bypass -File tools\rpi-tymczasowo.ps1 -Akcja Zaloguj -Adres ADRES -Uzytkownik KONTO
```

- Hasło konta wpisujesz sam, raz. Skrypt tworzy tymczasowy klucz w `%TEMP%\rpi-tymczasowy` i dopisuje go do `~/.ssh/authorized_keys` tego konta. Na wspólnym koncie robimy to tylko za zgodą drugiej grupy.
- Potem agent Claude Code wykonuje polecenia na Raspberry Pi przez SSH kluczem (bez hasła). Sprawdzenie: `-Akcja Status`, ręczne logowanie: `ssh -F $env:TEMP\rpi-tymczasowy\ssh_config rpi`.
- **Na koniec pracy zawsze** `-Akcja Wyloguj`: usuwa klucz z Raspberry Pi i z komputera szkolnego.

## 3. Rozpoznanie – bez zmian w systemie

```bash
cat /etc/os-release | head -4
python3 --version
hostname -I
git --version && python3 -m venv --help > /dev/null && echo "venv OK"
ss -ltn | grep -E ':50[0-9]{2}'                          # zajęte porty 5000-5099 (serwer drugiej grupy?)
systemctl list-units --type=service --state=running     # usługi działające w systemie
ls -l /dev/serial/by-id/                                 # konwertery USB-UART PRZED podłączeniem naszej płytki
```

Brak `git` albo `venv`: `sudo apt install -y git python3-venv` – tylko instalacja, bez `upgrade`, za zgodą drugiej grupy.

## 4. Wgranie kodu i instalacja serwera

Jedno z dwóch – wynik jest ten sam:

- **z komputera szkolnego** (po kroku 2; może to zrobić agent Claude Code) – kopiuje ostatni commit do `~/szkola-zdalne-sterowanie` i od razu uruchamia instalację:

  ```
  powershell -NoProfile -ExecutionPolicy Bypass -File tools\rpi-tymczasowo.ps1 -Akcja Wgraj
  ```

- **na Raspberry Pi** (potrzebny dostęp do GitHuba):

  ```bash
  cd ~
  git clone https://github.com/kotoanidev/szkola-zdalne-sterowanie.git
  bash szkola-zdalne-sterowanie/server/deploy/instaluj.sh
  ```

Skrypt `server/deploy/instaluj.sh` nie używa `sudo`: sprawdza Pythona (3.11+), tworzy `.venv`, instaluje biblioteki, uruchamia `pytest` (R8: oczekiwane „passed”, testy simavr „skipped”), wypisuje wersje do sprawozdania, znajduje nasz FT232R w `/dev/serial/by-id/` i sprawdza, czy port 5000 jest wolny. Na końcu podaje gotowe polecenie uruchomienia. Wszystko (biblioteki w `.venv`) zostaje w naszym katalogu i nie wpływa na projekt drugiej grupy. Pakiety pobiera z internetu (pypi.org).

## 5. Podłączenie płytki ATB i pierwsze uruchomienie

1. Przed podłączeniem sprawdzić przewody na płytce według `docs/sprzet.md`, rozdz. 3 (PD5 → LED8, KEY1 → PD2, POT → PA0, 1Wire → PD3) – płytka jest używana także przez inne osoby i przewody bywają wyjęte. Kabel USB A–B: port USB Raspberry Pi → gniazdo USB-B płytki ATB. Program na płytce zostaje z etapu 2 (firmware 0.10.0, wgrany z `F_CPU=11059200UL`), niczego nie wgrywamy.
2. Znaleźć nasz konwerter – nowy wpis w porównaniu z krokiem 3:

   ```bash
   ls -l /dev/serial/by-id/          # nasz: usb-FTDI_FT232R_USB_UART_<numer>-if00-port0
   lsusb | grep 0403:6001
   fuser -v /dev/serial/by-id/usb-FTDI_FT232R_USB_UART_*   # brak wyniku = nikt nie trzyma portu
   groups                            # musi być „dialout”
   ```

   Jeśli druga grupa też ma FT232R, rozróżniamy je po numerze w nazwie – odłączając i podłączając naszą płytkę.
3. Uruchomienie ręczne (`<numer>` z punktu 2, port HTTP wg kroku 0):

   ```bash
   cd ~/szkola-zdalne-sterowanie/server
   SERIAL_PORT=/dev/serial/by-id/usb-FTDI_FT232R_USB_UART_<numer>-if00-port0 PORT=5000 .venv/bin/python -m app
   ```

   Oczekiwany log: `start na 0.0.0.0:5000 (/dev/serial/by-id/...)`, a potem `połączono: /dev/serial/by-id/... (firmware 0.10.0)`. Otwarcie portu resetuje nasz mikrokontroler (zworka ARST) – to normalne. Błąd `Address already in use` oznacza, że port zajmuje inny serwer – wtedy `PORT=5001`.

## 6. Weryfikacja z komputera ucznia

W przeglądarce innego komputera w sieci (albo `curl.exe` w PowerShell); `[PORT]` – 5000 albo uzgodniony:

| Adres | Oczekiwany wynik |
|---|---|
| `http://[IP_MALINY]:[PORT]/api/health` | `"connected": true`, `"port"` = nasz FT232R, `"firmware": "0.10.0"` |
| `http://[IP_MALINY]:5000/on` | **LED8 świeci**, w odpowiedzi `"on": true` – kryterium z instrukcji; przy jasności 0 % (P1 skręcony do zera) `/on` ustawia sam 100 % |
| `http://[IP_MALINY]:[PORT]/off` | LED8 gaśnie, `"on": false` |
| `http://[IP_MALINY]:[PORT]/api/state` | stan z temperaturą (`temp`) |
| K1 na płytce, potem `/api/state` | zmieniony stan `on` |
| `http://[IP_MALINY]:[PORT]/` | strona WWW (pełny interfejs to etap 4) |

Test R7: w trakcie pracy serwera odłączyć kabel USB płytki → `/api/health` pokazuje `"connected": false`; po podłączeniu serwer sam łączy się ponownie (próba co 2 s).

Po teście ręcznym zatrzymać serwer (Ctrl+C), jeśli port 5000 jest potrzebny drugiej grupie.

## 7. Autostart (R10) – po uzgodnieniu z drugą grupą

Robi osoba z `sudo`; `KONTO` – konto z naszym repozytorium w katalogu domowym:

```bash
cd ~KONTO/szkola-zdalne-sterowanie/server
sudo cp deploy/zdalne-sterowanie@.service /etc/systemd/system/
printf 'SERIAL_PORT=/dev/serial/by-id/usb-FTDI_FT232R_USB_UART_<numer>-if00-port0\nPORT=5000\n' | sudo tee /etc/default/zdalne-sterowanie
sudo systemctl daemon-reload
sudo systemctl enable --now zdalne-sterowanie@KONTO
systemctl status zdalne-sterowanie@KONTO     # active (running)
```

Nazwy usługi i pliku ustawień są tylko nasze, więc nie kolidują z projektem drugiej grupy. Test: restart Raspberry Pi (`sudo reboot`) w uzgodnionym czasie, potem bez logowania `http://[IP_MALINY]:[PORT]/on` ma zapalić LED8. Log: `journalctl -u zdalne-sterowanie@KONTO -f`. Wyłączenie autostartu: `sudo systemctl disable --now zdalne-sterowanie@KONTO`.

## 8. Co zapisać do sprawozdania (`docs/sprawozdania/etap3.md`)

| Dane | Skąd |
|---|---|
| wielkość RAM Raspberry Pi 5, moc zasilacza | oględziny |
| Ethernet czy Wi-Fi, sposób nadania adresu IP (bez samego adresu) | krok 0 i 3 |
| wersja Raspberry Pi OS i Pythona | krok 3 |
| własne czy wspólne konto, port HTTP, ustalenia z drugą grupą | kroki 0–1 |
| wersje Flask i pyserial, wynik pytest (liczba passed / skipped) | krok 4 |
| wynik każdego testu z kroków 6 i 7 (✅ / ❌ i co się stało) | kroki 6–7 |
| przeglądarka na komputerze ucznia | krok 6 |
| problemy i sposób ich rozwiązania | na bieżąco |
| czy prowadzący zaliczył etap | po pokazie |

## 9. Na koniec pracy na komputerze szkolnym

- `tools\rpi-tymczasowo.ps1 -Akcja Wyloguj` – klucz SSH znika z Raspberry Pi i z komputera.
- Po pracy z GitHubem: `tools\github-tymczasowo.ps1 -Akcja Wyloguj` (CLAUDE.md).
- Nie zapisywać haseł w przeglądarce ani w PowerShell.

## 10. Typowe problemy

| Objaw | Co sprawdzić |
|---|---|
| brak naszego wpisu w `/dev/serial/by-id/` | kabel USB (czy nie tylko do ładowania), `lsusb`, `dmesg \| tail` |
| `Permission denied` przy porcie | grupa `dialout` (krok 1) |
| `Address already in use` | port HTTP zajęty przez serwer drugiej grupy – `PORT=5001` albo uzgodnienie (krok 0) |
| `"connected": false` mimo kabla | czy port nie jest otwarty przez inny program (`fuser -v`), czy `SERIAL_PORT` wskazuje nasz FT232R |
| strona nie otwiera się z innego komputera | ten sam adres sieci, izolacja urządzeń / blokada portu – do prowadzącego; na Raspberry Pi `curl http://localhost:[PORT]/api/health` |
| `pip install` kończy się błędem sieci | brak internetu na Raspberry Pi – zapytać prowadzącego (krok 0) |
| skrypt SSH: „Nie udalo sie dodac klucza” | adres, nazwa konta, hasło; czy na Raspberry Pi działa SSH |

## 11. Zdalny dostęp przez Tailscale – praca z laptopa spoza szkolnej sieci

Laptop, na którym powstaje kod, nie ma gniazda Ethernet i pracuje np. na hotspocie z telefonu, więc nie widzi Raspberry Pi w szkolnym LAN-ie. Tailscale łączy oba urządzenia w prywatną sieć: Raspberry Pi samo łączy się z Tailscale (połączenie wychodzące), więc w szkolnej zaporze nic nie trzeba otwierać, a malinka nie jest widoczna publicznie w internecie – tylko z urządzeń na naszym koncie Tailscale.

**Warunki – przed instalacją:**
- zgoda prowadzącego (to tunel wychodzący ze szkolnej sieci),
- Raspberry Pi ma dostęp do internetu (krok 0),
- konto Tailscale (darmowe, np. logowanie przez GitHub),
- na wspólnym koncie: zgoda drugiej grupy, zwłaszcza na `autostart`.

**Instalacja na Raspberry Pi** – z komputera szkolnego, po krokach 2 i 4 (bez `sudo`, nic poza katalogiem `~/szkola-zdalne-sterowanie`):

```
powershell -NoProfile -ExecutionPolicy Bypass -File tools\rpi-tymczasowo.ps1 -Akcja Wgraj
powershell -NoProfile -ExecutionPolicy Bypass -File tools\rpi-tymczasowo.ps1 -Akcja Wykonaj -Polecenie "bash ~/szkola-zdalne-sterowanie/server/deploy/tailscale.sh start"
```

- `start` pobiera Tailscale (ze sprawdzeniem sumy SHA-256) do `~/szkola-zdalne-sterowanie/tailscale/`, uruchamia `tailscaled` w trybie userspace i wypisuje link logowania. Otwórz go (np. w telefonie) i zaloguj się na nasze konto Tailscale; polecenie kończy się po zalogowaniu.
- Urządzenie dostaje nazwę `zdalne-sterowanie` i włączone Tailscale SSH (`--ssh`) – logowanie bez kluczy i haseł, dostęp mają tylko urządzenia z naszego konta.
- `tailscale.sh autostart` – wpis `@reboot` w crontab, żeby Tailscale wstawał po restarcie malinki (inaczej po restarcie trzeba znów `start` z komputera szkolnego).
- `tailscale.sh status` – stan i adres `100.x.y.z`; `stop` – zatrzymanie; `usun` – wylogowanie urządzenia, usunięcie wpisu z crontab i katalogu.

**Laptop (Fedora):**

```bash
sudo dnf install tailscale
sudo systemctl enable --now tailscaled
sudo tailscale up                                     # to samo konto Tailscale co malinka
ssh KONTO@zdalne-sterowanie                           # Tailscale SSH
curl http://zdalne-sterowanie:5000/api/health         # serwer projektu
```

Jeśli `ssh` wypisze link – otwórz go i potwierdź logowanie (tryb `check` w polityce dostępu Tailscale).

**Jeszcze niesprawdzone (09.12.2026):** skrypt nie był uruchomiony na Raspberry Pi. Nie wiemy, czy szkolna sieć przepuszcza Tailscale i czy Tailscale SSH działa, gdy `tailscaled` pracuje bez roota (powinno – wtedy tylko na konto, na którym działa). Jeśli `ssh` nie zadziała, wyłącz Tailscale SSH – połączenia na port 22 trafią wtedy do zwykłego serwera SSH malinki:

```
cd ~/szkola-zdalne-sterowanie && tailscale/bin/tailscale --socket=tailscale/tailscaled.sock set --ssh=false
```

Adresu `100.x.y.z` i nazwy konta nie zapisujemy w repozytorium.
