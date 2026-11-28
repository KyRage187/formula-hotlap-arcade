# Formula Hotlapt

Fahre auf Zeit, trainiere eigene Fahrer und teile ihre Runden als Ghosts.

## Spielen und trainieren

[Windows-Testbuild herunterladen und installieren](INSTALL-WINDOWS.md)

Der Windows-Testbuild enthält Spiel und Laufzeitdateien in einem ZIP. Der eingebaute Trainer ist dabei. Die Einbindung eigener Python-Module ist im Mac-Build verfügbar und für Windows noch offen.

Dieses Repo ist privat. Für die Testgruppe ist eine getrennte Download-Seite mit den fertigen Paketen vorgesehen.

## Entwicklung auf dem Mac

Benötigt einen Mac mit Apple Silicon, macOS 13 oder neuer und die Xcode Command Line Tools mit Swift. Der lokale Build verwendet eine Ad-hoc-Signatur.

```sh
./build.sh "outputs/Formula Hotlapt.app"
open "outputs/Formula Hotlapt.app"
```

Neben der App entsteht das Python-Starterpaket. Persönliche Bestzeiten, Replays und lokale Trainingsdaten liegen im Benutzerprofil.

## Tasten

| Taste | Funktion |
| --- | --- |
| Enter | Outlap aus dem Hauptmenü starten |
| A / D | Lenken |
| S | Bremsen |
| C | Kamera wechseln |
| R | Aktuellen Versuch neu starten |
| Esc | Pause öffnen oder fortsetzen |

## Lokales Training

Öffne **Trainieren → Trainieren**, wähle den Algorithmus und lege die Fahrerzahl fest. Module mit Mutationsstärke zeigen dafür einen zusätzlichen Regler. **Moduldateien öffnen** zeigt die mitgelieferte Vorlage und Protokolldoku im Finder. Kopiere den Ordner für eigene Änderungen. Über **Modul hinzufügen** kannst du das entpackte Starter-ZIP oder ein eigenes Python-Modul einbinden. [Starter-Anleitung](Resources/PythonTrainingExample/README.md) · [Spezifikation für eigene Module](Resources/PythonTrainingExample/PROTOCOL.md)

## Prüfen

```sh
mkdir -p .build/modules
swiftc -O -warnings-as-errors -module-cache-path .build/modules \
  Sources/Driving.swift Sources/LapTrace.swift Sources/SlideSetups.swift \
  Sources/TrailCurve.swift Tests/DrivingTests.swift -o .build/DrivingTests
.build/DrivingTests
```

Das Live-Training mit Testmodulen prüfen:

```sh
swiftc -O -warnings-as-errors -module-cache-path .build/modules \
  Sources/{Driving,LapTrace,TrainingModule,TrainingReplay,TrainingRunner,TrainingSession,SharedDrivers,PythonTrainingModule,EvolutionTrainingAlgorithm,LocalDriverLibrary}.swift \
  Tools/MaxPolicy.swift Tests/LiveTrainingTests.swift -o .build/LiveTrainingTests
.build/LiveTrainingTests
```

[Unabhängigen CMA-ES-Adapter mit Testdaten prüfen](Tools/PythonModuleQA/README.md).

Eine gespeicherte Trainingsrunde mit ihren Eingaben erneut simulieren:

```sh
"outputs/Formula Hotlapt.app/Contents/MacOS/MaxTrainer" \
  --verify-replay /pfad/zur/gespeicherten-runde.json
```

[Roadmap](ROADMAP.md) · [Trainingswerkzeuge](Tools/README.md)
