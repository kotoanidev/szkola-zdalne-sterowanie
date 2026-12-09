# Testy: `test_api.py`, sprawdzanie serwera

[← Poprzedni](50-testy-conftest-protocol.md) · [Spis treści](README.md) · [Następny →](52-testy-mcu-sim.md)

**Po co ten plik:** sprawdza serwer „z zewnątrz”, tak jak robi to przeglądarka: wysyła zapytania i sprawdza odpowiedzi. Układem jest tu symulator w Pythonie, więc sprzęt nie jest potrzebny.

## `server/tests/test_api.py`

[Otwórz ten plik w repozytorium](../../server/tests/test_api.py)

```python
  1  import json
  2  import time
  3
  4  from app.protocol import parse_line
```

- **Linia 1:** Biblioteka JSON.
- **Linia 2:** Biblioteka czasu.
- **Linia 4:** Parser linii protokołu.

```python
  7  def wait_for(predicate, timeout=2.0):
  8      deadline = time.monotonic() + timeout
  9      while time.monotonic() < deadline:
 10          if predicate():
 11              return True
 12          time.sleep(0.02)
 13      return False
```

- **Linia 7:** Funkcja pomocnicza czekająca, aż warunek stanie się prawdziwy. Dostaje funkcję sprawdzającą i limit czasu. Serwer działa w wątkach, więc zmiany nie zachodzą natychmiast.
- **Linia 8:** Oblicz chwilę końca czekania.
- **Linia 9:** Dopóki czas nie minął...
- **Linia 10:** ...jeśli warunek jest spełniony...
- **Linia 11:** ...zwróć prawdę.
- **Linia 12:** Odczekaj 0,02 s przed kolejnym sprawdzeniem.
- **Linia 13:** Czas minął, zwróć fałsz.

### Włączanie i wyłączanie

```python
 16  def test_on_off_compat(client, device):
 17      _, sim = device
 18      r = client.get("/on")
 19      assert r.status_code == 200
 20      assert r.json["on"] is True and sim.on
 21      r = client.get("/off")
 22      assert r.json["on"] is False and not sim.on
```

- **Linia 16:** Test adresów `/on` i `/off`.
- **Linia 17:** Pobierz symulator. Podkreślenie oznacza, że `Device` nie jest tu potrzebny.
- **Linia 18:** Wyślij zapytanie `GET /on`.
- **Linia 19:** Kod odpowiedzi musi być 200.
- **Linia 20:** W odpowiedzi `on` musi być prawdą, a wyjście symulatora włączone.
- **Linia 21:** Wyślij zapytanie `GET /off`.
- **Linia 22:** Teraz wszystko musi być wyłączone.

### `/on` przy jasności 0 %

```python
 25  def test_on_at_zero_brightness_sets_full(client, device):
 26      _, sim = device
 27      client.post("/api/state", json={"on": False, "pwm": 0})
 28      r = client.get("/on")
 29      assert (r.json["on"], r.json["pwm"]) == (True, 100)
 30      assert (sim.on, sim.pwm) == (True, 100)
 31
 32
 33  def test_on_keeps_brightness(client, device):
 34      _, sim = device
 35      client.post("/api/state", json={"on": False, "pwm": 40})
 36      r = client.get("/on")
 37      assert (r.json["on"], r.json["pwm"]) == (True, 40)
 38      assert sim.pwm == 40
```

- **Linia 25:** Test: `/on` przy jasności 0 % ma zapalić diodę na 100 % (inaczej dioda by nie świeciła, np. gdy potencjometr jest skręcony do zera).
- **Linia 26:** Pobierz symulator.
- **Linia 27:** Wyłącz wyjście i ustaw jasność 0 %.
- **Linia 28:** Wyślij zapytanie `GET /on`.
- **Linia 29:** W odpowiedzi wyjście musi być włączone, a jasność 100 %.
- **Linia 30:** To samo musi być w symulatorze.
- **Linia 33:** Test: przy jasności innej niż 0 `/on` jej nie zmienia.
- **Linia 34:** Pobierz symulator.
- **Linia 35:** Wyłącz wyjście i ustaw jasność 40 %.
- **Linia 36:** Wyślij zapytanie `GET /on`.
- **Linia 37:** Wyjście włączone, jasność nadal 40 %.
- **Linia 38:** Symulator też ma 40 %.

### Odczyt i zmiana stanu

```python
 41  def test_get_state(client):
 42      r = client.get("/api/state?refresh=1")
 43      assert r.status_code == 200
 44      data = r.json
 45      for key in ("connected", "on", "pwm", "mode", "pot", "ldr", "temp", "alarm", "tlim", "uptime_s"):
 46          assert key in data
 47      assert data["connected"] is True
 48      assert data["pot"] == 512
```

