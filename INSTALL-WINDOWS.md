# Formula Hotlapt auf Windows installieren

## Ein ZIP für Windows 11 x64

Der aktuelle interne Testbuild ist **0.7.4.19**. Spieler benötigen für das Paket weder Git noch Swift, Visual Studio, .NET oder Python als separate Installation.

1. Auf dem Windows-PC bei GitHub mit einem Konto anmelden, das Zugriff auf dieses private Repo hat.
2. [Windows-Test-ZIP direkt herunterladen](https://github.com/KyRage187/formula-hotlap-arcade/releases/download/windows-test-0.7.4.19/Formula-Hotlapt-Windows-x64.zip). Den Download findest du auch beim [internen Testrelease](https://github.com/KyRage187/formula-hotlap-arcade/releases/tag/windows-test-0.7.4.19).
3. Im Explorer das ZIP rechtsklicken, **Alle extrahieren…** wählen und einen neuen lokalen Ordner auswählen.
4. Im entpackten Ordner **Formula Hotlap.exe** öffnen. Der Ordner `core` und die übrigen Laufzeitdateien bleiben neben der EXE. Das Paket enthält die erforderlichen Swift- und .NET-Laufzeitdateien.

**Stand auf dem HP:** Der Start dieses unsignierten Builds wurde dort durch Windows Application Control blockiert. Bei dieser Meldung ist der Installationstest bis zum Startversuch abgeschlossen. Für den Spieltest ist ein vertrauenswürdig signierter Build erforderlich. [Microsoft zur Windows-Signierung](https://learn.microsoft.com/en-us/windows/apps/develop/smart-app-control/code-signing-for-smart-app-control)

## Für die Testgruppe

Nach Signierung und Abnahme bekommt die Testgruppe einen eigenen Download-Link mit ZIP und dieser Anleitung. Das private Entwicklungsrepo bleibt beim Team. Das ZIP enthält die kompilierte Anwendung, ihre Laufzeitdateien und die Inhalte, die das Spiel beim Start braucht. Spielquellcode, Entwicklungswerkzeuge und persönliche Trainingsdaten bleiben im Entwicklungsbereich. Die eingebauten Trainingsfunktionen sind Teil des Spiels. Eigene Python-Module brauchen unter Windows noch eine Anbindung.

## Spiel und Katalog prüfen

- **Fahren** startet die Outlap. **A/D** lenkt, **S** bremst und **C** wechselt die Kamera.
- Unter **Geteilte Fahrer → Aktualisieren** den gemeinsamen Katalog laden. Wenn ein Fahrer vorhanden ist, **Replay ansehen** oder **Als Ghost fahren** wählen.
- Für den Test in Gegenrichtung auf dem HP unter **Trainieren** einen Lauf bewusst starten. Nach einer bestätigten Runde den Fahrer benennen und **Freigeben** drücken. Am Mac **Geteilte Fahrer → Aktualisieren** wählen und den Fahrer öffnen.

## Auftrag für einen Assistenten auf Windows

> Installiere den Windows-Testbuild von Formula Hotlapt auf diesem PC. Lade das fertige ZIP über den Link oben, entpacke es vollständig in einen neuen Ordner und starte Formula Hotlap.exe. Falls GitHub eine Anmeldung verlangt, bitte mich, sie direkt im Browser vorzunehmen. Wenn Windows den Start blockiert, melde die genaue Meldung und belasse die Windows-Sicherheitseinstellungen. Einen Trainingslauf starte ich selbst.
