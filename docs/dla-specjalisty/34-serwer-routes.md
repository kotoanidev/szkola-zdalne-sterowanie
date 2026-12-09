# Serwer: `routes.py`, adresy strony i API

[← Poprzedni](33-serwer-device.md) · [Spis treści](README.md) · [Następny →](35-serwer-mcu-sim.md)

**Po co ten plik:** łączy adresy z funkcjami. Gdy przeglądarka poprosi np. o `/api/state`, Flask uruchomi przypisaną funkcję, a jej wynik odeśle. Tu też trafiają błędy, które zamieniamy na właściwe kody HTTP. Pojęcia są w [podstawach WWW](03-podstawy-www.md).

## `server/app/routes.py`

[Otwórz ten plik w repozytorium](../../server/app/routes.py)

```python
  1  """Strona WWW, API JSON i strumień SSE."""
  2
  3  from __future__ import annotations
  4
  5  import json
  6  import queue
  7  import time
  8
  9  from flask import Blueprint, Response, current_app, jsonify, request
 10
 11  from .device import Device, DeviceError, NotConnected
 12
 13  bp = Blueprint("main", __name__)
 14
 15  SSE_KEEPALIVE = 15
```

- **Linia 1:** Docstring: strona WWW, API JSON i strumień zdarzeń SSE.
- **Linia 3:** Nowszy zapis podpowiedzi typów.
- **Linia 5:** Biblioteka zamiany danych na JSON.
- **Linia 6:** Biblioteka kolejek. Potrzebna tu jest jej nazwa błędu `queue.Empty`.
- **Linia 7:** Biblioteka czasu.
- **Linia 9:** Pobiera z Flaska: zestaw adresów (`Blueprint`), odpowiedź (`Response`), bieżącą aplikację (`current_app`), funkcję tworzącą JSON (`jsonify`) i dane zapytania (`request`).
- **Linia 11:** Pobiera naszą klasę `Device` i rodzaje błędów.
- **Linia 13:** Tworzy zestaw adresów o nazwie `main`.
- **Linia 15:** Co 15 s wyślemy w strumieniu komentarz, by połączenie nie wygasło.

### Funkcje pomocnicze

```python
 18  def _device() -> Device:
 19      return current_app.extensions["device"]
 20
 21
 22  def _sim():
 23      return current_app.extensions.get("sim")
 24
 25
 26  def _error(message: str, status: int):
 27      return jsonify({"error": message}), status
```

- **Linia 18:** Funkcja zwracająca obiekt `Device`.
- **Linia 19:** Bierze go z aplikacji, gdzie odłożył go `create_app`.
- **Linia 22:** Funkcja zwracająca symulator.
- **Linia 23:** Bierze go z aplikacji. `get` da `None`, jeśli go nie ma.
- **Linia 26:** Funkcja tworząca odpowiedź z błędem.
- **Linia 27:** Zwraca parę: JSON z opisem i kod HTTP.

### Zamiana błędów na kody HTTP

```python
 30  @bp.errorhandler(NotConnected)
 31  def _not_connected(e):
 32      return _error(str(e), 503)
 33
 34
 35  @bp.errorhandler(DeviceError)
 36  def _device_error(e):
 37      return _error(str(e), 502)
 38
 39
 40  @bp.errorhandler(ValueError)
 41  def _bad_value(e):
 42      return _error(str(e), 400)
```

- **Linia 30:** Gdy gdziekolwiek w tych adresach wystąpi błąd `NotConnected`, Flask wywoła poniższą funkcję.
- **Linia 31:** Funkcja dostaje obiekt błędu.
- **Linia 32:** Odsyła kod 503 i treść błędu.
- **Linia 35:** To samo dla błędu `DeviceError`.
- **Linia 36:** Funkcja obsługi.
- **Linia 37:** Odsyła kod 502.
- **Linia 40:** To samo dla błędu `ValueError`.
- **Linia 41:** Funkcja obsługi.
- **Linia 42:** Odsyła kod 400.

### Strona i proste adresy

```python
 45  @bp.get("/")
 46  def index():
 47      return current_app.send_static_file("index.html")
 48
 49
 50  # Zgodność z instrukcją (etap 3): http://[IP_MALINY]:5000/on
 51  @bp.get("/on")
 52  def on():
 53      device = _device()
 54      state = device.snapshot()
 55      # Przy jasności 0 % (np. potencjometr skręcony do zera) dioda by nie zaświeciła
 56      pwm = 100 if state.get("mode") == "MANUAL" and state.get("pwm") == 0 else None
 57      return jsonify(device.set_state(on=True, pwm=pwm))
 58
 59
 60  @bp.get("/off")
 61  def off():
 62      return jsonify(_device().set_state(on=False))
```

