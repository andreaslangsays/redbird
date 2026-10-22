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

## Pattern- und Song-Modus

Im **PATTERN**-Modus läuft auf jedem Instrument das dort ausgewählte Pattern
als Schleife. Im **SONG**-Modus läuft eine gemeinsame Folge aus Patternnummern:
Ein Slot mit P2 / ×4 spielt Pattern 2 auf allen vier Instrumenten vier Takte
lang. Die gesamte Folge wird wiederholt; maximal 64 Slots, je 1–8 Wiederholungen.
Der gerade laufende Slot und die gespielten Steps leuchten auf.

Im laufenden Song zeigt der Editor das tatsächlich gespielte Pattern.
Pattern-Taster bestimmen weiterhin das Pattern für den Pattern-Modus.
Moduswechsel startet die Wiedergabe am Anfang. Änderungen werden spätestens
beim nächsten noch nicht geplanten Step hörbar (bis zu ca. 100 ms Vorlauf).

## Sessions und Sicherung

Drei Demo-Sessions sind enthalten: Midnight circuit, Warehouse 909 und Amber
drift. „Demo laden“ ersetzt die Session. „Neu“ erstellt eine leere Session.
Bei noch nicht als Datei exportierten Änderungen erscheint eine Rückfrage.

Änderungen werden nach ca. 350 ms automatisch im lokalen Browserspeicher
gesichert. Beim erneuten Öffnen wird die letzte gültige Session wiederhergestellt.
Browserprofil, Privatmodus, file://-Pfad und localhost-Adresse können voneinander
getrennte Speicher haben. Falls Speichern nicht verfügbar ist, zeigt die App
es an. **Für dauerhafte Sicherungen „Speichern“ verwenden:** Das lädt eine
`.redbirdweb`-JSON-Datei herunter. „Öffnen“ liest diese Dateien wieder ein.
Ungültige Werte oder Dateien über 2 MB werden abgewiesen; die bestehende
Session bleibt erhalten. Die Datei enthält alle Patterns, Instrument-/FX-
Parameter und das Arrangement, aber keinen flüchtigen Transportzustand.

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
