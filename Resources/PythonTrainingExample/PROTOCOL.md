# Formula Hotlap · Protokoll für Python-Module v1

Formula Hotlap simuliert die Fahrzeuge, misst Runden und zeichnet Replays auf. Dein Modul liefert Lenk- und Bremsbefehle und entscheidet anhand der Ergebnisse, wie die nächste Fahrergeneration entsteht. Für ein eigenes Modul brauchst du einen lokalen Ordner mit `module.json` und einem Python-Skript.

## `module.json`

```json
{
  "version": 1,
  "id": "mein-fahrer",
  "name": "Mein Fahrer",
  "modelDescription": "Beispiel für einen eigenen Regler",
  "entryPoint": "train.py",
  "parameters": []
}
```

Die ID hat 1 bis 64 Zeichen und beginnt mit einem Kleinbuchstaben. Danach sind Kleinbuchstaben, Ziffern, Bindestriche und Unterstriche erlaubt. Wähle eine eigene ID pro Modul. `name` darf maximal 64 Zeichen und `modelDescription` maximal 240 Zeichen haben. `entryPoint` ist der Dateiname eines Python-Skripts im Modulordner. Ohne Angabe sucht die App nach `train.py`.

`parameters` enthält bis zu zwölf Parameter mit eindeutiger `id`, `name`, `kind` (`integer` oder `decimal`), `defaultValue`, `minimum`, `maximum` und `step`. Der Standardwert liegt im Bereich von Minimum bis Maximum, die Schrittweite ist positiv und passt in den Bereich. Für `integer` sind alle vier Werte ganzzahlig.

Die Fahrerzahl gibt die App über `driverCount` vor. Nur der Parameter mit der ID `mutation` ist im Spiel einstellbar. Seine Bedeutung legt das Modul fest. Für alle anderen deklarierten Parameter übergibt die App den jeweiligen `defaultValue` in `settings`. Module ohne Einstellungen deklarieren `"parameters": []`.

## Nachrichten und Reihenfolge

Beim Trainingsstart führt die App `python3 -u` im Modulordner aus. Pro Anfrage sendet sie ein UTF-8-JSON-Objekt mit Zeilenumbruch an `stdin`. Das Modul antwortet mit genau einem JSON-Objekt pro Zeile auf `stdout`, etwa mit `print(json.dumps(reply, allow_nan=False), flush=True)`. Jede Nachricht darf bis zu 256 KiB ohne Zeilenumbruch groß sein. Verwende `stdout` ausschließlich für Protokollantworten.

| App → Modul | Modul → App | Verhalten |
| --- | --- | --- |
| `start` | `ready` | `version` ist beidseitig `1`. `driverCount` liegt zwischen 4 und 64. `seed` ist ein vorzeichenloser 64-Bit-Wert als Dezimalstring. Initialisiere damit bei Bedarf deinen Zufallszahlengenerator und lege eine frische Population mit den übergebenen `settings` an. |
| `actions` | `actions` | Die Anfrage enthält `generation`, `tick` und `observations`. Die Antwortliste `actions` enthält pro beobachteter ID genau eine Aktion mit `id`, `steering` und `brake`. Die Reihenfolge der Antwortliste ist frei. |
| `nextGeneration` | `ack` | Die Anfrage enthält `generation` und `results` mit einer Auswertung pro Fahrer. Aktualisiere die Population vor dem `ack`. Danach setzt die App alle Autos an den Outlap-Start und fragt die nächste Generation ab. |

Die Generationen zählen ab 1, die Ticks ab 0 und die Fahrer-IDs ab 1 bis `driverCount`. Fahrer, deren Versuch beendet ist, verschwinden aus den laufenden Beobachtungen. Ihre Ergebnisse stehen weiterhin in `results`. Nummerierte Fahrerplätze werden beim Wechsel erneut verwendet.

`steering` ist `-1` für rechts, `0` für geradeaus oder `1` für links. `brake` ist ein Boolean. Bei `false` gibt das Auto automatisch Gas. Die App sendet pro Simulationsschritt genau eine gebündelte `actions`-Anfrage für alle noch aktiven Fahrer. Die Antwort gilt für genau diesen Schritt von 1/120 Sekunde. Fehlt eine Aktion oder ist sie ungültig, bricht die App den Lauf mit einer Fehlermeldung ab.

## Strecke und Beobachtungen

