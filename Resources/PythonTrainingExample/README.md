# Python-Starterpaket für Formula Hotlap

## Vorlage importieren

1. Entpacke das Starter-ZIP. Im Modulordner liegen `module.json` und `train.py` nebeneinander.
2. Wähle im Spiel **Trainieren → Trainieren → Modul hinzufügen** und öffne diesen Ordner. Die App liest beim Import den Namen und die Beschreibung aus `module.json`.
3. Stelle die Fahrerzahl und gegebenenfalls die Mutationsstärke ein. Mit **Training starten** führt die App das Modul lokal mit `python3` aus. Für die Vorlage reicht die Python-Standardbibliothek.

Das ZIP hat eine eigene Modul-ID und lässt sich direkt importieren. Gib einer bearbeiteten Kopie eine neue `id` in `module.json`, wenn du beide Varianten im Spiel behalten möchtest. Eine Kopie der im App-Paket enthaltenen Vorlage benötigt ebenfalls eine eigene ID.

Die Vorlage lenkt bei einer bestimmten Winkelabweichung und bremst abhängig von der vorausliegenden Kurve. Jede Population startet frisch. Anhand der Generationsauswertung behält die Vorlage gute Fahrer bei und variiert deren Lenk- und Bremsparameter. Die Lenkschwelle wird im Modul verwaltet.

## Eigenes Modul entwickeln

Die [eigenständige Protokollbeschreibung](PROTOCOL.md) enthält alles, was du zur Implementierung eines eigenen Moduls brauchst. Wenn du die Vorlage umbauen lässt, gib auch [module.json](module.json) und [train.py](train.py) mit.

