# Python-Starterpaket für Formula Hotlap

## Vorlage importieren

1. Entpacke das Starter-ZIP. Im Modulordner liegen `module.json` und `train.py` nebeneinander.
2. Wähle im Spiel **Trainieren → Trainieren → Modul hinzufügen** und öffne diesen Ordner. Die App liest beim Import den Namen und die Beschreibung aus `module.json`.
3. Stelle die Fahrerzahl und gegebenenfalls die Mutationsstärke ein. Mit **Training starten** führt die App das Modul lokal mit `python3` aus. Für die Vorlage reicht die Python-Standardbibliothek.

Das ZIP hat eine eigene Modul-ID und lässt sich direkt importieren. Gib einer bearbeiteten Kopie eine neue `id` in `module.json`, wenn du beide Varianten im Spiel behalten möchtest. Eine Kopie der im App-Paket enthaltenen Vorlage benötigt ebenfalls eine eigene ID.

Die Vorlage lenkt bei einer bestimmten Winkelabweichung und bremst abhängig von der vorausliegenden Kurve. Jede Population startet frisch. Anhand der Generationsauswertung behält die Vorlage gute Fahrer bei und variiert deren Lenk- und Bremsparameter. Die Lenkschwelle wird im Modul verwaltet.

## Eigenes Modul entwickeln

Die [eigenständige Protokollbeschreibung](PROTOCOL.md) enthält alles, was du zur Implementierung eines eigenen Moduls brauchst. Wenn du die Vorlage umbauen lässt, gib auch [module.json](module.json) und [train.py](train.py) mit.

### Auftrag für eine KI

> Erstelle einen importierbaren Ordner mit `module.json` und `train.py`. Nutze das Protokoll v1 und starte jeden Lauf mit einer frischen Population. Entwickle einen Fahrer, der allein aus Beobachtungen und Ergebnissen lernt. Spieleigene Streckenmaße aus dem Beispiel gehören nicht in den Algorithmus. Vorrang hat eine vollständige Runde, danach die Verbesserung ihrer Zeit. Wähle das Lernverfahren selbst.

Prüfe vor dem Import die drei Antworten `ready`, `actions` und `ack`, die Abdeckung aller beobachteten IDs und den Übergang zu Generation 2 bei einer Auswertung ohne Zielankunft. Das Schema beschreibt die Nachrichtenform. Der Test im Spiel zeigt, ob die Fahrstrategie mit echter Rückmeldung lernt.

Spiel den [Beispielmitschnitt](protocol-v1.example.jsonl) im Modulordner offline ab. Der Befehl extrahiert die Anfragen der App, übergibt sie an dein Skript und speichert dessen Fehlerausgabe separat. Die Antworten dürfen je nach Algorithmus andere Fahraktionen enthalten.

```sh
python3 -c 'import json, sys; print("\n".join(json.dumps(row["message"]) for row in map(json.loads, sys.stdin) if row["direction"] == "app → module"))' \
  < protocol-v1.example.jsonl | python3 -u train.py 2> module-stderr.log
```

Importierte Skripte laufen beim Trainingsstart mit den Berechtigungen deines Benutzerkontos. Starte Module aus Quellen, deren Code du geprüft hast.
