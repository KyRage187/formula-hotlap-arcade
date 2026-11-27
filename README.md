# Formula Hotlap Arcade

Privates Entwicklungsrepo für das Top-down-Zeitfahren auf Kieselring. Stand 0.7.4.2 mit Auto-Gas, zwei Kameras, persönlichen Ghosts und lokalem Fahrertraining.

## Build und Start

Benötigt einen Mac mit Apple Silicon, macOS 13 oder neuer und die Xcode Command Line Tools mit Swift. Der lokale Build verwendet eine Ad-hoc-Signatur.

```sh
./build.sh
open "outputs/Formula Hotlap Arcade 0.7.4.2.app"
```

Das Buildskript akzeptiert optional einen abweichenden Zielpfad. Persönliche Bestzeiten, Replays und lokale Trainingsdaten werden von der App im Benutzerprofil gespeichert. Die mitgelieferten Max-Daten unter `Resources/` gehören zum Build.

## Tasten

| Taste | Funktion |
| --- | --- |
| Enter | Outlap aus dem Hauptmenü starten |
| A / D | Lenken |
| S | Bremsen |
| C | Kamera wechseln |
| R | Aktuellen Versuch neu starten |
| Esc | Pause öffnen oder fortsetzen |

## Prüfen

```sh
mkdir -p .build/modules
swiftc -O -warnings-as-errors -module-cache-path .build/modules \
  Sources/Driving.swift Sources/LapTrace.swift Sources/SlideSetups.swift \
  Sources/TrailCurve.swift Tests/DrivingTests.swift -o .build/DrivingTests
.build/DrivingTests
```

Eine gespeicherte Trainingsrunde mit ihren Eingaben erneut simulieren:

```sh
"outputs/Formula Hotlap Arcade 0.7.4.2.app/Contents/MacOS/MaxTrainer" \
  --verify-replay /pfad/zur/gespeicherten-runde.json
```

[Roadmap](ROADMAP.md) · [Trainingswerkzeuge](Tools/README.md)