- **Linia 45:** Gdy przyjdzie GET o adres główny `/`...
- **Linia 46:** ...uruchom funkcję `index`.
- **Linia 47:** Odeślij plik `index.html` z katalogu `static`.
- **Linia 50:** Komentarz: zgodność z instrukcją do etapu 3, czyli adres `/on`.
- **Linia 51:** Gdy przyjdzie GET o `/on`...
- **Linia 52:** ...uruchom funkcję `on`.
- **Linia 53:** Pobierz obiekt `Device`.
- **Linia 54:** Weź ostatnio znany stan układu.
- **Linia 55:** Komentarz: przy jasności 0 % dioda by nie zaświeciła, a `/on` z instrukcji ma ją zapalić.
- **Linia 56:** Jeśli tryb jest ręczny (MANUAL), a jasność wynosi 0, ustaw dodatkowo 100 %; w przeciwnym razie jasności nie zmieniaj (`None`).
- **Linia 57:** Włącz wyjście (i ewentualnie ustaw jasność), odeślij nowy stan jako JSON.
- **Linia 60:** Gdy przyjdzie GET o `/off`...
- **Linia 61:** ...uruchom funkcję `off`.
- **Linia 62:** Wyłącz wyjście i odeślij nowy stan.

### Odczyt stanu

```python
 65  @bp.get("/api/state")
 66  def get_state():
 67      device = _device()
 68      if request.args.get("refresh") == "1":
 69          return jsonify(device.refresh())
 70      return jsonify(device.snapshot())
```

- **Linia 65:** Gdy przyjdzie GET o `/api/state`...
- **Linia 66:** ...uruchom funkcję `get_state`.
- **Linia 67:** Pobierz obiekt `Device`.
- **Linia 68:** Jeśli w adresie jest `?refresh=1`...
- **Linia 69:** ...odczytaj stan z układu od razu i odeślij.
- **Linia 70:** W przeciwnym razie odeślij ostatnio znany stan.

### Zmiana stanu

```python
 73  @bp.post("/api/state")
 74  def post_state():
 75      data = request.get_json(silent=True)
 76      if not isinstance(data, dict) or not data:
 77          return _error("oczekiwano obiektu JSON, np. {\"on\": true}", 400)
 78      unknown = set(data) - {"on", "pwm", "mode", "tlim"}
 79      if unknown:
 80          return _error(f"nieznane pola: {', '.join(sorted(unknown))}", 400)
 81      changes = {}
 82      if "on" in data:
 83          if not isinstance(data["on"], bool):
 84              return _error("on musi być true albo false", 400)
 85          changes["on"] = data["on"]
 86      for key in ("pwm", "tlim"):
 87          if key in data:
 88              if not isinstance(data[key], int) or isinstance(data[key], bool):
 89                  return _error(f"{key} musi być liczbą całkowitą", 400)
 90              changes[key] = data[key]
 91      if "mode" in data:
 92          if not isinstance(data["mode"], str):
 93              return _error("mode musi być tekstem", 400)
 94          changes["mode"] = data["mode"].upper()
 95      return jsonify(_device().set_state(**changes))
```

- **Linia 73:** Gdy przyjdzie POST na `/api/state`...
- **Linia 74:** ...uruchom funkcję `post_state`.
- **Linia 75:** Odczytaj JSON z zapytania. `silent=True`: przy błędzie zwróć `None` zamiast zgłaszać wyjątek.
- **Linia 76:** Jeśli to nie jest słownik albo jest pusty...
- **Linia 77:** ...odeślij kod 400 z opisem. `\"` to cudzysłów wewnątrz napisu.
- **Linia 78:** Znajdź nieznane pola: wszystkie klucze minus dozwolone.
- **Linia 79:** Jeśli są nieznane pola...
- **Linia 80:** ...odeślij kod 400 z ich listą.
- **Linia 81:** Pusty słownik na zmiany.
- **Linia 82:** Jeśli podano pole `on`...
- **Linia 83:** Jeśli nie jest to prawda ani fałsz...
- **Linia 84:** ...odeślij kod 400.
- **Linia 85:** Zapisz zmianę.
- **Linia 86:** Dla pól `pwm` i `tlim`...
- **Linia 87:** ...jeśli pole podano...
- **Linia 88:** ...i nie jest liczbą całkowitą. Osobno wykluczamy `bool`, bo w Pythonie prawda liczy się też jako liczba.
- **Linia 89:** Odeślij kod 400.
- **Linia 90:** Zapisz zmianę.
- **Linia 91:** Jeśli podano pole `mode`...
- **Linia 92:** Jeśli nie jest napisem...
- **Linia 93:** ...odeślij kod 400.
- **Linia 94:** Zapisz zmianę, zamieniając litery na wielkie.
- **Linia 95:** Wykonaj zmiany i odeślij nowy stan. `**changes` rozkłada słownik na nazwane parametry.

