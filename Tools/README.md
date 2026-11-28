# Max-Training

Die Simulation verwendet den normalen Outlap-Start von Kieselring, Auto-Gas, Standard-Antrieb und das Setup 250/50. Jede Aktion läuft bei 120 Hz und besteht aus Links, Geradeaus oder Rechts, jeweils mit optionaler Bremse. Die Zeitnahme und Geisterspur stammen aus denselben Swift-Quellen wie das Spiel.

Die folgenden Befehle starten neue Läufe. Den Start vorher gemeinsam freigeben.

```sh
./Tools/train-max.sh --quick --output /tmp/max-smoke
./Tools/train-max.sh --generations 18 --seed 187 --output /tmp/max-training
```

Ohne Optionen schreibt das Skript den Lauf mit 18 Generationen und 32 Teilnehmern pro Generation nach `outputs/max-training`. `--quick` verkürzt ihn auf zwei Generationen mit jeweils acht Teilnehmern. Bewertungen laufen parallel und werden reproduzierbar nach ihrer Position in der Population ausgewertet.

Aus den regelbasierten Fahrern wird der beste vollständige Lauf als Lehrer gewählt. Ein kleines neuronales Netz passt seine Ausgabe an die Entscheidungen des Lehrers an. Anschließend verbessert eine Evolutionsstrategie mit diagonaler Varianz-Anpassung die Gewichte. Wandtreffer kosten in der Auswahl je 25 ms zusätzlich zur gefahrenen Zeit. Die gespeicherte Zeit entspricht der Uhr im Spiel.

`max-ghost-v1.json` enthält den `LapRecord` des ausgewählten Fahrers. `max-training-v1.json` enthält den Sieger, bis zu vier Vergleichsläufe, Streckengeometrie, Referenzzeit und die Folgen der Sieger-Eingaben von der Outlap bis zur Ziellinie. Die Codes 0, 1, 2 stehen für Links, Geradeaus, Rechts mit Auto-Gas und 3, 4, 5 für dieselben Richtungen mit Bremse. Für jeden Export wird die vollständige Runde erneut ausschließlich aus den erfassten Eingaben gefahren und mit der ursprünglichen Zeitnahme und Geisterspur verglichen.

`max-model-v1.json` enthält Modellspezifikation, Gewichte, Seed und Herkunft des Siegers. Das Werkzeug lädt den erzeugten Checkpoint wieder und prüft, ob das Modell jede gespeicherte Eingabe und die vollständige Geisterspur exakt reproduziert. Ein separater Swift-Spectator kann denselben Checkpoint mit `MaxPolicy.swift` laden und die Eingaben zur Laufzeit berechnen.

## Gespeicherte Generationen vom Server ansehen

Mit Python 3.9 oder neuer lässt sich ein einzelner Lauf auf dem Rechner bereitstellen. Das Verzeichnis enthält die `generation-N.json`-Dateien eines Laufs, optional auch dessen `fastest-verified-v1.json`. Der Server zeigt vorhandene und fertig geschriebene Generationen an.

```sh
python3 Tools/training-server.py /pfad/zum/lauf --port 8765
```

Im Spiel **Training → Zum Trainingslauf → Server ansehen** wählen. Die Adresse ist standardmäßig `http://127.0.0.1:8765`. Unter **Lokal ansehen** liegt der bisherige lokale Trainingslauf. Die zuletzt geladenen Replays bleiben bei einer Verbindungsunterbrechung auf dem Bildschirm. Läuft der Server wieder, lädt die App neue Generationen automatisch.

Der HTTP-Dienst lauscht auf Loopback. Für den späteren Test vom Laptop kann der Dienst dort genauso gestartet und über einen SSH-Tunnel zum Mac geleitet werden. Der Swift-Trainer auf dem Laptop und seine Ergebnisgleichheit sind separat zu prüfen.