Der aktuelle Build verwendet Kieselring für den gesamten Lauf. V1 überträgt Beobachtungen am Auto und die Vorausschauwinkel. Das Modul erhält keine Karte, Strecken-ID, Breite, Länge oder Sektorpositionen. Verwende dieselbe Auswertung auch für andere Strecken und leite Skalen bei Bedarf aus den Beobachtungen ab.

**Beispiel zur Einordnung:** Auf Kieselring ist die Streckenmitte rund 2.204 Einheiten lang. Die Strecke ist 54 Einheiten breit und die Outlap bis zur Zeitmesslinie umfasst 350 Einheiten. Die Abmessungen des Autos können schon bei weniger als 27 Einheiten Seitenversatz zu Kontakt führen. Diese Zahlen beschreiben das Beispiel im Mitschnitt.

| Feld | Bedeutung und Skala |
| --- | --- |
| `id` | Fahrerplatz in der laufenden Generation. |
| `x`, `y` | Fahrzeugposition in Streckeneinheiten. |
| `heading` | Fahrzeugrichtung in Radiant. Null zeigt entlang der positiven X-Achse. Positive Drehung läuft gegen den Uhrzeigersinn. |
| `speed` | Betrag der Geschwindigkeit in Streckeneinheiten pro Sekunde. Start bei 0. 120 Einheiten/s entsprechen einer Einheit pro Tick. Die Physik begrenzt die Längskomponente vor der Gripkorrektur auf 285 Einheiten/s. |
| `trackOffset` | Seitlicher Abstand zur projizierten Streckenmitte in Streckeneinheiten. Positiv links relativ zur Fahrtrichtung der Strecke. Null liegt auf der Mitte. |
| `headingError` | Streckenrichtung minus Fahrzeugrichtung am Projektionspunkt, in Radiant auf den kürzesten Winkel umgelegt. Positiv bedeutet, dass die Streckentangente links von der Fahrzeugrichtung liegt. Bei `+0.20` rad lenkt `steering: 1` zur Tangente hin. |
| `lookAheadAngle`, `farLookAheadAngle` | Richtung der vorausliegenden Streckentangente minus Richtung der aktuellen Streckentangente in Radiant, jeweils auf den kürzesten Winkel umgelegt. Die Vorschauabstände betragen `max(40, speed × 0,42)` und `max(70, speed × 0,67)` Streckeneinheiten. Positiv bedeutet, dass die Tangente links eindreht. |
| `progress` | Größter gemessener Nettofortschritt seit dem Outlap-Start in Streckeneinheiten. Start bei 0. Die App aktualisiert den Wert bei einem Fortschrittsgewinn von über einer Einheit. Der Wert enthält auch den Weg auf der Outlap. |
| `sector` | Anzahl absolvierter Sektoren in der gewerteten Runde. 0 gilt auf der Outlap und bis zum ersten Sektorende. Auf Kieselring stehen 6 Sektoren für eine vollständige Runde. Eine Zielankunft erkennst du an `results[].time`. |

## Physikregeln

- Auto-Gas beschleunigt längs der Fahrzeugrichtung. Der Motor zieht beim Anfahren am stärksten. Mit zunehmendem Tempo lässt der Antrieb nach und die Geschwindigkeit wird zusätzlich gedämpft.
- Bremsen senkt die positive Längsgeschwindigkeit um bis zu 305 Einheiten/s pro Sekunde vor der Dämpfung. Im Training hält die Bremse das stehende Auto an, ohne rückwärtszufahren.
- Der Lenkeinschlag baut sich über mehrere Ticks auf und seine Wirkung hängt vom Tempo ab. Grip baut seitliche Bewegung allmählich ab. Beim Lenken können Schlupf und Tempoverlust auftreten. Wandkontakte kosten je nach Auftreffwinkel Tempo und können das Auto von der Wand wegdrücken.

## Auswertung und reproduzierbare Eingaben

Die App beendet einen Fahrerversuch bei Zielankunft oder nach gut fünf Simulationssekunden ohne neuen Fortschrittsgewinn von mehr als einer Einheit. Spätestens nach 60 Simulationssekunden ab dem Outlap-Start endet die Generation. Früher geht es weiter, wenn alle Fahrer fertig oder ausgeschieden sind.

Ein Ergebnis enthält `id`, `sector`, `progress`, `impacts`, `splits` und bei Zielankunft `time`.

