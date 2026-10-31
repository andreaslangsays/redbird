# Redbird Web Microcomposer

Eine eigenständige, vereinfachte Web-Neuinterpretation von ReBirth 338 mit dem
dunklen Rackdesign der Redbird-App. Nur HTML5, CSS3 und Vanilla-JavaScript;
keine Installation, keine externen Ressourcen, kein Build-Schritt.

## Starten

`index.html` direkt im Browser öffnen und **▶** anklicken. Die erste
Audioausgabe benötigt eine Nutzerinteraktion. Getestet mit Google Chrome;
benötigt Web Audio, moderne JavaScript-Unterstützung und einen Audioausgang.

Alternativ lokal aus dem Repository starten:

```sh
python3 -m http.server 8765 --bind 127.0.0.1 --directory webversion
```

Dann `http://127.0.0.1:8765` öffnen. Die App funktioniert anschließend auch
bei getrennter Internetverbindung. Kein Upload von Songs oder Nutzungsdaten.

## Instrumente und Bedienung

- **Zwei Basslines:** monophone 303-artige Saw-/Square-Synthese. Tuning,
  Cutoff, Resonance, Envelope Modulation, Decay, Accent, Level und Pan.
- **Rhythm 808 / 909:** je elf synthetisierte Stimmen: Kick, Snare, drei Toms,
  Rimshot, Clap, Cowbell, Cymbal, Open und Closed Hat. Pro Stimme Level,
  Tuning und Decay im Drum-Editor; pro Gerät Level, Pan, Mute und Solo.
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
  Rechtsklick wechselt normal/Accent. Stimmenname zum Vorhören anklicken.
- **Drehregler:** vertikal ziehen, Pfeiltasten für einzelne Schritte,
  Shift+Pfeiltaste für größere Schritte, Home/End für Min/Max,
  Doppelklick für Standardwert. Die Werte werden unter den Reglern angezeigt.
- **Transport:** Play/Stop, Zurück zum Anfang, Tempo 60–240 BPM, Swing 0–60 %.
  Die Leertaste schaltet den Transport um, wenn kein Bedienelement fokussiert
  ist. Cmd/Ctrl+S exportiert die Session. Der Stop-Taster beendet auch Effekttails.
- **Master-FX:** Distortion, Pattern Controlled Filter (Lowpass/Bandpass,
  vier rhythmische Kurven), temposynchrones Stereo-Delay, Kompressor und Meter.
  Die feste Reihenfolge ist DIST → PCF → DELAY → COMP. Die Pegelanzeigen zeigen
  denselben zusammengefassten Ausgangspegel auf zwei Balken.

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
    Synth-/Drum-/FX-Parameter und des 4-Spur-Arrangements. Zusätzlich kann die
    macOS Desktop-App über `Ablage → Song öffnen…` (`WebSessionBridge`) auch
    `.redbirdweb`-Dateien direkt öffnen und nahtlos weiterführen.
  - **Desktop → Web:** Über **„Öffnen“** in der WebApp lassen sich sowohl
    `.redbirdweb`- als auch Desktop-`.redbirdsong`-Dateien direkt auf dem iPad
    laden und weiterbearbeiten.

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

## Bewusste Vereinfachungen

Dies ist keine klangidentische Portierung der nativen Engine. Bass und Drums
werden vollständig mit Web-Audio-Oszillatoren, Rauschen, Filtern und Hüllkurven
erzeugt. Es gibt keine originalen Sample-Bänke, Choke-Gruppen, Flam- oder
Einzelausgangsroutings. Basslines sind monophon mit fester Gate-Länge. Keine
zusätzlichen Redbird-Synth-Engines, Piano-Roll-Polyphonie, MIDI, Automation,
RBS-/native Redbird-Dateikompatibilität, AUv3 oder Audioexport.

Browser können Audio/Timer bei inaktiven Tabs, Ruhezustand oder auf mobilen
Geräten unterbrechen. Für laufende Wiedergabe den Tab im Vordergrund lassen.
Die Oberfläche passt sich kleinen Bildschirmen an; Sequencer-Raster und
Song-Folge scrollen bei Bedarf horizontal, das Piano-Roll zusätzlich vertikal.

## Tests (nur für Entwicklung)

Modelltests benötigen nur Node.js:

```sh
node --test webversion/tests/model.test.cjs
```

Die Browserprüfungen benötigen zusätzlich ein verfügbares `playwright`-Paket
und Google Chrome. Test-Abhängigkeiten sind keine Laufzeitabhängigkeiten der App.
Mit dem in dieser Codex-Umgebung vorhandenen Paket:

```sh
NODE_PATH=/Users/andreas/.cache/codex-runtimes/codex-primary-runtime/dependencies/node/node_modules \
  node --test webversion/tests/model.test.cjs webversion/tests/browser.test.cjs
```

Optional `REDBIRD_BROWSER=chromium` für einen installierten Playwright-Chromium
setzen. Die Tests verwenden isolierte Browserprofile und die lokale index.html.
Sie prüfen Editing, Drag-to-Paint, Accent/Slide, Regler, Pattern-Kopien,
Persistenz, tatsächliches Audiosignal, Neustarts, Song-Loops, Datei-Roundtrip,
ungültige Dateien, responsive Breiten, Android-Chrome-Touch-Gesten
(Wischen ohne Bearbeiten, Tippen zum Bearbeiten) sowie Offline-Rendering aller 22
Drum-Stimmen, beider Bass-Wellenformen und unterbrechbarer Filterhüllkurven.