- **Linia 41:** Test odczytu stanu.
- **Linia 42:** Zapytaj o stan, wymuszając odczyt z układu.
- **Linia 43:** Kod musi być 200.
- **Linia 44:** Pobierz JSON z odpowiedzi.
- **Linia 45:** Dla każdej wymaganej nazwy pola...
- **Linia 46:** ...sprawdź, czy jest w odpowiedzi.
- **Linia 47:** Połączenie musi istnieć.
- **Linia 48:** Potencjometr musi mieć wartość startową symulatora.

```python
 51  def test_post_state(client, device):
 52      _, sim = device
 53      r = client.post("/api/state", json={"on": True, "pwm": 60, "tlim": 45})
 54      assert r.status_code == 200
 55      assert (r.json["on"], r.json["pwm"], r.json["tlim"]) == (True, 60, 45)
 56      assert (sim.on, sim.pwm, sim.tlim) == (True, 60, 45)
 57      r = client.post("/api/state", json={"mode": "auto"})
 58      assert r.json["mode"] == "AUTO"
```

- **Linia 51:** Test zmiany stanu.
- **Linia 52:** Pobierz symulator.
- **Linia 53:** Wyślij zmianę trzech wartości.
- **Linia 54:** Kod musi być 200.
- **Linia 55:** Odpowiedź musi zawierać nowe wartości.
- **Linia 56:** Symulator też musi je mieć.
- **Linia 57:** Wyślij zmianę trybu małymi literami.
- **Linia 58:** Tryb musi zostać rozpoznany i zamieniony na wielkie litery.

### Błędne dane

```python
 61  def test_post_state_validation(client):
 62      assert client.post("/api/state", json={"pwm": 101}).status_code == 400
 63      assert client.post("/api/state", json={"pwm": "60"}).status_code == 400
 64      assert client.post("/api/state", json={"on": 1}).status_code == 400
 65      assert client.post("/api/state", json={"mode": "FAST"}).status_code == 400
 66      assert client.post("/api/state", json={"color": "red"}).status_code == 400
 67      assert client.post("/api/state", data="xyz").status_code == 400
 68      assert client.post("/api/state", json={}).status_code == 400
```

- **Linia 61:** Test odrzucania złych danych. Każdy przypadek ma dać kod 400.
- **Linia 62:** Jasność poza zakresem.
- **Linia 63:** Jasność jako tekst.
- **Linia 64:** Liczba zamiast prawdy lub fałszu.
- **Linia 65:** Nieznany tryb.
- **Linia 66:** Nieznane pole.
- **Linia 67:** Dane niebędące JSON-em.
- **Linia 68:** Pusty obiekt.

### Stan serwera i przycisk

```python
 71  def test_health(client):
 72      r = client.get("/api/health")
 73      assert r.json["ok"] and r.json["connected"] and r.json["simulated"]
 74      assert r.json["firmware"].startswith("0.10.0")
```

- **Linia 71:** Test adresu `/api/health`.
- **Linia 72:** Wyślij zapytanie.
- **Linia 73:** Serwer działa, ma połączenie i jest w trybie symulacji.
- **Linia 74:** Wersja firmware zaczyna się od `0.10.0`.

```python
 77  def test_local_button_reaches_state(client, device):
 78      dev, sim = device
 79      client.get("/off")
 80      sim.press_button()
 81      assert wait_for(lambda: dev.snapshot()["on"] is True)
 82      assert any(e["text"] == "EVT BTN on=1" for e in client.get("/api/log").json)
```

- **Linia 77:** Test: naciśnięcie przycisku dociera do serwera.
- **Linia 78:** Pobierz oba obiekty.
- **Linia 79:** Wyłącz wyjście.
- **Linia 80:** Naciśnij wirtualny przycisk.
- **Linia 81:** Poczekaj, aż stan w serwerze się zmieni.
- **Linia 82:** W dzienniku musi być wpis o zdarzeniu. `any` sprawdza, czy pasuje choć jeden wpis.

### Wirtualna płytka

```python
 85  def test_sim_endpoints(client, device):
 86      dev, _ = device
 87      r = client.post("/api/sim", json={"ldr": 700, "temp": 23.5})
 88      assert r.status_code == 200 and r.json["ldr"] == 700
 89      assert wait_for(lambda: dev.snapshot()["ldr"] == 700 and dev.snapshot()["temp"] == 23.5)
 90      assert client.post("/api/sim", json={"button": "double"}).status_code == 400
```

- **Linia 85:** Test adresów `/api/sim`.
- **Linia 86:** Pobierz obiekt `Device`.
- **Linia 87:** Ustaw fotorezystor i temperaturę.
- **Linia 88:** Kod musi być 200, a wartość się zgadzać.
- **Linia 89:** Poczekaj, aż nowe wartości dotrą do serwera.
- **Linia 90:** Nieznany rodzaj naciśnięcia ma dać kod 400.

