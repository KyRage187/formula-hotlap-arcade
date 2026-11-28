# Formula Hotlap auf Windows installieren

## Testbuild 0.7.4.19 für Windows 11 x64

1. Auf dem Windows-PC bei GitHub mit einem Konto anmelden, das Zugriff auf dieses private Repo hat.
2. [Windows-Test-ZIP direkt herunterladen](https://github.com/KyRage187/formula-hotlap-arcade/actions/runs/46147761452/artifacts/15264517414). Falls der Direktdownload nicht startet, den [Buildlauf](https://github.com/KyRage187/formula-hotlap-arcade/actions/runs/46147761452) öffnen und unter **Artifacts** auf **formula-hotlap-windows-test-x64** klicken.
3. Im Explorer das ZIP rechtsklicken, **Alle extrahieren…** wählen und einen neuen lokalen Ordner auswählen.
4. Im entpackten Ordner **Formula Hotlap.exe** öffnen. Der Ordner `core` und die übrigen Laufzeitdateien bleiben neben der EXE. Das Paket enthält die erforderlichen Swift- und .NET-Laufzeitdateien.

**Stand auf dem HP:** Der Start dieses unsignierten Builds wurde dort durch Windows Application Control blockiert. Bei dieser Meldung ist der Installationstest bis zum Startversuch abgeschlossen. Für den Spieltest ist ein vertrauenswürdig signierter Build erforderlich. [Microsoft zur Windows-Signierung](https://learn.microsoft.com/en-us/windows/apps/develop/smart-app-control/code-signing-for-smart-app-control)

## Spiel und Katalog prüfen

- **Fahren** startet die Outlap. **A/D** lenkt, **S** bremst und **C** wechselt die Kamera.
- Unter **Geteilte Fahrer → Aktualisieren** den gemeinsamen Katalog laden. Wenn ein Fahrer vorhanden ist, **Replay ansehen** oder **Als Ghost fahren** wählen.
- Für den Test in Gegenrichtung auf dem HP unter **Trainieren** einen Lauf bewusst starten. Nach einer bestätigten Runde den Fahrer benennen und **Freigeben** drücken. Am Mac **Geteilte Fahrer → Aktualisieren** wählen und den Fahrer öffnen.

## Auftrag für einen Assistenten auf Windows

> Installiere den Windows-Testbuild von Formula Hotlap auf diesem PC. Lade das fertige ZIP über den Link oben, entpacke es vollständig in einen neuen Ordner und starte Formula Hotlap.exe. Falls GitHub eine Anmeldung verlangt, bitte mich, sie direkt im Browser vorzunehmen. Wenn Windows den Start blockiert, melde die genaue Meldung und belasse die Windows-Sicherheitseinstellungen. Einen Trainingslauf starte ich selbst.
