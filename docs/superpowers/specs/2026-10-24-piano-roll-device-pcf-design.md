# Piano Roll, Device-Solo und PCF-Vorschau

Stand: 24.10.2026. Gesamtentwurf vom Nutzer zur Umsetzung freigegeben.

## Ziel und bestätigte Anforderungen

Die Swift-App soll ein verlässliches Einzeichnen, Auswählen, Verschieben und Löschen von Noten ermöglichen. Gewünscht sind frei wählbare Notenlänge, einstellbares Snap und Anschlagstärke. Solo soll direkt im Device-Panel verfügbar sein. Mehrere Devices sollen gleichzeitig durch den PCF laufen können. Bestätigt ist eine Verlaufskurve für die PCF-Vorschau.

## Ansätze und Entscheidungen

- Für den Piano Roll vorgeschlagen: drei sichtbare Werkzeuge Zeichnen, Auswählen/Verschieben und Löschen. Die Alternative, alle Aktionen weiterhin allein über Klick und Ziehen zu unterscheiden, spart Platz, erhält aber die heute problematische Mehrdeutigkeit. Die Werkzeuge wurden mit dem Gesamtentwurf freigegeben.
- Für PCF wurden Step-Balken und eine Verlaufskurve angeboten. Der Nutzer hat die Verlaufskurve gewählt: Sie zeigt zusätzlich das Abklingen zwischen Triggern und die Wirkung der Regler.
- Für mehrere PCF-Quellen wird ein gemeinsamer Stereo-Bus vorgeschlagen. Separate Filter je Device würden andere Ergebnisse erzeugen und mehr DSP-Zustand benötigen; ein gemeinsamer PCF passt zum vorhandenen globalen Effekt-Panel. Diese technische Entscheidung ist ein Vorschlag des Implementierers.

## Piano-Roll-Bedienung

Für freie/polyphone Noten steht eine kompakte, bei Bedarf zweizeilige Werkzeugleiste bereit:

- Notenlänge: 1/32, 1/16, 1/8, 1/4, 1/2 und 1/1. Vorgeschlagener Startwert: 1/16. Die musikalische Länge ist unabhängig von der Snap-Auswahl; lange Noten werden am Pattern-Ende begrenzt.
- Snap: Aus, 1/32, 1/16, 1/8, 1/4, 1/2 und 1/1. Die bestehende Triolenbehandlung bleibt erhalten. Umstellen des Rasters verändert bestehende Noten nicht.
- Zeichnen: Klick in freie Fläche erzeugt genau eine Note mit gewählter Länge und Anschlagstärke. Klick auf eine Note wählt sie aus. Es gibt kein implizites Löschen und kein Verlängern durch versehentliches Ziehen beim Einzeichnen.
- Auswählen/Verschieben: Klick wählt eine Note; Ziehen verschiebt sie nach einer kleinen Bewegungsschwelle. Der Abstand zwischen Maus und Notenanfang bleibt erhalten. Ziehen am rechten Rand ändert die Dauer. Ein einfacher Klick verändert weder Position noch Dauer.
- Löschen: gezielter Klick löscht die getroffene Note. Der vorhandene Löschen-Button bleibt für die Auswahl verfügbar.
- Anschlagstärke: numerischer Wert mit Slider, MIDI-Skala 1–127. Bei Auswahl wird die betreffende Note bearbeitet; ohne Auswahl der Vorgabewert für neue Noten. Auswahl einer Note überschreibt den Vorgabewert nicht. Intern wird der vorhandene normalisierte Velocity-Wert verwendet.

Auswahl und aktive Ziehbewegungen werden beim Pattern-Wechsel zurückgesetzt. Noten-IDs bleiben bei Änderungen stabil. Kleine Mausbewegungen, Scrollen, Zoom und Seitenübergänge dürfen keine zusätzlichen Noten oder Löschaktionen auslösen. Neue Einstellungen bleiben zunächst Editor-Zustand; keine Änderung des Song-Dateiformats.

Die klassische TB-303-Step-Ansicht bildet einen monophonen Step-Sequencer mit Accent/Slide ab. Sie erhält keine vorgetäuschte freie Velocity oder beliebige Notenlänge. Die neuen Notenwerkzeuge gelten für den freien Piano Roll, der auch beim TB-303 im freien Pattern-Modus verwendet wird; der Step-Editor bleibt erhalten.

## Solo im Device-Panel

Alle vier Devices erhalten einen sichtbaren SOLO-Schalter neben MIX. Vorgeschlagen ist additives Solo: mehrere Solo-Schalter können gleichzeitig aktiv sein. Sobald mindestens ein Device solo ist, werden die anderen Devices im Audio-Mix ausgeblendet. Die gespeicherten MIX-Schalter bleiben dabei erhalten und gelten nach Aufheben von Solo wieder. Ein solo geschaltetes Device ist während Solo hörbar, auch wenn sein MIX-Schalter zuvor aus war.

