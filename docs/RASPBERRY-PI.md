# Raspberry Pi, DMX und Pioneer CDJ-3000

Vorgesehen sind Raspberry Pi 4/5 mit Raspberry Pi OS 64-bit, Ruby und WEBrick.
Der Server kann DMX über einen auf dem Pi laufenden OLA-Dienst oder über einen
Art-Net-Node ausgeben. Die Oberfläche läuft im Browser.

## Installation und lokaler Start

Repository klonen oder Raspberry-Pi-ZIP vollständig entpacken. Im Projektordner:

```sh
sudo apt update
sudo apt install ruby ruby-webrick
sh native/raspberrypi/start.sh
```

Die ausgegebene URL mit Sitzungsschlüssel im Browser öffnen. Der Server bindet
standardmäßig an 127.0.0.1. Der Schlüssel wird mit eingeschränkten Dateirechten
unter `~/.local/state/nulllight/session.key` gespeichert und bleibt bei Neustarts gleich.

## DMX-HAT oder USB-DMX über OLA

```sh
sudo apt install ola
```

1. Für einen UART-HAT den seriellen Port und die HAT-Schalter gemäß der Anleitung
   zur Platinenrevision konfigurieren. Der Hersteller des
   [Zihatec RS422/RS485 HAT](https://www.hwhardsoft.de/deutsch/projekte/rs485-shield/)
   dokumentiert DMX512-Ausgabe mit dem Raspberry Pi 4 und dem nativen UART-Plugin
   von OLA. Die Raspberry-Pi-Konsole darf den UART des HATs nicht belegen.
   Für den [ENTTEC Open DMX USB](https://docs.openlighting.org/ola/conf/ola-ftdidmx.conf.html)
   stattdessen das FTDI-USB-DMX-Plugin von OLA verwenden.
2. In [OLA](https://www.openlighting.org/ola/getting-started/using-ola/) auf Port
   9090 ein Universum anlegen, zum Beispiel **1**. Genau den Ausgang des HATs
   oder USB-Adapters und keine Eingänge zuordnen. In der OLA-DMX-Konsole einen
   Kanal am Scheinwerfer prüfen und die Testwerte danach auf null stellen.
3. In NullLight unter **Verbindung → Lokales DMX über OLA** dasselbe Universum
   wählen und **Lokale DMX-Ausgabe starten**. Einen angeschlossenen
   RGBW-Scheinwerfer mit seiner tatsächlichen DMX-Adresse und Kanalfolge anlegen.

Diese Ausgabe unterstützt ein Universum mit 512 Kanälen. DMX-Kanal-Mapping
funktioniert. Art-Net-Mapping und Pixelbars benötigen den Art-Net-Ausgang.
NullLight übergibt Frames per HTTP an `127.0.0.1:9090`. Bei einem anderen
lokalen OLA-Port setzt du `NULLLIGHT_OLA_PORT` vor dem Start. Die NullLight-Anzeige
bestätigt die Annahme der Frames durch OLA. Den Pegel am physischen Ausgang und
das Verhalten der Scheinwerfer bei Verbindungsverlust am Aufbau prüfen.

## Art-Net-Ausgabe

In **Verbindung → Art-Net über LAN** den Node und die Ethernet-Schnittstelle
auswählen. Der Node muss auf UDP-Port 6454 mit einem ArtPollReply für das
gewählte Universum antworten.

## Bedienung über das LAN

```sh
NULLLIGHT_BIND=0.0.0.0 sh native/raspberrypi/start.sh
```

In der ausgegebenen URL `127.0.0.1` durch die LAN-IP des Pi oder seinen
Hostnamen mit `.local` ersetzen. Den Sitzungsschlüssel beibehalten und privat
aufbewahren: Er erlaubt den Zugriff auf die Lichtsteuerung. Für einen privaten
Show-LAN-Betrieb vorgesehen; HTTP-Port nicht ins Internet freigeben.

Nur einen bedienenden Browser gleichzeitig verwenden. Shows liegen im Speicher
dieses Browsers. Show exportieren/laden überträgt sie auf ein anderes Gerät.
Ein Pi ohne Bildschirm kann den Server ausführen; für Wiedergabe und Ausgabe
muss ein Browser auf einem anderen Gerät geöffnet bleiben. Ein vollständig
autonomer Showplayer ohne Browser ist noch nicht implementiert. Browser im
Vordergrund lassen und Gerätesperre/Ruhezustand vermeiden. Bei fehlenden Frames
stoppt die Engine nach drei Sekunden mit Blackout.

## Autostart als Benutzerdienst

Als normaler Benutzer im Projektordner ausführen:

```sh
sh native/raspberrypi/install-service.sh
# Optional: Dienst auch ohne angemeldete Desktop-Sitzung starten.
sudo loginctl enable-linger "$USER"
journalctl --user -u nulllight -n 10
```

Der Dienst bindet an alle IPv4-Schnittstellen. Die URL steht im Journal.
Stoppen: `systemctl --user stop nulllight`. Entfernen:
`systemctl --user disable --now nulllight` und die selbst erzeugte
`~/.config/systemd/user/nulllight.service` löschen.
Umgebung: `NULLLIGHT_BIND`, `NULLLIGHT_PORT` (Standard 49365) und
`NULLLIGHT_STATE_DIR`. Bei geänderter Netzwerkadresse Server neu starten.

## CDJ-3000 koppeln

1. Pi/Mac und CDJ-3000 per Ethernet im selben IPv4-Netz mit einem Switch verbinden.
2. Rekordbox-analysierten Track am CDJ abspielen. UDP-Port 50001 muss frei und
   im Show-LAN erreichbar sein. Andere DJ-Link-Anwendungen können ihn belegen.
3. Unter Verbindung → Pioneer CDJ-3000 Player 1–6 wählen und Empfang starten.
   „Erster aktiver Player“ bindet sich an den ersten sendenden Player und
   wechselt erst nach mindestens drei Sekunden ohne dessen Beats.
4. „Szenen mit CDJ-Beats steuern“ aktivieren. Beats pro Step wählen:
   1, 2, 4, 8 oder 16. Eine programmierte Szene in Perform starten; ihre Steps
   und die ausgewählten Szenen der Wiedergabeliste wechseln im gewählten Raster.

Pitch-korrigierte BPM, Player und Beat im Takt werden angezeigt. Der Empfang
ist passiv und sendet keine Befehle an den CDJ. Es gibt keine automatische
Tempo-Master-Erkennung, Titelerkennung, Drop-Erkennung oder Track-Cue-Analyse.
Die Beatfolge steuert bestehende Szenen; sie erzeugt keine neue Show.
Eine programmierte Dunkelphase dauert ebenfalls das gewählte Beat-Raster.
Fade-Zeiten der Steps bleiben erhalten. Bei drei Sekunden ohne Beats pausieren
die Steps und die Ausgabe wird dunkel; nach Rückkehr beginnt das Beat-Zählen neu.
White und Blackout haben weiter Vorrang. Nach App-/Browser-Neustart ist Sync aus.

Protokollgrundlage: [Deep Symmetry, Beat-Pakete](https://djl-analysis.deepsymmetry.org/djl-analysis/beats.html).
Pioneer DJ, CDJ und PRO DJ LINK sind Marken ihrer jeweiligen Inhaber;
dies ist eine unabhängige, bislang nicht am Gerät verifizierte Integration.

## Updates

Show exportieren, Dienst stoppen, neues Paket entpacken bzw. `git pull` ausführen,
Dienst neu starten. Sitzungsschlüssel und Browser-Speicher bleiben außerhalb
des Quellcodes. Der Mac-Updater wird auf dem Pi nicht verwendet.
