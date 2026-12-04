# Redbird Web Microcomposer

Redbirds native Klang-Engine im Browser und als installierbare Web-App. Der
AudioWorklet rendert mit demselben C++-Code wie die macOS-App, einschließlich
der OpenRB-Stimmen in Rust, der modernen Synths sowie Mixer und Effekten.
Die mitgelieferte 16-Bit-PCM-Bank verwendet Redbirds Factory-Samples.

## Starten

Lokal aus dem Repository starten und im Browser **▶** anklicken.

```sh
python3 -m http.server 8765 --bind 127.0.0.1 --directory webversion
```

Dann [Redbird Web auf localhost](http://127.0.0.1:8765) öffnen. Für andere
Geräte die statischen Dateien über HTTPS bereitstellen. Die erste
Audioausgabe benötigt eine Nutzerinteraktion. Nach dem ersten Laden
hält der Service Worker auch den DSP und die Samplebank für den
Offline-Betrieb bereit. Sessions und Audio bleiben lokal auf dem Gerät.

Beim direkten Öffnen von `index.html` per `file://` läuft die separate
Web-Audio-Vorschau. Im Rack-Fuß steht jeweils der verwendete DSP-Modus.

## Auf dem Webserver aktualisieren

Die Webdateien einschließlich `sw.js` und `native/` gemeinsam hochladen.
Der Server muss die Worklet-Module unter `native/*.js` mit einem
JavaScript-Content-Type wie `text/javascript` oder `application/javascript`
ausliefern. Ältere Deployments verwendeten `.mjs`. Deren Worklet wird
abgewiesen, wenn der Server `.mjs` als `application/octet-stream` ausliefert.
Nach dem Upload die Seite neu laden, damit der neue Service Worker den
Offline-Cache aktualisiert.

## Instrumente und Bedienung

- **Zwei Synth-Spuren:** Das Menü **ENGINE** wählt für jede Spur unabhängig
  Acid Bass (Saw/Square), Mini-3 (drei Oszillatoren), Juno DCO (Puls/Sägezahn,
  Sub und Chorus), Supersaw (sieben verstimmte Sägezähne), FM 2 (zwei
  Operatoren) oder Wavetable (Wellenform-Morph und Sub). Der Wechsel
  funktioniert während der Wiedergabe und gilt für alle Patterns der Spur.
  Tuning, Cutoff, Resonance, Envelope Modulation, Decay, Accent, Level und Pan
  bleiben am Rack erreichbar.
- **Rhythm 808 / 909:** die OpenRB-Stimmen mit Factory-PCM, originaler
  Sample-Auswahl, Choke und Accent. Die 808 bietet Cowbell und Cymbal,
  die 909 Ride und Crash. Level, Tuning und Decay im Editor steuern die
  jeweils entsprechenden Geräteparameter.
- **Step-Zeilen in den Panels:** Synths zeigen reine LEDs für Noten, Accent
  und den laufenden Step. Die 16 Drum-Tasten bearbeiten dagegen die aktuell
  ausgewählte Stimme (BD, SD usw.) direkt: Klicken/Tippen schaltet
  **aus → normal → Accent → aus**. Der Stimmenname über der Zeile zeigt,
  welche Drum-Stimme bearbeitet wird. Der große Drum-Editor bleibt synchron.
- **Acht Patterns pro Instrument:** jeweils 16 Steps. Patternnummer am
  Instrument wählen. COPY/PASTE kopiert vollständige Patterns zwischen
  Instrumenten desselben Typs; RANDOM und CLEAR betreffen das aktuelle Pattern.
- **Piano-Roll:** ein Klick setzt/entfernt eine Note, eine andere Tonhöhe im
  selben Step ersetzt die Note. Der gesamte Bereich C1–C6 ist vertikal mit Mausrad, Trackpad oder
  Scrollleiste scrollbar. Der Oktavwähler springt direkt zur gewünschten Oktave.
  Step-Nummern, Accent und Slide bleiben beim Scrollen sichtbar. Die Scrollposition
  wird für beide Synths während der Sitzung getrennt beibehalten. ACC und SLIDE sind unabhängig editierbar; Slide verbindet
  eine Note mit der folgenden aktiven Note. −/+ transponiert um einen Halbton.
- **Touch-Bedienung (auch Android):** im Raster wischen zum Scrollen, kurz
  tippen zum Bearbeiten. Wischgesten verändern keine Steps. Die horizontale
  Scrollposition bleibt auch nach dem Bearbeiten von Drum-Steps erhalten.
- **Drum-Raster mit Maus:** klicken oder ziehen zum Malen. Shift-Klick setzt Accent;
  Rechtsklick wechselt normal/Accent. Bei der 909 setzt Alt-Klick ein Flam,
  Alt+Shift-Klick ein betontes Flam. Stimmenname zum Vorhören anklicken.
- **Drehregler:** vertikal ziehen, Pfeiltasten für einzelne Schritte,
  Shift+Pfeiltaste für größere Schritte, Home/End für Min/Max,
  Doppelklick für Standardwert. Die Werte werden unter den Reglern angezeigt.
- **Transport:** Play/Stop, Zurück zum Anfang, Tempo 60–240 BPM, Swing 0–60 %.
  Die Leertaste schaltet den Transport um, wenn kein Bedienelement fokussiert
  ist. Cmd/Ctrl+S exportiert die Session. Der Stop-Taster beendet auch Effekttails.
- **Master-FX:** Redbirds Distortion, Pattern Controlled Filter (Lowpass/Bandpass,
  55 Presets), temposynchrones Stereo-Delay und Kompressor. Die Pegelanzeige
  misst das Ausgangssignal des Worklets.

## Pattern- und 4-Spur-Song-Modus (Zeitstrahl)

Im **PATTERN**-Modus läuft auf jedem Instrument das dort ausgewählte Pattern
als Schleife. Im **SONG**-Modus stehen sowohl die kompakte Slot-Kette als auch
der **visuelle 4-Spur-Zeitstrahl** (`SYNTH 1`, `SYNTH 2`, `808`, `909`) zur
Verfügung:

- **Freien Takt antippen/anklicken:** setzt das gewählte Quell-Pattern der Spur
  direkt an dieser Taktposition ein.
- **Pattern-Block auswählen:** öffnet die Inspector-Leiste zum Ändern des
  Patterns (`P1–P8`), Verschieben (`◀ Takt` / `Takt ▶`), Ändern der
  Wiederholungen (`Wiederholung −1` / `+1`) und Duplizieren.
- **Pattern vom Zeitstrahl entfernen:** direkt über das **`×`** auf dem Block,
  über **„🗑 Entfernen“** im Inspector, über **`−`** / **„🗑“** im Spurkopf oder
  per Tastatur (`⌫` / `Delete`). Leere Takte auf einer Spur bleiben während der
  Song-Wiedergabe stumm, sodass echte Drops und Mute-Passagen pro Instrument
  möglich sind.

## iPad-WebApp (Standalone PWA) & Desktop-Brücke

- **Eigenständige iPad-WebApp:** Über Safari auf dem iPad öffnen → **Teilen →
  „Zum Home-Bildschirm“**. Dank `manifest.webmanifest`, Offline-Service-Worker
  (`sw.js`) und iPadOS-Safe-Area-Unterstützung startet Redbird Web im
  Vollbildmodus ohne Browserleiste und funktioniert komplett offline.
- **Austausch mit der macOS Desktop-App (`Redbird.app`):**
  - **Web → Desktop:** Der Button **„Desktop (.redbirdsong)“** exportiert ein
    vollständiges `Redbird.song`-v6-Dokument inklusive aller Patterns,
    Synth-/Drum-/FX-Parameter und des 4-Spur-Arrangements. Dieses Format
    überträgt auch die gewählte Engine und den Patch pro Synth-Spur. Die
    Desktop-App kann `.redbirdweb`-Dateien ebenfalls öffnen. Für die
    Engine-Übertragung an Redbird 1.5.0 **Desktop (.redbirdsong)** verwenden.
  - **Desktop → Web:** Über **„Öffnen“** in der WebApp lassen sich sowohl
    `.redbirdweb`- als auch Desktop-`.redbirdsong`-Dateien laden und
    weiterbearbeiten. Der Browser übernimmt die ersten acht Patterns mit
    jeweils 16 Steps und die dort gespeicherten Step-Noten. Beim Export
    ins Desktop-Format werden Step-Noten oberhalb C4 auf C4 begrenzt.

## Sessions und Sicherung

Drei Demo-Sessions sind enthalten: Midnight circuit, Warehouse 909 und Amber
drift. „Demo laden“ ersetzt die Session. „Neu“ erstellt eine leere Session.
Bei noch nicht als Datei exportierten Änderungen erscheint eine Rückfrage.

Änderungen werden nach ca. 350 ms automatisch im lokalen Browserspeicher
gesichert. Beim erneuten Öffnen wird die letzte gültige Session wiederhergestellt.
**Für dauerhafte Sicherungen „Speichern (.redbirdweb)“ oder „Desktop (.redbirdsong)“
verwenden.** „Öffnen“ liest beide Dateiformate wieder ein.
Ungültige Werte oder Dateien über 2 MB werden abgewiesen; die bestehende
Session bleibt erhalten.

## Umfang der Web-Oberfläche

Der Web-Sequencer bearbeitet pro Spur acht Patterns mit je 16 Steps.
Die beiden Synth-Spuren verwenden eine Step-Piano-Roll, das Arrangement
vier Spuren. Der native Audiokern gibt Stereo aus. Die Oberfläche deckt
das Pattern-Raster, die Factory-Bank und die dort sichtbaren Mixer- und
FX-Regler ab. Freie Notenspuren, Song-Automation und benutzerdefinierte
Drumkits aus Desktop-Projekten werden beim Web-Import ausgelassen.

Browser können Audio in inaktiven Tabs oder beim Ruhezustand aussetzen.
Piano-Roll, Sequencer und Song-Zeitstrahl sind auf kleinen Bildschirmen
scrollbar.

## DSP neu bauen

Die fertigen Dateien `native/redbird.wasm` und `native/factory.pcm` liegen
bereits im Web-Ordner. Zum Neubauen aus den gemeinsamen DSP-Quellen werden
Rust mit dem Ziel `wasm32-wasip1`, Python 3 und das [WASI SDK](https://github.com/WebAssembly/wasi-sdk/releases)
benötigt. Der mitgelieferte Stand wurde mit WASI SDK 34 gebaut.

```sh
rustup target add wasm32-wasip1
WASI_SDK_PATH=/pfad/zum/wasi-sdk Tools/build-web-engine.sh
```

Die WebAssembly-Fassung verwendet den GPLv3-lizenzierten kombinierten
Redbird/OpenRB-DSP. Quellstand und lokale Anpassungen stehen in den
[OpenRB-Integrationsnotizen](../Vendor/OpenRB/README.md).

## Tests

```sh
node --test webversion/tests/model.test.cjs webversion/tests/native-engine.test.cjs
```

Mit lokal installiertem Playwright und Chrome lassen sich auch Editor,
Wiedergabe im Worklet und PWA-Offline-Cache prüfen.

```sh
node --test webversion/tests/browser.test.cjs webversion/tests/native-browser.test.cjs
```

Optional testet `REDBIRD_BROWSER=webkit` die native Worklet-Suite mit
Playwright-WebKit. Für diesen Lauf `native-browser.test.cjs` einzeln starten.