- `impacts` zählt pro Tick einen stärkeren Wandkontakt, wenn die von der Physik gemeldete Kontaktgeschwindigkeit senkrecht zur Wand über 12 Einheiten/s liegt. Erfasst wird der gesamte Versuch einschließlich Outlap. Kontakt beeinflusst das Fahrtempo. Die App beendet den Versuch deshalb nicht automatisch und verrechnet keine zusätzlichen Strafsekunden.
- `splits` enthält die kumulierten Sektorzeiten seit der ersten Startlinienüberquerung. `time` ist die vollständige Rundenzeit in Sekunden. Bei ausgeschiedenen Fahrern fehlt `time`, und bereits erreichte Sektorzeiten bleiben erhalten.

**Offizielle Wertung:** Die kleinste vollständige `time` gewinnt. Die Uhr startet bei der ersten Vorwärtsüberquerung von Start/Ziel und endet nach den Sektoren in der richtigen Reihenfolge an Start/Ziel. Die Outlap zählt zum Versuchslimit und bestimmt den Zustand bei der Einfahrt. Ihre Dauer fließt nicht in die Rundenzeit ein. Für die eigene Auswahl in `nextGeneration` kannst du unter Fahrern im Ziel nach Zeit und bei ausgeschiedenen Fahrern nach `progress` sortieren. `impacts` kann dort ein Hilfssignal sein.

Gleiche Strecke, gleiche Physikversion, gleicher Startzustand und dieselbe Aktionsfolge pro Tick reproduzieren bei derselben Build- und Laufzeitumgebung die Runde. Die App prüft vollständige Runden dafür mit den aufgezeichneten Eingaben. Um auch die Evolution zu reproduzieren, muss das Modul seine Zufallsquellen vom Seed ableiten und die gleichen Beobachtungen, Reihenfolgen und Einstellungen gleich behandeln.

## Reguläres Ende, Fehler und Timeout

- **Spiel beendet den Lauf.** Die App schließt die Streams und beendet den Prozess. V1 hat keine eigene Stoppnachricht. Das Modul soll EOF als Ende der Eingabe behandeln und Zwischendaten, die es behalten soll, bereits während des Laufs speichern.
- **Modul meldet einen Fehler.** Sende `{"type":"error","message":"Kurze Ursache"}`. Die App zeigt die Meldung an und beendet den Lauf. Ein Prozessausstieg während einer offenen Anfrage und ungültige Antworten beenden den Lauf ebenfalls.
- **Antwort läuft ins Zeitlimit.** Die App wartet für `actions` bis zu zwei Sekunden und für `start` und `nextGeneration` bis zu zehn Sekunden. Diese Grenzen beziehen sich auf Echtzeit und umfassen Senden und Empfangen.
- **Diagnose.** Für einen Offline-Test eignen sich Ausgaben an `stderr`. Die App verwirft `stderr` aktuell. Eine Fehlermeldung, die im Spiel sichtbar sein soll, gehört in die strukturierte `error`-Antwort.
- **Dateien.** Relative Pfade beziehen sich auf den Modulordner. Dieser Ordner kann schreibgeschützt sein. Für eigene Diagnosen oder Zwischenstände kannst du auf dem Mac einen Ordner unter `~/Library/Application Support/Formula Hotlap Arcade/modules/<id>/` anlegen und selbst verwalten. V1 weist keinen Speicherpfad zu. Eine neue Population startet beim nächsten Lauf frisch. Der Offline-Mitschnitt prüft den Dialog mit dem Modul anhand aufgezeichneter Nachrichten. Ein benutzerseitiger Headless-Simulator zur Bewertung neuer Aktionen gehört zurzeit nicht zum Starterpaket.

## Vollständige Nachrichtenbeispiele

Der [Mitschnitt](protocol-v1.example.jsonl) zeigt echte Nachrichten eines isolierten Verbindungstests mit vier Fahrern und festen Aktionen. Ein Fahrer gibt zwei Sekunden lang Gas, die übrigen bleiben stehen. Bei Tick 120 meldet die App für Fahrer 1 rund 85,3 Einheiten/s Tempo, −16,4 Einheiten Versatz und 61,2 Einheiten Fortschritt. Generation 1 endet ohne Zielankunft. Fahrer 1 hat dann rund 102,1 Einheiten erreicht und zwei Kontakte gehabt.

Die Datei enthält ausgewählte Ticks bis zum ersten Austausch in Generation 2. Jede Zeile enthält die Richtung und das Objekt `message`. Auf dem Draht wird nur das innere Objekt übertragen.

Das [JSON-Schema](protocol-v1.schema.json) beschreibt die Form der Nachrichten. Die Zuordnung der Fahrer-IDs, die richtige Nachrichtenreihenfolge und die Manifest-Grenzwerte prüft zusätzlich die App.
