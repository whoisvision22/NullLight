# NullLight

Lichtsteuerung mit violetter Oberfläche, Szenenprogrammierung und einer 2D-/3D-Vorschau. Entwicklungsstand: **v0.2.21**.

## Herunterladen

**[Aktuelle Downloads für Mac und Windows-Demo](https://github.com/whoisvision22/NullLight/releases/latest)**

- **Mac-App:** ZIP entpacken und NullLight.app in Programme kopieren. Enthält Art-Net-Ausgabe und Updates über GitHub. Die App ist ad-hoc signiert und nicht von Apple notarisiert; beim ersten Start gegebenenfalls Rechtsklick → Öffnen verwenden.
- **Windows-Demo:** ZIP vollständig entpacken und NullLight-starten.cmd öffnen. Alternativ NullLight.html im Browser öffnen. Keine Installation nötig. Diese Demo sendet keine echten DMX-/Art-Net-Daten.
- **Raspberry Pi:** Linux-Server mit lokaler DMX-Ausgabe über OLA für UART-HAT oder USB-Adapter sowie Art-Net. Bedienung im Browser. [Raspberry-Pi-Anleitung](docs/RASPBERRY-PI.md)

[Pro DJ Link und Bounce einrichten](docs/RASPBERRY-PI.md#pro-dj-link). Der Tempo-Master gibt den Beat für Szenen und neun Beamer-Visuals vor. Die Deckübersicht zeigt Quelle, Track-ID, Beatposition und Tempo. [MCP einrichten](docs/MCP.md).
Die Downloads werden nach Übernahme und Veröffentlichung einer neuen Version aktualisiert.

Der Code lässt sich ebenfalls direkt ausprobieren: NullLight-starten.cmd im Repository startet demo/NullLight.html.

## Updates und neue Versionen

In der Mac-App: **Updates → Nach Updates suchen → Herunterladen und neu starten**. Ein eigener Dialog zeigt Prüfung, Download-Fortschritt und Vorbereitung. Schließen / Abbrechen stoppt einen laufenden Download vor der Aktivierung. Die Dateien werden mit SHA-256 geprüft und erst vollständig vorbereitet übernommen. Die Show wird vor dem Neustart gespeichert, vorherige Versionen bleiben erhalten. Ein fehlgeschlagener Download ersetzt die vorhandene Version nicht. App-Starts benötigen keine Internetverbindung.

Dieses erste GitHub-Updatepaket benötigt die neue Mac-App einmalig als Download. Die Dateidemo unter Windows wird durch Herunterladen der neuen Demo ersetzt.

Jeder geprüfte neue Versionsstand auf main wird durch GitHub Actions gebaut. Wenn version.json eine neue Versionsnummer enthält, veröffentlicht der Workflow automatisch Mac-App, Windows-Demo und Update-Dateien. Ein bereits vorhandenes Release wird nicht überschrieben. Die verbindlichen Arbeitsschritte für künftige Änderungen stehen in AGENTS.md.

## Neuer Arbeitsablauf

Laser und Nebelmaschine sind eigene Gerätearten. Für universelle Laser stehen
freie Kanäle (`U`) zur Verfügung; die Kanalzahl lässt sich anpassen. Bei der
Nebelmaschine bezeichnet `F` den Ausstoß, weitere Kanäle können frei belegt
werden. In Szenen erhält jeder Kanal einen Regler von 0 bis 255. Die Bedeutung
und Wertebereiche richten sich nach dem Gerätehandbuch. Die Werte bleiben pro
Step gespeichert. **Ausgabe auf null** stoppt die ausgewählten Effektgeräte;
Blackout nullt alle Kanäle. White/Flash aktiviert Laser und Nebelmaschine nicht.

Unter **Lichter** zeigt jede Zeile ein Gerät. Das **+** öffnet den Geräteeditor;
die Kanalfolgen-Auswahl richtet sich nach der Geräteart. Unter **Aufbau → + Bühne**
lässt sich eine Bühne mit eigenen Maßen und Höhe ergänzen, in 2D ziehen oder per
Pfeiltaste im 0,5-m-Raster verschieben. Die Bühne bleibt im jeweiligen Aufbau
gespeichert und ist auch in der 3D-Vorschau sichtbar.

Im rechten Kasten Szene werden Bank, nummerierte Szenentasten, Name und Speichern gemeinsam angezeigt. Neue Szenen entstehen in der ausgewählten Bank. Ungespeicherte Step-Änderungen erscheinen oben mit direktem Speichern-Knopf. Rückgängig/Wiederholen umfasst Show-Änderungen und Farbentwürfe; Texteingaben behalten ihre üblichen Tastenkürzel. Rückgängig und Wiederherstellen sind bei aktiver echter Ausgabe gesperrt.

Steps können gezogen oder mit den Pfeilen sortiert werden. Alt/Option beim Ablegen kopiert einen Step. Unter Verbindung bzw. über Sicherungen sind die letzten zehn lokalen Sicherungsstände zugänglich. Automatische Sicherungen erfolgen bei Änderungen spätestens nach 30 Sekunden; bitte wichtige Shows zusätzlich exportieren. Die Sicherungen liegen im selben Browser/App-Speicher und ersetzen keine externe Sicherung.

## Funktionen

- Einzelne Geräte mit manueller DMX-Adresse und Kanalfolge; Symbole für PAR, Panel, Strobo, Moving Head und LED-Streifen.
- Einstellbare Grundfläche und 0,5-m-Raster; Geräte aus dem Aufbau entfernen und wieder hinzufügen.
- Szenen und Steps, sechs zuletzt gewählte Farben und Dunkelphase nach einem Step.
- ⌘/Strg + Klick für mehrere Steps und gemeinsame Zeitänderungen.
- 48 nummerierte Performance-Plätze mit einstellbaren Buttonfarben.
- Mehrfachauswahl, gespeicherte Wiedergabegruppen und Reihenfolgen sowie Zufallswiedergabe.
- Einklappbare Master-Gruppen zur gemeinsamen Helligkeitssteuerung.
- Optionaler OpenAI-Szenenassistent mit eigenem API-Schlüssel und Vorschau vor Übernahme.
- CDJ-Beatsteuerung für vorhandene Szenen: 1, 2, 4, 8 oder 16 Beats pro Step, Playerwahl und Blackout bei Signalausfall.
- MCP über stdio: Status, Wiedergabe und Programmierung von Scheinwerfern, Szenen und Steps mit Freigabe in der Oberfläche. [MCP einrichten](docs/MCP.md)
- Moving Heads mit frei belegbarer DMX-Kanalfolge, Pan/Tilt-Reglern und 16-Bit-Überblendung bei belegten Feinkanälen.

Shows bleiben im jeweiligen Browser bzw. der Mac-App gespeichert. Unter **Verbindung → Show exportieren / Show laden** lassen sie sich sichern und übertragen.

## Entwicklung

Node.js 22 oder neuer, keine npm-Abhängigkeiten:

```sh
npm test
npm run test:demo
npm run build:demo
npm run build:pi
```

Mac-Prüfung und Paketbau:

```sh
/usr/bin/ruby tests/updater-check.rb
/usr/bin/ruby scripts/build-mac.rb
```

Pi-/Server-Prüfung mit Ruby und WEBrick: `npm run test:pi`.
Start auf dem Pi: `sh native/raspberrypi/start.sh`.
Der MCP-Client startet `node native/mcp/server.cjs` als stdio-Prozess.

Die Mac-App nutzt das mit macOS gelieferte Ruby; WEBrick wird mitgeliefert. Mindestversion für das Paket ist macOS 12. Der ausführbare Launcher wird nur durch einen neuen kompletten Mac-Download aktualisiert. Die Update-Quelle ist fest an dieses NullLight-Repository gebunden. Prüfsummen schützen die Übertragung, ersetzen aber keine Entwickler-Signatur.

- app/: Oberfläche der installierten App mit leerem Patch.
- demo/: eigenständige Browser-Demo mit Beispielgeräten.
- native/macos/: Mac-Fenster, Art-Net, Mapping und GitHub-Updater.
- native/raspberrypi/: Linux-Start und optionaler systemd-Benutzerdienst.
- native/mcp/: MCP-stdio-Server; nutzt die authentifizierte Engine-API.
- scripts/: Paketbau.
- tests/: Prüfungen für Szenen, Gruppen, Wiedergabe und Update-Sicherheit.

Das neue Ring-Logo wird mit der Mac-App als Dock-Symbol ausgeliefert. Dafür die aktuelle Mac-App einmal vollständig herunterladen und ersetzen; Inhaltsupdates ändern das Bundle-Symbol nicht.

Jeder Aufbau verwaltet eigene Banks, Szenen und Wiedergabegruppen. Alte gemeinsame Szenen werden in vorhandene Aufbauten kopiert. Wechseln stoppt die laufende Szene. Geräte bleiben gemeinsam. Der Master bietet Ausblenden, Flash (mit Master-Gruppen und Blackout-Vorrang), Tempo-Faktoren und Sperre. Bei CDJ-Sync gibt der Player das Tempo vor.

## Null Labs Pixelbars und KI

Unter Lichter → Null Labs · Pixelbars den Adressplan für die geplanten zehn WS2815-Bars anlegen. [Pixelbar- und KI-Anleitung](docs/PIXELBARS-KI.md).

### LED-Bar-Effektstudio

Im Reiter **LED Bars** wählst du deine Pixelbars, ihre Reihenfolge und Montagerichtung. Lauflicht, Welle, Farbverlauf, Mitte, Abwechseln, Sparkle, Regenbogen und Einfarbig werden direkt animiert. Die Vorschau sendet kein Licht. Mit **Als neue Szene in Perform speichern** wird der Effekt im aktuellen Aufbau abgelegt; eine gespeicherte LED-Szene lässt sich dort erneut laden. In Perform starten, um über Art-Net auszugeben. Der Editor verändert keine manuell programmierten Szenen.

### RGBW und drei Streifen pro Bar

Neue Bars werden mit **3 × 60 = 180 RGBW-Pixeln** angelegt. Alle drei Streifen erscheinen auf der frei anordbaren Mapping-Fläche. Ziehen verschiebt die Bar; „↻ 90°“ dreht sie. Die Mapping-Achse bildet Effekte über X, Y oder radial ab. Positionen und Winkel gehören zur gespeicherten Effekt-Szene des jeweiligen Aufbaus.

**Vorhandene Bars:** Im LED-Bar-Reiter bei gestoppter Ausgabe **Auf 3 × 60 umstellen** wählen. Dabei werden die Pixelprofile auf RGBW und die Startadressen auf Universenpaare umgestellt. Geräte-IDs und vorhandene Szenen bleiben erhalten. Auch den Controller neu konfigurieren.

**RGBW-Controller:** 512 Kanäle / 128 RGBW-Pixel je Universum und fortlaufende Ausgabe. Pro Bar: Pixel 1–128 im ersten, Pixel 129–180 im zweiten Universum. Die nächste Bar beginnt zwei Universen später. Zehn Bars nutzen standardmäßig 20 Universen (1–20). RGBW-/GRBW-/WRGB-Kanalfolge in App und Controller abgleichen. Der konkrete RGBW-Streifentyp und die Versorgung müssen zum Controller passen; ein gewöhnlicher Art-Net-zu-DMX-Knoten erzeugt kein adressierbares LED-Signal.

**Weißsteuerung:** Szenen und LED-Effekte haben einen eigenen W-Regler. „Weiß automatisch“ gewinnt Weiß aus RGB-Farben; manuell gesetztes W lässt sich unabhängig hinzumischen. Bestehende RGBW-Fixtureprofile nutzen ihren W-Kanal. RGB-Fixtures mischen Weiß über R/G/B; vorhandene manuelle Geräteprofile werden nicht automatisch umadressiert. Ältere WS2815-Profile werden weiterhin als RGB unterstützt, mit 510 Kanälen pro Universum.

Die Ausgabe ist softwareseitig geprüft; echte RGBW-Bars wurden noch nicht am physischen Aufbau getestet.

### LED-Bar-Clip-Pult ab v0.2.16

Links einen Effekt-Clip oder eine gespeicherte LED-Szene laden. Die mittlere Vorschau übernimmt die Positionen und Z-Drehung aus **Aufbau**, einschließlich der Grundfläche; Geometrie dort ändern. Neue/erneut geladene Effekte folgen dem aktuellen Aufbau. Bereits laufende ältere Szenen behalten bis zum erneuten Speichern ihr bisheriges Mapping.

Mit +/− bis 400 % zoomen. Eine Bar anklicken oder in der **Pixel-Lupe** wählen: Alle 180 Pixel sind als drei Reihen mit je 60 Kästchen sichtbar. Bei kleinen Fenstern horizontal scrollen. Ein Pixel-Klick zeigt die Nummer; das ändert keine Farben. Regler und Speichern befinden sich rechts. Meteor, Scanner, Mehrfach-Lauflicht, Blitzer, laufende Punkte, Sparkle und Funkeln bieten bewegte beziehungsweise punktuelle Effekte. Farbflächen bleiben aufklappbar.

### Gemeinsame Darstellung ab v0.2.16

LED Bars nutzen wieder den Studio-Aufbau mit Bars links, Vorschau/Effekten mittig und Speichern rechts. Die Vorschau ist jetzt derselbe Visualizer wie in Aufbau, Szenen und Perform: gemeinsame Positionen, Grundfläche, Z-Drehung und 2D-/3D-Kamera. 180er-Bars werden überall als 1 m lange Bar mit drei Streifen dargestellt. Die Pixel-Lupe bleibt darunter.

**Bars mit Abstand anordnen** verteilt die Bars im gemeinsamen Aufbau mit 1,5 m Abstand und passt bei Bedarf die Grundfläche an. Dies verändert die tatsächlichen Aufbaupositionen; die Änderung erscheint in allen Bereichen. Bei aktiver Ausgabe zuerst die Ausgabe stoppen.

**Drei LED-Streifen:** Gemeinsam, mit Versatz oder einen der drei Streifen einzeln wählen. Einzelstreifen deaktiviert die übrigen Streifen einschließlich W. In Linien- und Parallel-Modus laufen Effekte über die 60 Spalten jeder Bar; der Versatz erzeugt unterschiedliche Phasen pro Streifen.

### Lesbare Pixelvorschau ab v0.2.16

Die große Pixel-Vorschau steht direkt oben im LED-Bar-Reiter. Eine Bar aus der Liste wählen; ihre 180 LEDs erscheinen als drei große Reihen. Darunter bleibt die gemeinsame Aufbau-Übersicht. Die Übersicht stellt die räumliche Anordnung dar; die große Vorschau dient zum Beurteilen einzelner Pixel. Neue Bars werden beim ersten Anlegen im LED-Reiter automatisch ausgewählt.

**Pixelgröße im Visualizer:** „Pixel groß“ vergrößert die 2D-Bühne um die ausgewählte Bar. Mit +/− weiter zoomen, den Hintergrund ziehen zum Verschieben. „Übersicht“ stellt die Gesamtansicht wieder her. Die gemeinsame Kamera verändert keine Gerätepositionen. Die Pixel-Lupe verwendet quadratische Kästchen.

### SVG-LED-Visualizer ab v0.2.16

Im LED-Bar-Reiter eine Bar links anklicken. **180 Pixel** rahmt die komplette Bar einschließlich aller drei Reihen ein; **Gesamter Aufbau** zeigt die räumliche Anordnung. Die kleine Aufbaukarte wechselt direkt zu einer anderen Bar. Haken links bestimmen die am Effekt beteiligten Bars, der violette Rahmen markiert die betrachtete Bar. Die Vorschau schaltet keine Hardware ein.

Alle Pixel sind einzeln gezeichnete SVG-Quadrate mit sichtbaren Umrissen, auch wenn sie dunkel sind. Ein Klick zeigt Pixelnummer, Streifen, LED-Nummer und aktuelle Vorschaufarbe. Die tatsächlichen Abmessungen unter **Abmessungen** eingeben (Vorgabe 1 m Länge und 0,1 m Breite). Die Gesamtansicht ist maßstabsgetreu; die 180-Pixel-Ansicht vergrößert gleichmäßig, ohne das Seitenverhältnis zu ändern. Positionen und Z-Drehungen stammen aus Aufbau.

Beim ersten Öffnen werden bekannte, alte Null-Labs-Profile mit 60 Pixeln bei gestoppter Ausgabe auf 3 × 60 RGBW umgestellt. Vorher wird eine lokale Sicherung angelegt. IDs, Positionen und Szenen bleiben erhalten; Art-Net-Universen werden auf freie Paare verteilt und müssen mit dem Controller übereinstimmen. Andere individuelle RGB-Profile werden nicht automatisch geändert. Bei aktiver Ausgabe erfolgt keine Umstellung.

Für Sparkle, Lauflicht und andere Effekte Farben, Zeit und Dichte direkt einstellen; Streifen-Modi, Helligkeit, W und BPM befinden sich unter den weiteren Einstellungen. Rechts den Effekt mit Namen und Bank speichern, anschließend in Perform starten.


## Banks, Patterns und Effekt-Kombinationen (v0.2.19)

Die gemeinsame Bankleiste verwendet Buchstaben und nummerierte Patternplätze (A01, A02, B01 …). Die vorhandenen Bank- und Szenennamen bleiben als Beschriftung erhalten. Jeder Aufbau behält seine eigenen Banks und Patterns. Der Zielplatz für die LED-Effektwerkstatt wird oben gewählt; ein belegtes fremdes Pattern wird nicht still überschrieben.

In der Effektwerkstatt schaltet ein Klick auf eine Effektkarte den Effekt zur Kombination hinzu oder aus. Die Liste zeigt bis zu acht Effekte; dort wählt man die zu bearbeitende Ebene, ihre Stärke und die Mischung (Addition, hellster Wert oder Maske). Die Kombination wird als ein Pattern gespeichert.

BPM per Mikrofon befindet sich aufklappbar im Perform-Master und auf der LED-Seite. Zuerst einschalten und Mikrofonzugriff erlauben. Die separate Tempoübernahme wartet auf drei sichere Messungen. Audio bleibt lokal und wird nicht gespeichert. Bei Half-/Double-Time die Korrekturtasten verwenden. Die Mac-Version benötigt einmalig den vollständigen Download v0.2.19 wegen der Mikrofon-Berechtigung im App-Bundle (Bootstrap 4); alte App-Hüllen können diesen Eintrag nicht per Inhaltsupdate bekommen. Bei Browserzugriff über LAN benötigt Mikrofonzugriff HTTPS, alternativ lokal auf localhost starten.