### Stan serwera i dziennik

```python
 98  @bp.get("/api/health")
 99  def health():
100      device = _device()
101      return jsonify({
102          "ok": True,
103          "connected": device.connected,
104          "simulated": bool(device.simulated),
105          "simulator": device.simulated or None,
106          "port": device.transport.port,
107          "firmware": device.firmware,
108          "server_uptime_s": int(time.time() - device.started_at),
109      })
110
111
112  @bp.get("/api/log")
113  def get_log():
114      return jsonify(_device().recent_log())
```

- **Linia 98:** Gdy przyjdzie GET o `/api/health`...
- **Linia 99:** ...uruchom funkcję `health`.
- **Linia 100:** Pobierz obiekt `Device`.
- **Linia 101:** Odeślij JSON z polami:
- **Linia 102:** Serwer działa.
- **Linia 103:** Czy jest połączenie z układem.
- **Linia 104:** Czy to symulacja, jako prawda lub fałsz.
- **Linia 105:** Rodzaj symulacji albo `None`.
- **Linia 106:** Nazwa użytego portu.
- **Linia 107:** Wersja firmware.
- **Linia 108:** Czas działania serwera w sekundach: teraz minus chwila startu.
- **Linia 109:** Koniec odpowiedzi.
- **Linia 112:** Gdy przyjdzie GET o `/api/log`...
- **Linia 113:** ...uruchom funkcję `get_log`.
- **Linia 114:** Odeślij ostatnie wpisy dziennika.

### Strumień zdarzeń SSE

Przeglądarka otwiera to połączenie raz i trzyma je cały czas otwarte. Wysyłamy przez nie wiadomości, gdy coś się zmieni.

```python
117  def _sse(event: str, data) -> str:
118      return f"event: {event}\ndata: {json.dumps(data, ensure_ascii=False)}\n\n"
```

- **Linia 117:** Funkcja buduje jedną wiadomość w formacie SSE.
- **Linia 118:** Format wymaga wierszy `event:` i `data:` oraz pustego wiersza na końcu. Dane zamieniamy na JSON, zachowując polskie znaki.

```python
121  @bp.get("/api/events")
122  def events():
123      device = _device()
124      q = device.subscribe()
125      sim = _sim()
126
127      def stream():
128          try:
129              yield _sse("init", {
130                  "state": device.snapshot(),
131                  "log": device.recent_log(),
132                  "simulated": bool(device.simulated),
133                  "simulator": device.simulated or None,
134                  "firmware": device.firmware,
135                  "sim": sim.snapshot() if sim else None,
136              })
137              while True:
138                  try:
139                      kind, data = q.get(timeout=SSE_KEEPALIVE)
140                  except queue.Empty:
141                      yield ": keepalive\n\n"
142                      continue
143                  yield _sse(kind, data)
144          finally:
145              device.unsubscribe(q)
146
147      return Response(stream(), mimetype="text/event-stream",
148                      headers={"Cache-Control": "no-cache", "X-Accel-Buffering": "no"})
```

