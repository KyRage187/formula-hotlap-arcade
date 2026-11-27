# Formula Hotlap Arcade

## Feste Entscheidungen

- **0.7.1 ist die Arcade-Referenz.** Kieselring, Auto-Gas, Physik bei 250/50, beide Kameras, Zeitnahme und Ghosts bilden den spielbaren Stand. Die Fahrphysik ist für die nächsten Arbeiten eingefroren. Zahlenfelder und weitere Handling-Regler stehen zurück.
- **Bestzeiten und Ghosts überleben Updates.** Jeder neue Build muss die kompatiblen persönlichen Rekorde und Replays des Vorgängers laden. Benannte Gegner behalten ihre Identität und nachvollziehbare Herkunft. Ein neuer Max-Trainingsstand ersetzt den bisherigen Gegner erst nach gemeinsamer Auswahl.
- **Training gemeinsam starten.** Ein neuer Lauf startet erst, wenn der Nutzer die Trainingsansicht offen hat und den Start freigibt.
- **Lokal zuerst.** Hauptmenü, Ghost-Auswahl und Trainingsbereich auf dem eigenen Mac fertigstellen und gemeinsam testen. Erst danach über Weitergabe und Training durch andere entscheiden.
- **Arbeitsweise.** Der Nutzer verantwortet Produktentscheidungen und Fahrgefühl. Der Hauptagent führt Architektur, Integration und Abnahme. Bei größerer Arbeit können Gameplay, UI, Training und unabhängige QA eigene Verantwortliche bekommen.

## Als Nächstes besprechen

- **Trainingsbereich gemeinsam abnehmen.** Den ersten Lauf in 0.7.4 gemeinsam starten. Während des Laufs Fortschritt prüfen. Danach eine Generation ansehen, eine verifizierte Runde benennen, die App neu öffnen und den gespeicherten Fahrer als Ghost wählen.
- **Vorschlag für den Einstieg mit eigenen Algorithmen.** Eine kleine Python-Vorlage mit Beispiel-Fahrer und versionierter Simulator-Schnittstelle vorsehen. Der eigene Algorithmus erhält Fahrzeug- und Streckenzustand und liefert Lenkrichtung und Bremse. Dieselbe Schnittstelle soll später auch für eigene Trainingsverfahren funktionieren. Veröffentlichung und Umfang des Pakets bleiben offen.
- **Vorschlag für die Trainingsansicht.** Während eines Laufs Fortschritt und beste bestätigte Zeit zeigen. Eine Generation oder einen Versuchsblock auswählen und mehrere Kandidaten auf dem Kieselring gemeinsam abspielen. Kandidaten, die das Ziel verfehlen, bleiben mit ihrem letzten erreichten Sektor sichtbar. Neben der Bestzeit auch Versuche, Zielquote und Verbesserung pro Versuchsblock zeigen.

## Umgesetzt in 0.7.3

- **Eigene Spielansichten für Training und Einstellungen.** Hauptmenü konzentriert sich auf Fahren. Die scrollbare Fahrerliste, Modellinfos und Replays liegen im Trainingsbereich. Das Zahnrad führt zur Kamera- und Streckenlicht-Einstellung im selben Stil.
- **Ein Platz für den Trainingsrivalen.** Den Fahrer im Training wählen. Vor dem Rennen und in der Pause bleiben drei direkte Optionen sichtbar. Eigener Ghost, gewählter Rivale und Aus. Fahrer werden über eine stabile ID wiedergefunden.

## Umgesetzt in 0.7.4

- **Lokales Max-Training im Spiel.** Die Startansicht wartet auf einen ausdrücklichen Klick. Ein Lauf setzt beim verifizierten Max-Modell mit **10,781 s** an und wertet 18 Generationen mit jeweils 32 Kandidaten auf der unveränderten 250/50-Physik aus. Fortschritt und Zielquote kommen nach jeder Generation vom Trainer.
- **Generationen ansehen und Rivalen speichern.** Pro Generation sind bis zu sechs repräsentative Versuche synchron abspielbar, einschließlich eines gescheiterten Versuchs, wenn vorhanden. Verifizierte Runden lassen sich als benannte Fahrer in die lokale Liste übernehmen. Der vorhandene Max bleibt dort als eigener Fahrer erhalten.
- **Abnahme bisher.** Vorbereitung im Mac-Build geöffnet. Prozesssteuerung und Wiederöffnung der Generationen mit Testdaten geprüft. Die gemeinsame Abnahme eines neuen Trainingslaufs steht an.
- **0.7.4.1 · Formelautos im Trainingsreplay.** Das Training verwendet die Fahrzeugzeichnung aus dem Spiel und die aufgezeichnete Fahrzeugausrichtung. Farben und Nummern machen Kandidaten unterscheidbar. Gescheiterte Autos bleiben mit einer Markierung an ihrer letzten Position sichtbar. Fahrspuren sind für später festgehalten.
- **0.7.4.2 · Erster freigegebener Max-Lauf.** Ein Absturz beim Auswählen der Kandidaten für die Generationsansicht wurde behoben. Der aus Max weitertrainierte Stand erreichte **10,754777 s** gegen die persönliche **10,755776 s**. Modell und Eingaben reproduzierten dieselbe Runde separat. Der bisherige Max-Ghost bleibt bis zur Auswahl eines Nachfolgers im Spiel.

