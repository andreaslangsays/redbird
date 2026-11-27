# Redbird Web — Entwurf und Umsetzung

## Erweiterung 2026-11-27

Die aktuelle HTTP-Fassung verwendet den nativen Redbird-DSP als WebAssembly
in einem AudioWorklet. Dieses Dokument hält den Entwurf der vorherigen
Web-Audio-Fassung fest. Start und Build stehen in [README.md](README.md).

## Ziel und freigegebener Umfang
Eigenständige, vereinfachte ReBirth-338-Groovebox in der Optik der vorhandenen
Redbird-App. Einstieg index.html, ausschließlich HTML5, Vanilla-JavaScript und
CSS3, keine Laufzeitabhängigkeiten, kein Build. Umsetzung vom Nutzer mit
„Lege los“ freigegeben. Alle Änderungen bleiben im gewünschten Unterordner.

## Entwurf
- Dunkles Metallrack mit Holzseitenteilen, warmen LEDs, zwei Synth-Racks,
  zwei Drum-Machines, gemeinsamem Editor und rechter Master-FX-Spalte.
- Zwei monophone 303-artige Synths mit Saw/Square, Tuning, Cutoff, Resonance,
  Envelope, Decay, Accent und gleitenden Noten. Web Audio statt nativer DSP.
- 808/909 mit je elf vereinfachten synthetisierten Drum-Stimmen, Lautstärke,
  Stimmung und Decay pro Stimme. Kein Sample-Download erforderlich.
- Je Instrument acht unabhängige 16-Step-Patterns. Bass: Noten, Pause, Accent,
  Slide; Drums: aus/normal/accent. Pattern kopieren, löschen, zufällig befüllen.
- Transport mit 60–240 BPM, Swing, Pattern-/Song-Modus. Song ist eine editierbare
  Folge gemeinsamer Pattern-Slots mit 1–8 Wiederholungen pro Eintrag.
- Master-Lautstärke, Meter, Distortion, rhythmischer LP/BP-Filter, synchrones
  Delay und Kompressor. Instrumente mit Level, Pan, Mute und Solo.
- Lokales Autosave, validierter JSON-Import/-Export, drei Demo-Sessions.
  Fehlerhafte Dateien verändern die laufende Session nicht.
- Direkter file://-Start möglich durch klassische defer-Skripte. Audio wird
  erst bei Nutzerinteraktion gestartet. Browser ohne Web Audio zeigen Fehler.
- Vereinfachungen: keine originalen .rbs-Dateien, keine native DSP/Plugins,
  kein MIDI, keine zusätzlichen Redbird-Synth-Engines oder Soundpacks.

## Dateien und Schnittstellen
- index.html: semantischer Rahmen, Transport, Rack, Editor, Hilfe-Dialog.
- style.css: responsives Hardware-Design; horizontales Scrollen nur im Editor.
- model.js: globales RedbirdModel, createSession/demo/validateSession,
  stepDuration und songPosition; auch per CommonJS für Node-Tests nutzbar.
- audio.js: globale RedbirdAudio-Klasse, start/stop/update/audition, Callback
  für hörbaren Step, stabile Vorausplanung auf AudioContext-Zeitbasis.
- app.js: DOM-Ansichten, Editing, Persistenz, Import/Export, Tastaturbedienung.
- tests/model.test.cjs: echter Modell-/Import-/Timing-/Song-Funktionstest.
- tests/browser.test.cjs: UI-, Datei-, Transport-, Layout- und Offline-Audio-Prüfungen.
- README.md: Start, Bedienung, Tests und konkrete Grenzen.

## Plan
1. [x] Modell: Tests für isolierte Patterns, sichere Datei-Validierung, Swing-
   Paarlänge und Song-Wiederholungen schreiben und rot laufen lassen; implementieren.
2. [x] Web-Audio-Engine mit 25-ms-Scheduler/100-ms-Lookahead, Bass-Voices,
   Percussion, Effektgraph und sofortigem Stop implementieren.
3. [x] Rack, Pattern-/Drum-Editor, Song-Arrangement und Dateiverwaltung verbinden.
4. [x] Modelltests, Syntaxprüfung und Browserprüfung von Wiedergabe, Editing,
   Neustart, Song-Modus, Datei-Roundtrip und schmalem Viewport durchführen.