- **Linia 121:** Gdy przyjdzie GET o `/api/events`...
- **Linia 122:** ...uruchom funkcję `events`.
- **Linia 123:** Pobierz obiekt `Device`.
- **Linia 124:** Zapisz tę przeglądarkę na aktualizacje.
- **Linia 125:** Pobierz symulator.
- **Linia 127:** Funkcja wewnętrzna: **generator**, który będzie wysyłał kolejne fragmenty odpowiedzi.
- **Linia 128:** Próbuj, a na końcu posprzątaj.
- **Linia 129:** Najpierw wyślij wiadomość `init` z pełnym obrazem sytuacji.
- **Linia 130:** Aktualny stan.
- **Linia 131:** Dziennik.
- **Linia 132:** Czy to symulacja.
- **Linia 133:** Rodzaj symulacji.
- **Linia 134:** Wersja firmware.
- **Linia 135:** Stan wirtualnej płytki, jeśli jest symulator.
- **Linia 136:** Koniec wiadomości `init`.
- **Linia 137:** Pętla bez końca, bo połączenie ma trwać.
- **Linia 138:** Próbuj.
- **Linia 139:** Czekaj na wiadomość, najwyżej 15 s. Dostaniemy parę: rodzaj i dane.
- **Linia 140:** Jeśli czas minął, a wiadomości nie ma...
- **Linia 141:** ...wyślij komentarz podtrzymujący połączenie. Linia zaczynająca się od dwukropka to w SSE komentarz.
- **Linia 142:** Wróć na początek pętli.
- **Linia 143:** Wyślij wiadomość do przeglądarki.
- **Linia 144:** Gdy połączenie się zakończy, np. po zamknięciu karty...
- **Linia 145:** ...wypisz przeglądarkę z aktualizacji.
- **Linia 147:** Zwróć odpowiedź, której treścią jest generator. Typ `text/event-stream` oznacza strumień SSE.
- **Linia 148:** Nagłówki zakazują buforowania, żeby wiadomości szły od razu: przeglądarce (`Cache-Control`) i pośrednikom, np. serwerowi nginx (`X-Accel-Buffering`).

### Wirtualna płytka

Te adresy działają tylko w trybie symulacji. Zastępują fizyczny przycisk i czujniki.

```python
151  # --- wirtualna płytka, tylko w trybie symulacji ------------------------------
152
153  @bp.get("/api/sim")
154  def get_sim():
155      sim = _sim()
156      if sim is None:
157          return _error("serwer nie działa w trybie symulacji", 404)
158      return jsonify(sim.snapshot())
```

- **Linia 151:** Komentarz oddzielający tę część.
- **Linia 153:** Gdy przyjdzie GET o `/api/sim`...
- **Linia 154:** ...uruchom funkcję `get_sim`.
- **Linia 155:** Pobierz symulator.
- **Linia 156:** Jeśli go nie ma...
- **Linia 157:** ...odeślij kod 404.
- **Linia 158:** Odeślij stan wirtualnej płytki.

```python
161  @bp.post("/api/sim")
162  def post_sim():
163      sim = _sim()
164      if sim is None:
165          return _error("serwer nie działa w trybie symulacji", 404)
166      data = request.get_json(silent=True)
167      if not isinstance(data, dict):
168          return _error("oczekiwano obiektu JSON", 400)
169      try:
170          sim.set_inputs(pot=data.get("pot"), ldr=data.get("ldr"), temp_c=data.get("temp"))
171      except (TypeError, ValueError):
172          return _error("pot i ldr: 0–1023, temp: liczba", 400)
173      button = data.get("button")
174      if button in ("short", "long"):
175          sim.press_button(long=button == "long")
176      elif button is not None:
177          return _error("button: short albo long", 400)
178      if data.get("reset"):
179          sim.reset("POR" if data.get("reset") == "power" else "EXT")
180      _device().request_refresh()
181      return jsonify(sim.snapshot())
```

- **Linia 161:** Gdy przyjdzie POST na `/api/sim`...
- **Linia 162:** ...uruchom funkcję `post_sim`.
- **Linia 163:** Pobierz symulator.
- **Linia 164:** Jeśli go nie ma...
- **Linia 165:** ...odeślij kod 404.
- **Linia 166:** Odczytaj JSON z zapytania.
- **Linia 167:** Jeśli to nie jest słownik...
- **Linia 168:** ...odeślij kod 400.
- **Linia 169:** Próbuj.
- **Linia 170:** Ustaw wejścia symulatora. Pól niepodanych funkcja `get` da `None`, więc zostaną bez zmian.
- **Linia 171:** Jeśli wartości są błędne...
- **Linia 172:** ...odeślij kod 400.
- **Linia 173:** Odczytaj pole `button`.
- **Linia 174:** Jeśli to `short` albo `long`...
- **Linia 175:** ...naciśnij wirtualny przycisk. Parametr `long` jest prawdą dla długiego naciśnięcia.
- **Linia 176:** Jeśli podano coś innego...
- **Linia 177:** ...odeślij kod 400.
- **Linia 178:** Jeśli zażądano resetu...
- **Linia 179:** ...wykonaj go: `power` oznacza zanik zasilania, inna wartość reset zewnętrzny.
- **Linia 180:** Poproś o szybki odczyt stanu.
- **Linia 181:** Odeślij stan wirtualnej płytki.

---

[← Poprzedni](33-serwer-device.md) · [Spis treści](README.md) · [Następny →](35-serwer-mcu-sim.md)
