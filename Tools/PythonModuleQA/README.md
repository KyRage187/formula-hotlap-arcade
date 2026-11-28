# Unabhängiger Importtest mit CMA-ES

Dieses lokale Prüfmodul benutzt das veröffentlichte CMA-ES aus pycma r4.4.4. Das Programm erzeugt frisch initialisierte Fahrer aus dem Seed. Runden im Ziel werden nach Zeit bewertet, gefolgt von ausgeschiedenen Fahrern nach ihrem Fortschritt. Die Mutationsstärke setzt die anfängliche Streuung der Suchverteilung. CMA-ES passt die Streuung danach mit jeder Auswertung an.

Der Adapter braucht die originale Einzeldatei `purecma.py` von Nikolaus Hansen. Die Datei ist laut ihrem Quelltext gemeinfrei und läuft mit der Python-Standardbibliothek. Sie liegt außerhalb des Spiel-Bundles. [Upstream-Quelle](https://github.com/CMA-ES/pycma/blob/r4.4.4/cma/more_algorithms/purecma.py)

Ab dem Projektordner herunterladen, mit fest vorgegebenen Protokolldaten testen und einen Modulordner für den Import erstellen. Der Prüfer vergleicht die SHA-256-Prüfsumme vor dem Start.

```sh
curl --fail --location \
  'https://raw.githubusercontent.com/CMA-ES/pycma/r4.4.4/cma/more_algorithms/purecma.py' \
  --output /tmp/hotlap-purecma-r4.4.4.py
python3 Tools/PythonModuleQA/check.py /tmp/hotlap-purecma-r4.4.4.py \
  --export /tmp/hotlap-python-purecma
```

Der Test schickt bei gleichem Seed zweimal dieselben und einmal umgekehrte Fortschrittsergebnisse für 20 Fahrer. Die identischen Fälle müssen identische Fahraktionen ergeben. Bei umgekehrten Ergebnissen müssen sich die Entscheidungen in Generation 2 ändern. Ein weiterer Durchgang liefert eine Zielzeit. Alle Nachrichten stammen aus Testdaten, die App wird dabei nicht gestartet.

Für den gemeinsamen Test in der App unter **Trainieren → Modul hinzufügen** den exportierten Ordner wählen. In der Modulauswahl erscheint **Python · CMA-ES**.

## Experimenteller Kurvenregler

Ergänze beim gleichen Prüf- und Exportbefehl `--cornering` und wähle einen neuen Zielordner. Im Spiel erscheint **Python · CMA-ES Kurvenregler**. Fünf zusätzliche Gewichte erlauben eine tempoabhängige Lenkkorrektur, separates Bremsen am Kurveneingang, früheres Freigeben der Bremse am Ausgang und eine eigene Tempokorrektur auf Geraden. Die Eingänge sind dieselben Beobachtungen wie beim Basismodul.

Für einen Vergleich erhalten beide Module gleich viele Fahrer, dieselbe anfängliche Mutationsstärke und dieselbe Anzahl vollständiger Generationen. Ergebnisgrößen sind beste bestätigte Runde und Zielquote. Das Beispiel startet je Lauf mit neuen Gewichten.