`GET /v1/run` liefert Lauf-ID, Physikkennung und verfügbare Generationsnummern. `GET /v1/generation-N.json` liefert deren Originalbericht. `GET /v1/fastest-verified-v1.json` liefert, falls vorhanden, die beste bestätigte Runde samt Eingaben für `MaxTrainer --verify-replay`.

## Fahrer für Freunde freigeben

Für den Test auf demselben Mac den Build einmal mit `FORMULA_HOTLAP_SHARED_DRIVERS_URL=http://127.0.0.1:8765 ./build.sh` erstellen. `local/shared-drivers` ist der dauerhafte Katalog des Servers.

```sh
python3 Tools/training-server.py --shared local/shared-drivers \
  --trainer "outputs/Formula Hotlap Arcade 0.7.4.18.app/Contents/MacOS/MaxTrainer"
```

In der Trainingsansicht einen bestätigten Kandidaten benennen und speichern. Danach in **Trainierte Fahrer** auf **Freigeben** klicken. Auf der Empfängerseite **Geteilte Fahrer** öffnen und **Replay ansehen** oder **Als Ghost fahren** auswählen. Ältere Fahrer sind freigabefähig, sobald dieselbe Runde mit aufgezeichneten Eingaben aus dem Training gespeichert wird. Bei älteren Generationsberichten lassen sich die Eingaben des Laufbesten aus `fastest-verified-v1.json` übernehmen.

### Stand der Freigabe

Für den öffentlichen Betrieb lauscht der Dienst weiterhin auf `127.0.0.1`. `--internet` aktiviert ausschließlich den Fahrerkatalog für einen vorgeschalteten HTTPS-Proxy. Der Katalog nimmt bis zu 500 Fahrer auf und prüft höchstens zwei Einreichungen gleichzeitig. Die App liest die feste HTTPS-Adresse aus dem App-Paket. Der Build setzt sie aus `FORMULA_HOTLAP_SHARED_DRIVERS_URL`. Siehe [Roadmap](../ROADMAP.md).

Der Server veröffentlicht die Zeit, Sektoren und Ghost-Spur aus seiner eigenen Simulation. Die Modellgewichte bleiben auf dem Trainingsgerät.

## Windows-Kernprobe

Der Workflow **Windows verifier** baut den Replay-Prüfer auf einem Windows-Runner. Er prüft das gepackte Binary samt DLLs und den Loopback-Katalog und stellt bei Erfolg `formula-hotlap-windows-verifier-x64` bereit. Das entpackte Paket enthält `START-WINDOWS.cmd` für den Pakettest mit Python. Die feste Runde wurde aus dem mitgelieferten Beispiel-Checkpoint erzeugt. Der Werkzeuge-Build dient der Replay-Verifikation und dem Heimserver.

Für einen Katalogserver baut derselbe Workflow auch `hotlap-catalog-server-linux-x64` für Ubuntu 24.04 unter WSL. Dieses Paket verwendet denselben Prüfer und dieselbe Referenzrunde. Es braucht Python 3 und die Linux-Laufzeitbibliotheken der Distribution. Das AMD64-Archiv unter Linux entpacken, mit `python3 windows-check.py --prebuilt` prüfen und mit `python3 training-server.py --internet --shared ~/formula-hotlap-data --trainer build/MaxTrainer` starten. Der separate Katalogordner bleibt bei einem Update erhalten.

Bei einer Windows-Installation läuft der Katalog in der WSL-Distribution `FormulaHotlap`. Die Windows-Aufgabe **Formula Hotlap Driver Catalog** startet den Prozess beim Systemstart als Linux-Dienstnutzer `hotlap`. Die aktive Version liegt unter `/opt/formula-hotlap/current`, die Daten unter `/var/lib/formula-hotlap/drivers`. Eine lokale Prüfung auf Windows ist `curl.exe --fail http://127.0.0.1:8765/v1/drivers`. Der Prozess bindet nur an Loopback. Der öffentliche Zugriff erfolgt über Tailscale Funnel auf diesen Port.
