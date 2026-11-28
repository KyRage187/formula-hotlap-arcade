FORMULA HOTLAP ARCADE | HEIMSERVER-TEST FÜR WINDOWS 11

Ziel
----
Der Katalogserver kann unter Windows betrieben werden. Spieler trainieren auf
ihren Geräten und klicken im Spiel auf Freigeben. Der Server prüft und
speichert die Runde. Andere Spielkopien laden die gemeinsame Liste
automatisch über eine feste HTTPS-Adresse. Der Spielerablauf kommt
ohne Konten, Gruppencode und Einladungslink aus.

Dieses Paket testet den Rundenprüfer und den Server auf dem Laptop.
Für diesen Test lauscht der Server nur an 127.0.0.1. Das Paket richtet
weder einen Internetzugang noch Einstellungen am Router ein.

Unter Windows
----------------
1. Das ZIP vollständig entpacken, etwa unter Dokumente.
2. Python 3.9 oder neuer installieren, falls es noch fehlt.
   https://www.python.org/downloads/windows/
3. START-WINDOWS.cmd doppelklicken. Das GitHub-Artefakt enthält
   MaxTrainer.exe und seine DLLs im Ordner build. Der Test verifiziert
   damit die Referenzrunde und prüft Upload, Liste und Abruf
   mit einem temporären lokalen Katalog.
4. test-result.txt an den Projektchat zurückgeben. Das hilft auch,
   wenn der Build oder die Referenzrunde auf Windows fehlschlägt.

Das Quellpaket für Entwicklung kann MaxTrainer.exe alternativ lokal
bauen. Dafür braucht der Build-Rechner die Swift-Toolchain und das
Microsoft C++-Werkzeug samt SDK. https://www.swift.org/install/windows/

Falls Windows den Werkzeuge-Build mit Smart App Control abweist, gibt
es für den Heimserver ein eigenes Linux-Paket für Ubuntu 24.04 unter
WSL. Beide Pakete prüfen dieselbe Referenzrunde mit demselben Swift-Code.
Windows-Spieler brauchen dieses Serverpaket für das Fahren und
das Abrufen von Ghosts nicht.

Erwartete Ausgabe
-----------------
Die Zeit und Eingabezahl stammen aus test-data/reference-lap.json.
PASS server: POST, catalog, canonical replay, and rejection of changed time and pose.
PASS Windows handoff.

Die CI-Referenz wurde aus dem bereits mitgelieferten Max-Checkpoint
erzeugt. Sie verwendet keine persönlichen Bestzeiten oder Trainingsläufe.
Zwischen Plattformen erlaubt der Prüfer 10 ns in Zeiten, 0,000001
Streckeneinheiten in Positionen und 0,00000001 rad im Winkel. Anzahl
und Kontakte der Datenpunkte müssen übereinstimmen. Veröffentlicht wird
die vom Server selbst nachgefahrene Runde.

Optional nach bestandenem Test
-----------------------------
In einem Terminal im entpackten Ordner ausführen:

  py -3 windows-check.py --prebuilt --serve

Der Server läuft im Vordergrund auf http://127.0.0.1:8765. Der dauerhafte
lokale Katalog liegt in shared-drivers. Strg+C beendet den Server.
Falls nur python.exe vorhanden ist, geht auch python windows-check.py --serve.

Für die spätere Abnahme verbinden sich zwei Geräte aus fremden Netzen
mit dem Heimserver. Nach dem Windows-Test richten wir dafür die feste
HTTPS-Adresse und die automatische gemeinsame Liste ein.
