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
