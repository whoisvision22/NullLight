# NullLight MCP-Server

Der Server in `native/mcp/server.cjs` spricht MCP über stdio
(Protokollversion 2025-06-18) und benötigt Node.js 22 oder neuer, ohne npm-Abhängigkeiten.
Er verbindet sich mit der laufenden Mac- oder Raspberry-Pi-Engine per
authentifiziertem HTTP. Der stdio-Prozess wird durch den MCP-Client gestartet.
Er ist keine öffentliche HTTP-MCP-Schnittstelle und läuft nicht direkt in der Dateidemo.

## Client einrichten

Quellcode bzw. Raspberry-Pi-Paket lokal ablegen und im MCP-Client einen
stdio-Server mit dem absoluten Pfad zur Datei konfigurieren. Beispiel:

```json
{
  "mcpServers": {
    "nulllight": {
      "command": "node",
      "args": ["/home/pi/NullLight/native/mcp/server.cjs"],
      "env": {
        "NULLLIGHT_URL": "http://127.0.0.1:49365",
        "NULLLIGHT_SESSION_FILE": "/home/pi/.local/state/nulllight/session.key"
      }
    }
  }
}
```

Benutzernamen und Installationspfad anpassen. Auf dem Pi werden URL und
Schlüsseldatei automatisch gefunden, wenn die Standardwerte gelten und der
MCP-Prozess unter demselben Benutzer läuft. Bei einem Client auf einem anderen
Rechner `NULLLIGHT_URL` auf die LAN-IP des Pi setzen und `NULLLIGHT_SESSION`
als private Umgebungsvariable konfigurieren. Die Basisadresse darf keinen
Sitzungsschlüssel enthalten. Unter macOS den Sitzungsschlüssel aus der vom
Engine-Prozess ausgegebenen URL als `NULLLIGHT_SESSION` konfigurieren; er ändert
sich beim Neustart der Mac-App. Die MCP-Datei stammt aus diesem Quellpaket,
nicht aus dem macOS-App-Updater. Für Verbindungen im LAN gelten die Hinweise
in [RASPBERRY-PI.md](RASPBERRY-PI.md).

Keine Schlüssel in Git oder öffentliche Client-Konfigurationen übernehmen.
Der Server schreibt ausschließlich JSON-RPC auf stdout. Direktstart zur
Diagnose: `node native/mcp/server.cjs` (wartet auf MCP-Eingaben auf stdin).

## Werkzeuge

| Werkzeug | Wirkung |
| --- | --- |
| `nulllight_status` | Ausgabe- und CDJ-Status, aktiven Aufbau, Szenen- und Geräte-IDs sowie Kanalfolgen lesen |
| `nulllight_add_fixture` | DMX-Gerät mit Name, Typ, Startadresse und Kanalfolge anlegen. Gibt die Geräte-ID zurück |
| `nulllight_get_scene` | Szene lesen. Mit `stepNumber` auch gespeicherte Werte eines Steps abfragen |
| `nulllight_save_scene` | Szene anlegen oder über eine vorhandene `sceneId` aktualisieren. `steps` ersetzt bei Angabe die komplette Step-Liste |
| `nulllight_set_step` | Einen nummerierten Step bearbeiten oder an der nächstfreien Nummer anhängen |
| `nulllight_play_scene` | Vorhandene Szene über `sceneId` starten; kann reales Licht einschalten |
| `nulllight_set_master` | Helligkeit über `level` zwischen 0 und 100 ändern |
| `nulllight_blackout` | Manuellen Blackout setzen |
| `nulllight_stop` | Wiedergabe stoppen und Blackout setzen |

In Verbindung → MCP-Fernsteuerung die Fernsteuerung freigeben. Die Freigabe ist
nach jedem Browser-Neustart aus. Statusabfragen erfordern den Sitzungsschlüssel;
steuernde Befehle zusätzlich eine aktive und freigegebene Bedienoberfläche.
Befehle werden erst nach Bestätigung der Ausführung als erfolgreich gemeldet.
Ein ausgeschaltetes oder getrenntes Art-Net wird durch MCP nicht aktiviert.
Szene starten beendet manuelle Overrides; Blackout bleibt bis zur nächsten
Szene bzw. einer manuellen Freigabe aktiv. Während des CDJ-Syncs folgt die
über MCP gestartete Szene dem gewählten Beat-Raster.