### Strumień zdarzeń

```python
 93  def test_sse_init_and_updates(client):
 94      r = client.get("/api/events", buffered=False)
 95      assert r.mimetype == "text/event-stream"
 96      chunks = r.response
 97      first = next(chunks).decode()
 98      assert first.startswith("event: init\n")
 99      init = json.loads(first.split("data: ", 1)[1])
100      assert init["simulated"] is True and "state" in init
101      client.post("/api/state", json={"pwm": 33})
102      for _ in range(20):
103          chunk = next(chunks).decode()
104          if chunk.startswith("event: state") and '"pwm": 33' in chunk:
105              break
106      else:
107          raise AssertionError("brak zdarzenia state z pwm=33")
108      r.close()
```

- **Linia 93:** Test strumienia SSE.
- **Linia 94:** Otwórz strumień bez buforowania.
- **Linia 95:** Typ odpowiedzi musi oznaczać strumień zdarzeń.
- **Linia 96:** Pobierz iterator, czyli obiekt dający kolejne kawałki odpowiedzi.
- **Linia 97:** Odczytaj pierwszy kawałek i zamień bajty na tekst.
- **Linia 98:** Musi to być wiadomość `init`.
- **Linia 99:** Odetnij część od `data: ` i zamień JSON na obiekt.
- **Linia 100:** Sprawdź zawartość tej wiadomości.
- **Linia 101:** Zmień jasność, co powinno wywołać wiadomość.
- **Linia 102:** Sprawdź najwyżej 20 kolejnych kawałków.
- **Linia 103:** Odczytaj kawałek.
- **Linia 104:** Jeśli to wiadomość o stanie z oczekiwaną jasnością...
- **Linia 105:** ...przerwij pętlę, sukces.
- **Linia 106:** Gałąź `else` pętli wykona się tylko, gdy nie było `break`:
- **Linia 107:** Zgłoś błąd testu.
- **Linia 108:** Zamknij strumień.

### Brak układu

```python
111  def test_offline_returns_503(offline_client):
112      assert offline_client.get("/on").status_code == 503
113      assert offline_client.post("/api/state", json={"on": True}).status_code == 503
114      r = offline_client.get("/api/state")
115      assert r.status_code == 200 and r.json["connected"] is False
116      assert offline_client.get("/api/health").json["connected"] is False
117      assert offline_client.get("/api/sim").status_code == 404
```

- **Linia 111:** Test zachowania bez układu.
- **Linia 112:** `/on` ma dać kod 503.
- **Linia 113:** Zmiana stanu też.
- **Linia 114:** Odczyt ostatniego stanu działa...
- **Linia 115:** ...i pokazuje brak połączenia.
- **Linia 116:** Adres `/api/health` pokazuje to samo.
- **Linia 117:** Adres symulacji poza trybem symulacji daje kod 404.

### Śmieci na łączu

```python
120  def test_stale_and_broken_lines_are_skipped(device):
121      dev, _ = device
122      # Urwana linia z otwarcia portu w trakcie nadawania i spóźnione PONG
123      dev._responses.put(parse_line("OT reset=POR ver=0.10.0"))
124      original_write = dev.transport.write_line
125
126      def write_with_noise(line):
127          original_write(line)
128          dev._responses.put(parse_line("PONG"))
129
130      dev.transport.write_line = write_with_noise
131      try:
132          assert dev.command("VER").name.startswith("0.10.0")
133          assert dev.command("ON").fields == {"on": "1"}
134      finally:
135          dev.transport.write_line = original_write
```

- **Linia 120:** Test: urwane i spóźnione linie są pomijane.
- **Linia 121:** Pobierz obiekt `Device`.
- **Linia 122:** Komentarz: symulujemy urwaną linię z otwarcia portu w trakcie nadawania oraz spóźnione `PONG`.
- **Linia 123:** Włóż urwaną linię do kolejki odpowiedzi.
- **Linia 124:** Zapamiętaj oryginalną metodę wysyłania.
- **Linia 126:** Nowa metoda wysyłania, która dokłada zakłócenie.
- **Linia 127:** Wyślij naprawdę.
- **Linia 128:** Dorzuć do kolejki fałszywe `PONG`.
- **Linia 130:** Podmień metodę w obiekcie łącza.
- **Linia 131:** Próbuj, a na końcu posprzątaj.
- **Linia 132:** Komenda `VER` mimo śmieci dostaje właściwą odpowiedź.
- **Linia 133:** Komenda `ON` także.
- **Linia 134:** Na końcu, także przy błędzie:
- **Linia 135:** Przywróć oryginalną metodę.

---

[← Poprzedni](50-testy-conftest-protocol.md) · [Spis treści](README.md) · [Następny →](52-testy-mcu-sim.md)