Solo ist zunächst ein temporärer Abhörzustand und wird beim Laden eines Songs zurückgesetzt. Live-MIDI und Sequencer müssen dieselbe Solo-Entscheidung verwenden. Vorhandene Effekt-Nachklänge dürfen natürlich ausklingen.

## PCF-Routing

Jeder PCF-Schalter im Device bleibt unabhängig aktivierbar. Die gegenseitige Abschaltung muss sowohl in der App als auch in den tatsächlich verwendeten Audio-Backends entfernt werden. Die ausgewählten hörbaren Quellen werden in einen gemeinsamen Stereo-PCF-Bus summiert und einmal pro Sample verarbeitet. Nicht ausgewählte Quellen werden direkt zugemischt. Die bisherige Position von Distortion, Compressor, Delay-Sends und Lautstärke im Signalweg soll soweit möglich erhalten bleiben; die konkrete Bus-Insertion ist anhand der vorhandenen Backend-Pipelines im Implementierungsplan festzulegen.

Die gemeinsame Filterhüllkurve läuft genau einmal pro Sample weiter, unabhängig von der Anzahl gerouteter Devices. Ein ausgeschalteter globaler PCF lässt alle Quellen ungefiltert durch. Bestehende Songs mit einer einzelnen PCF-Quelle bleiben kompatibel. Kein automatischer Pegelausgleich beim Hinzufügen weiterer Quellen.

## PCF-Verlaufskurve

Direkt unter der Patternnummer erscheint eine kompakte Kurve über einen vollständigen Pattern-Zyklus. Horizontal wird musikalische Zeit dargestellt, vertikal die normalisierte Filteröffnung. Triggerpositionen und Zyklusdauer sollen erkennbar sein. Die Vorschau funktioniert auch bei gestoppter Wiedergabe und ausgeschaltetem PCF.

Die Kurve berücksichtigt Pattern, Tempo, Basisfrequenz FREQ, Modulationsstärke AMT und Abklingen DEC. Sie aktualisiert sich beim Ändern dieser Werte. Q und LP/BP verändern die Filtercharakteristik, nicht den dargestellten Cutoff-Verlauf. Die Kurve ist eine Vorschau des wiederholten Zyklus einschließlich des Abklingens vom vorherigen Durchlauf, keine Audio-Wellenform und kein Frequenzgang. Ein animierter Positionszeiger ist nicht Teil dieser Änderung.

Wichtig: Die Backends verwenden derzeit unterschiedliche PCF-Tabellen und Hüllkurven. Der Swift-RenderKernel verwendet PCFFilter mit 16 Steps und 20–800 ms Decay; Referenz-/Native-Implementierungen verwenden OriginalPCFPatterns mit variablen Perioden/Rastern und 30–1230 ms Decay. Die Vorschau muss zum ausgewählten Backend passen und dessen tatsächliche Daten bzw. gemeinsame reine Berechnungsfunktionen verwenden. Die Klangalgorithmen werden dafür nicht vereinheitlicht. Berechnung und Zeichnung erfolgen außerhalb des Audio-Callbacks.

## Grenzen und technische Leitplanken

Bestehende SwiftUI-/Combine-Struktur und macOS-13-Unterstützung beibehalten. Keine neuen Abhängigkeiten. Audio-Callbacks bleiben ohne UI-Arbeit, Locks oder zusätzliche Laufzeit-Allokationen. Die PCF-Vorschau darf keine ganze Rack-Neuberechnung bei jedem Wiedergabe-Tick auslösen. Bedienfelder brauchen eindeutige Beschriftungen und Accessibility-Labels.

Nicht vorgesehen: Mehrfach-Notenauswahl, Velocity-Lane, neue Synthese-Algorithmen, Änderung des Kompressor-Routings oder Änderungen am Plugin-/Song-Dateiformat.

## Nachweis vor Abschluss

Gezielte Tests für Notenlängen, unabhängiges Snap, Klick-/Drag-Abgrenzung, Velocity und stabile IDs; Solo-Kombinationen und Wiederherstellung der MIX-Einstellungen; gleichzeitiges PCF-Routing mehrerer Devices auch nach Laden eines Songs; korrekte Bus-Verarbeitung und finite Audio-Ausgabe pro Backend. Kurvenwerte gegen die jeweilige Hüllkurve prüfen, einschließlich Pattern-Wechsel, variabler Zykluslänge und Extremstellungen. Swift-App bauen und betroffene vorhandene Tests ausführen. Werkzeugleisten und Effekt-Panel auf Überlauf und abgeschnittene Controls prüfen.

## Freigabe

Die Verlaufskurve und der Gesamtentwurf wurden bestätigt; der Nutzer hat die vollständige Umsetzung beauftragt. Technische Integrationsentscheidungen und Prüfergebnisse stehen im Implementierungsplan.