## Umgesetzt in 0.7.2

- **Hauptmenü und Pause.** Fahren startet mit Enter. Kamera und Streckenlicht sind im Zahnrad erreichbar. Eigener Ghost, Max und Aus sind im Hauptmenü und in der Pause direkt wählbar. Max hat eine Infoansicht und ein Replay. Der Trainingsbutton zeigt den geplanten Einstieg.
- **Versionsunabhängige Rundendaten.** Die kompatiblen **10,756 s** samt persönlichem Replay wurden beim ersten Start aus 0.7.1 nach `kieselring-arcade.json` übernommen. Der enthaltene Max-Ghost fährt **10,781 s**. Beide Replays und die Bestzeit wurden nach dem Neustart geprüft.

## Vorbereitung vor dem Teilen

- **Privates Entwicklungsrepo.** Swift-Quellcode, Buildskripte und eigene Quelldateien für Assets behalten wir im privaten Projekt. Die erste Testgruppe bekommt ein separat gebautes Mac-Paket. Persönliche Runden, lokale Trainingsdaten und Zugangsdaten gehören nicht in einen öffentlichen Download. Vor dem Teilen prüfen, welche Nutzungsrechte für Assets, Sounds und eine öffentliche Darstellung von Max vorliegen. [GitHub-Zugriffsverwaltung](https://docs.github.com/en/repositories/creating-and-managing-repositories/access-to-repositories)
- **Erster Git-Stand.** 0.7.4.2 ist die Basis für das private GitHub-Repo. Der Checkout enthält die zum Bauen nötigen Max-Daten. Persönliche Replays und lokale Trainingsläufe bleiben außerhalb von Git.
- **Auslieferung.** Für eine direkte Mac-Beta ein mit Developer ID signiertes und notarisiertes Paket auf einem weiteren Mac testen. Im Paket enthaltene Assets und Teile des kompilierten Codes bleiben technisch analysierbar. [Apple zur Mac-Auslieferung](https://developer.apple.com/macos/distribution/)
- **Offene Anbindung für Fahrer.** Später ein versioniertes Format für Beobachtungen, Eingaben und Replays dokumentieren. Das Spielprojekt bleibt privat. Die Auswertung spielt Eingaben mit der passenden Physik nach und bestimmt Zeit und Sektoren selbst.

## Nach der lokalen Abnahme

- **Alter Laptop als Server im Heimnetz.** Betriebssystem und Eignung für den Trainer prüfen. Ziel ist, dort einen Lauf auszuführen und Fahrer samt Replay zu speichern. Auf dem Mac sollen derselbe Lauf live sichtbar und gespeicherte Runden abrufbar sein.
- **Windows-Spielversion.** Die Mac-App nutzt AppKit und SpriteKit. Für Windows eine kompatible Fenster-, Eingabe- und Grafikschicht wählen. Die Wiederverwendung von Physik, Zeitnahme und Replay zuerst mit einem identischen Satz aufgezeichneter Eingaben auf beiden Systemen prüfen. Der Windows-Spielport ist unabhängig vom Laptop als Trainingsserver. [Swift für Windows](https://www.swift.org/install/windows/)
- **Öffentliches Training und Competition.** Erst nach dem internen Ablauf entscheiden, ob und wie andere das Spiel laden, eigene Fahrer trainieren und Runden einreichen können.

## Ideen für später

- **Sound und Effekte.** Motor und Gripverlust hörbar machen, Wandkontakt knapp und verständlich darstellen. Mit wenigen Signalen testen, ob sie beim Fahren helfen. Eigene visuelle Gestaltung für Spieler und Ghosts ausarbeiten.
- **Strecken und Autos.** Weitere Strecken erst mit klarer eigener Charakteristik. Autofarben und Skins sind ein naheliegender Einstieg. Autos mit unterschiedlichem Handling würden die Vergleichbarkeit der Zeitnahme erweitern und brauchen eine eigene Produktentscheidung.
- **Objectives und Cosmetics.** Als späteren Test eine konkrete Streckenzeit mit einer Cosmetic-Freischaltung verbinden. Eine Punktewirtschaft erst diskutieren, wenn mehrere sinnvolle Ziele und Cosmetics vorhanden sind.
