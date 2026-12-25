# Raspberry Pi, DMX und Pro DJ Link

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

## Pro DJ Link

1. CDJs und Mac oder Pi per LAN am selben Switch anschließen. Ohne Router können die Geräte automatisch Adressen im Bereich 169.254.x.x erhalten. Jeder Player braucht eine eigene Nummer.
2. Unter Verbindung → Pro DJ Link **Tempo-Master folgen** wählen und den Empfang starten. UDP 50000–50002 müssen frei sein. NullLight meldet sich als Teilnehmer mit freier Nummer ab 7 an und liest die Statuspakete. Für den passiven Empfang auf UDP 50001 stehen die feste Wahl 1–6 und der erste aktive Player zur Verfügung.
3. Einen in rekordbox analysierten Track starten. Die Übersicht zeigt vier Decks und bei Bedarf Player 5 und 6. MASTER folgt dem Tempo-Master der CDJs. Bei einer Übergabe läuft das Beat-Raster weiter. Track-ID, Datenträger, Quellplayer und Track-Beat hängen von den gelieferten Daten ab. Für Titel und Interpret braucht es einen zusätzlichen Datenbankabgleich.
4. Für Licht **Szenen mit CDJ-Beats steuern** einschalten und eine Szene in Perform starten. Jeder Step und jede programmierte Dunkelphase dauert 1, 2, 4, 8 oder 16 Beats. Nach drei Sekunden ohne Beats pausieren die Steps und die Ausgabe wird dunkel. White und Blackout haben Vorrang. Nach erneutem Empfang beginnt die Zählung neu.

## Bounce am Beamer

Unter Verbindung → Bounce die Adresse wählen und den Server starten. Für den lokalen Browser 127.0.0.1 wählen, für einen zweiten Rechner die erreichbare LAN-Adresse. Den angezeigten Link samt Schlüssel im Browser öffnen. Er gilt bis zum Serverstopp. Der separate Server liefert die Projektion und den Beat. Die Lichtsteuerung hat eine eigene Sitzung.

Ein Klick zeigt die Bedienung. F schaltet Vollbild, 1–9 wählen Szenen, X wechselt die vier Trip-Szenen alle 32 Beats, A alle neun Szenen alle 64 Beats. B schaltet das Bild schwarz. Der CDJ-Empfang läuft unabhängig vom Szenen-Sync. Bei Beatverlust läuft das letzte Tempo weiter. Leertaste und Pfeiltasten wechseln zu manuellem Tempo, L zurück zu DJ Link. M nutzt ein lokales Mikrofon, wenn der Browser den Zugriff erlaubt.

[Protokoll für Player-Status und Tempo-Master](https://djl-analysis.deepsymmetry.org/djl-analysis/vcdj.html) · [Beat-Pakete](https://djl-analysis.deepsymmetry.org/djl-analysis/beats.html)

Pioneer DJ, CDJ und PRO DJ LINK sind Marken ihrer jeweiligen Inhaber. Dies ist eine unabhängige Integration.

## Updates

Show exportieren, Dienst stoppen, neues Paket entpacken bzw. `git pull` ausführen,
Dienst neu starten. Sitzungsschlüssel und Browser-Speicher bleiben außerhalb
des Quellcodes. Der Mac-Updater wird auf dem Pi nicht verwendet.