## Shows programmieren

1. DMX-Ausgabe in **Verbindung** stoppen und die **MCP-Fernsteuerung** freigeben.
2. Mit `nulllight_status` den aktiven Aufbau und vorhandene Geräte prüfen.
   `nulllight_add_fixture` legt fehlende Geräte an und liefert ihre IDs.
3. Mit `nulllight_save_scene` die Szene speichern. Eine selbst gewählte, stabile
   `sceneId` erlaubt das Wiederholen eines Aufrufs ohne zusätzliche Szene.
   `live: true` zeigt die Szene in **Perform** an.
4. Mit `nulllight_set_step` einzelne Steps ändern oder am Ende anhängen.
   Step-Nummern beginnen bei **1**. Änderungen gelten für die geöffnete Show
   im aktiven Aufbau und werden im Browser gespeichert. Danach kann sie über
   **Verbindung → Show exportieren** als JSON übertragen werden.

Mit `nulllight_set_step` bleiben ausgelassene Zeitfelder und Geräte
erhalten. Für jedes angegebene Gerät ersetzt der Aufruf dessen Werte in
diesem Step. Bei ungespeicherten Entwürfen im betroffenen Step fordert
NullLight zum Speichern oder Verwerfen im Setup auf.

### Moving Heads

Beim Anlegen `type: "moving"` verwenden und die Kanalfolge des am Gerät
gewählten DMX-Modus eingeben. `PAN`, `PAN_FINE`, `TILT` und `TILT_FINE`
kennzeichnen die Bewegungs- und Feinkanäle. `PAN_SPEED` bezeichnet einen
gemeinsamen Geschwindigkeitskanal für Pan und Tilt. Für Funktionen wie Gobo,
Farbrad oder Prisma können freie Kanäle als `U` eingetragen werden.
Im Setup sind diese Kanäle als Regler verfügbar.

Für den **U’King ZQ02040** stehen im Gerätedialog unter **Moving Head →
DMX-Kanalfolge** zwei Vorlagen zur Auswahl. Für MCP dieselbe Kanalfolge als
`mapping` übergeben:

- **11 Kanäle:** `PAN,PAN_FINE,TILT,TILT_FINE,PAN_SPEED,D,S,R,G,B,W`
- **13 Kanäle:** `PAN,PAN_FINE,TILT,TILT_FINE,PAN_SPEED,D,S,R,G,B,W,U,U`

Im 13-Kanal-Modus steuern Kanal 12 und 13 die internen Programme und den
Reset. Beide stehen bei einer neuen Szene auf 0. Den passenden DMX-Modus am
Gerät anhand der [Herstelleranleitung, PDF-Seite 8](https://www.uking-online.com/cdn/shop/files/ZQ02040-LED-Mini-Moving-Head-Light.pdf?v=1478297709894366910#page=8)
prüfen.

In einem Step gibt `channels` die Rohwerte pro Gerät an. `channel: 1`
bezeichnet den ersten Kanal dieses Geräts, also dessen DMX-Startadresse.
Das folgende Beispiel setzt die ersten beiden Kanäle auf 128 und 0.
Es passt zu einem Gerät, dessen erster und zweiter Kanal Pan und Pan Fine sind.

```json
{
  "sceneId": "mover-test",
  "stepNumber": 1,
  "step": {
    "fade": 2,
    "hold": 4,
    "fixtures": [{
      "fixtureId": "GERAETE-ID",
      "level": 30,
      "channels": [{ "channel": 1, "value": 128 }, { "channel": 2, "value": 0 }]
    }]
  }
}
```

Protokoll: [MCP stdio](https://modelcontextprotocol.io/specification/2025-06-18/basic/transports),
[Lifecycle](https://modelcontextprotocol.io/specification/2025-06-18/basic/lifecycle),
[Tools](https://modelcontextprotocol.io/specification/2025-06-18/server/tools).