## Prüffokus
Ungültige oder übergroße JSON-Dateien; nicht verfügbare lokale Speicherung;
mehrfache schnelle Play/Stop-Klicks; Modus-/Pattern-Wechsel während Wiedergabe;
Tastaturbedienung ohne unbeabsichtigtes Transport-Toggle in Eingabefeldern.

## Arbeitsprotokoll
- Kontext: Swift-App und Farb-/Layoutdefinitionen gelesen. Repository sauber.
- Entscheidung: direkt im gewünschten webversion/-Ordner arbeiten; keine
  Änderungen an nativen Quellen, keine Installation, keine Veröffentlichung.

- Modell: 7 Tests bestanden; Demo-Test korrigiert, damit auch reine 909-Kicks als spielbar gelten.
- Integration: direkter file://-Start in Google Chrome geprüft; 9 Browser-Tests,
  darunter 26 Offline-Stimmen/Wellenform-Renderings und Filterhüllkurvenprüfung.
- Regression: lange Filter-Ramp-Endpunkte hielten den Cutoff zwischen schnellen
  Noten konstant; Offline-Test zuerst rot, danach Target-Hüllkurve implementiert.
- Visuelle Prüfung: Desktop und Mobil-Screenshots geprüft. Kein Seitenüberlauf
  bei 320/390/768/1024/1440 px.
- Unabhängiges Abschlussreview: zwei P2-Audiofehler gefunden und behoben.
  PCF-Bypass löscht vorgeplante Automation; Clap-Envelope skaliert vollständig
  mit Stimmenpegel/Velocity, Nullpegel erzeugt keine Stimme. Regression zuerst rot.
- Abschluss: 16/16 Modell- und Browser-Tests bestanden; JS-Syntax geprüft.
  Keine nativen App-Dateien verändert. Vorschau auf 127.0.0.1:8765 gestartet.

## Erweiterung 2026-10-22: Scrollbarer Synth-Editor
- Vollständiger Bereich MIDI 24–84 (C1–C6) in einem 300 px hohen Scrollbereich.
- Mausrad/Trackpad/Scrollleiste; Oktavwähler als direkter Sprung.
- Step-Nummern oben sowie Accent und Slide unten bleiben sichtbar.
- Scrollposition pro Synth bleibt bei Editing, Patternwechsel und Synthwechsel
  innerhalb der Sitzung erhalten; neue Sessions starten frisch.
- Regressionstest zuerst rot, danach grün. Gesamtlauf 17/17 bestanden;
  abschließend Scrollen und responsive Breiten erneut geprüft. Editor-Screenshot
  visuell kontrolliert. Kein Eingriff in die Swift-App.
- Nutzerwunsch für separaten Ausbau: Solo-Button auch in der Swift-App.

## Android-Touch-Scrolling 2026-10-22
- Ursache: `touch-action: pan-y` blockierte horizontale native Touch-Gesten;
  sofortiges Malen bei pointerdown änderte zudem Steps beim Wischbeginn.
- Raster erlaubt beide Pan-Achsen und Pinch-Zoom. Touch editiert erst nach
  einem stationären Tap; Wischen/pointercancel verändert keine Patterns.
- Scrollposition wird jetzt für alle vier Instrumente erhalten, auch nach
  Drum-Editing. Desktop-Malen mit Maus bleibt verfügbar.
- Regression mit Android-Chrome-Emulation und echten CDP-Touch-Gesten zuerst
  rot, danach grün: horizontales Scrollen beider Editoren ohne Änderungen,
  vertikales Piano-Scrolling sowie Tap-Editing mit erhaltener Scrollposition.
- Gesamtlauf: 18/18 Modell-/Browser-Tests bestanden. Kein physisches Android-
  Gerät getestet. Für Hosting müssen app.js und style.css aktualisiert werden.

## Eindeutige Step-Zeilen 2026-10-22
- Synth-Panels: 16 nicht interaktive LEDs mit Step-Nummer, Accent-Punkt und
  Playhead; der separate Piano-Roll-Button bleibt der Einstieg zum Editor.
- Drum-Panels: 16 direkt bearbeitbare Steps der ausgewählten Stimme. Beschriftung
  nennt Stimme und Bedienung. Klick/Tap schaltet aus → normal → Accent → aus.
- Panel-Editing ändert ausschließlich die gewählte Stimme, synchronisiert den
  großen Editor und lässt Button-Fokus sowie Scrollposition bestehen.
- Regression zuerst rot, danach grün. 19/19 Tests bestanden; Synth-Panel und
  mobiles Drum-Panel zusätzlich visuell geprüft.
