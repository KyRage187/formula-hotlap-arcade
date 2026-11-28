# Formula Hotlapt

## Feste Entscheidungen

- **0.7.1 ist die Arcade-Referenz.** Kieselring, Auto-Gas, Physik bei 250/50, beide Kameras, Zeitnahme und Ghosts bilden den spielbaren Stand. Die Fahrphysik ist für die nächsten Arbeiten eingefroren. Zahlenfelder und weitere Handling-Regler stehen zurück.
- **Bestzeiten und Ghosts überleben Updates.** Jeder neue Build muss die kompatiblen persönlichen Rekorde und Replays des Vorgängers laden. Lokal gespeicherte, benannte Gegner behalten ihre Identität und nachvollziehbare Herkunft.
- **Jeder Trainingslauf beginnt bei null.** Generation 1 startet mit frisch initialisierten Fahrern ohne Lehrfahrer oder trainierte Vorlage. Spätere Generationen lernen innerhalb dieses Laufs aus den bisherigen Versuchen. Max war ein Testfahrer und bekommt in künftigen Builds keine Sonderrolle als Startmodell, Referenz oder Standardgegner.
- **Hauptmenü ohne Ghost-Leiste.** Die Anzeige und Auswahl der Ghosts entfallen im Hauptmenü.
- **Menüaufteilung und Fahrerliste.** Fahren und Trainieren bekommen gleich breite Bereiche. Fahren steht unter der Streckenvorschau. In der Trainingsbibliothek steht Trainieren oberhalb der gespeicherten Fahrer. Die persönliche Bestzeit erscheint nicht in der Fahrerbibliothek oder im Fahrerprofil. Gespeicherte Fahrer lassen sich lokal in den Papierkorb verschieben. Das Setup zeigt Fahrerzahl und Mutationsstärke als Regler mit Zahlenfeldern.
- **Training gemeinsam starten.** Ein neuer Lauf startet erst, wenn der Nutzer die Trainingsansicht offen hat und den Start freigibt.
- **Austauschbare Trainingsmodule.** Die App zeigt Modulbeschreibung, Fahrerzahl und bei unterstützten Modulen Mutationsstärke. Lenkschwelle und weitere Werte verwaltet das Modul. Bestehende v1-Manifeste liefern die Standardwerte dieser zusätzlichen Parameter. Swift und Python nutzen dieselbe Schnittstelle für Beobachtungen, Fahraktionen und Generationswechsel. Swift besitzt Streckenphysik, Zeitnahme, Aufzeichnung und Replay-Prüfung. Eigene Python-Module werden lokal importiert und laufen erst beim freigegebenen Start.
- **Trainingsablauf im Spiel.** Vor dem Start sind Algorithmus, passende Einstellungen und die Anzahl der Fahrer sichtbar. Beim Start sieht man alle Fahrer der ersten Generation ab der Outlap. Nach dem Abschluss startet die nächste Generation sichtbar neu. In der rechten Liste steht jeder Fahrer der gewählten Generation. Ein Klick zeigt nur dessen Aufzeichnung. Die Fahrerliste und die Auswahl früherer Generationen dürfen die Ansicht beim Nachladen nicht verschieben.
- **Lokal zuerst.** Hauptmenü, Ghost-Auswahl und Trainingsbereich auf dem eigenen Mac fertigstellen und gemeinsam testen. Erst danach über Weitergabe und Training durch andere entscheiden.
- **Fahrerfreigabe über das Internet.** Das Spiel sendet einen trainierten Fahrer beim Freigeben an den Heimserver. Der Server prüft und speichert die Runde. Alle Spielkopien nutzen dieselbe feste HTTPS-Adresse und laden bestätigte Fahrer über **Aktualisieren** in die gemeinsame Fahrerliste, auch aus fremden Netzen. Der Ablauf kommt ohne Konto, Anmeldung, Gruppencode, Einladungslink und manuelle Serverkonfiguration im Spiel aus.
- **Arbeitsweise.** Der Nutzer verantwortet Produktentscheidungen und Fahrgefühl. Der Hauptagent führt Architektur, Integration und Abnahme. Bei größerer Arbeit können Gameplay, UI, Training und unabhängige QA eigene Verantwortliche bekommen.
- **Verteilung an Spieler.** Ein separater Spielerlink führt zur Anleitung und zu einem fertigen ZIP je Plattform. Für Windows enthält das ZIP die Anwendung samt Laufzeitdateien. Das Quellrepo bleibt privat. Die Windows-Freigabe folgt auf die Signierung und den Spieltest am HP. Für eigene Python-Module unter Windows steht die Anbindung noch aus.

## Reihenfolge der Arbeitspakete

- **1 · Python-Starterpaket und Import.** Vollständiges ZIP und eigenständiges v1-Protokoll. CMA-ES und die Vorlage wurden vom Nutzer im Spiel ausprobiert und zeigen unterschiedliche Fahrweisen. Dokumentation beschreibt die Spielregeln ohne vorausgesetztes Streckenwissen. Die genaue gemeinsame Prüfung des Wechsels von Generation 1 zu 2 mit 20 Fahrern steht aus.
- **2 · Live-Steuerung.** Die gemeinsame Abnahme findet in 0.7.4.12 statt. Danach vergleichen wir den Fortschritt und die Rundenzeiten der Module über mehrere Generationen. Aufbewahrung kompletter Läufe wird separat entschieden.
- **3 · Windows-Kernprobe.** Sobald der HP oder eine Windows-VM verfügbar ist, eine identische Eingabespur auf beiden Plattformen prüfen.
- **Pre-Launch für die erste Testgruppe.** Benötigt einen spielbaren Windows-Build mit Fahren und Trainieren, einen reproduzierbaren Stand im privaten GitHub-Repo und geteilte Fahrer über den HP-Heimserver aus fremden Netzen. Die Windows-Kernprobe auf dem HP ist der erste Schritt. Neue Strecken folgen als eigenes Paket.
- **4 · Streckenarchitektur und nächste Strecke.** Dieselbe Modul-Schnittstelle auf einem zweiten Testlayout prüfen. Runden, Ghosts und Replays der jeweiligen Strecke zuordnen. Danach eine neue spielbare Strecke bauen.
- **5 · Windows-Spielclient.** Fahren und Trainieren im Windows-Build separat abnehmen.

## Umgesetzt in 0.7.3

- **Eigene Spielansichten für Training und Einstellungen.** Hauptmenü konzentriert sich auf Fahren. Die scrollbare Fahrerliste, Modellinfos und Replays liegen im Trainingsbereich. Das Zahnrad führt zur Kamera- und Streckenlicht-Einstellung im selben Stil.
- **Ein Platz für den Trainingsrivalen.** Den Fahrer im Training wählen. Vor dem Rennen und in der Pause bleiben drei direkte Optionen sichtbar. Eigener Ghost, gewählter Rivale und Aus. Fahrer werden über eine stabile ID wiedergefunden.

## Umgesetzt in 0.7.4

- **Lokales Max-Training im Spiel.** Die Startansicht wartet auf einen ausdrücklichen Klick. Ein Lauf setzt beim verifizierten Max-Modell mit **10,781 s** an und wertet 18 Generationen mit jeweils 32 Kandidaten auf der unveränderten 250/50-Physik aus. Fortschritt und Zielquote kommen nach jeder Generation vom Trainer.
- **Generationen ansehen und Rivalen speichern.** Pro Generation sind bis zu sechs repräsentative Versuche synchron abspielbar, einschließlich eines gescheiterten Versuchs, wenn vorhanden. Verifizierte Runden lassen sich als benannte Fahrer in die lokale Liste übernehmen. Der vorhandene Max bleibt dort als eigener Fahrer erhalten.
- **Abnahme bisher.** Vorbereitung im Mac-Build geöffnet. Prozesssteuerung und Wiederöffnung der Generationen mit Testdaten geprüft. Die gemeinsame Abnahme eines neuen Trainingslaufs steht an.
- **0.7.4.1 · Formelautos im Trainingsreplay.** Das Training verwendet die Fahrzeugzeichnung aus dem Spiel und die aufgezeichnete Fahrzeugausrichtung. Farben und Nummern machen Kandidaten unterscheidbar. Gescheiterte Autos bleiben mit einer Markierung an ihrer letzten Position sichtbar. Fahrspuren sind für später festgehalten.
- **0.7.4.2 · Erster freigegebener Max-Lauf.** Ein Absturz beim Auswählen der Kandidaten für die Generationsansicht wurde behoben. Der aus Max weitertrainierte Stand erreichte **10,754777 s** gegen die persönliche **10,755776 s**. Modell und Eingaben reproduzierten dieselbe Runde separat. Der bisherige Max-Ghost bleibt bis zur Auswahl eines Nachfolgers im Spiel.
- **0.7.4.3 · Trainingsserver im lokalen Test.** Die Trainingsansicht kann fertig ausgewertete Generationen eines bereitgestellten Laufs laden, als Autos abspielen und nach einem Verbindungsabbruch weiter laden. Der erste Test verwendet vorhandene Aufnahmen. Der gemeinsame Serverlauf und der Umzug auf den Laptop folgen nach der Abnahme.
- **0.7.4.4 · Fahrer für Freunde freigeben.** Gespeicherte Fahrer mit aufgezeichneten Eingaben lassen sich aus der Fahrerliste freigeben. Der Server simuliert die Runde erneut. Die gemeinsame Liste bietet Replay und direkten Start als Ghost-Rivale.
- **0.7.4.6 · Menütest für Training.** Das Hauptmenü zeigt keine Ghost-Leiste mehr. Der Build liefert Max weder als Rivalen noch als Startmodell mit. Das Setup zeigt Evolutionsstrategie, Fahrerzahl und Mutationsstärke. Gespeicherte Trainingsreplays bleiben über „Letzten Lauf ansehen“ erreichbar. Der neue Trainingsstart wird mit dem sichtbaren Ablauf ab Generation 1 freigegeben.
- **0.7.4.7 · Menüs und Fahrer verwalten.** Gleich breite Einstiege, große Eingaben im Setup, lokales Löschen in der Fahrerbibliothek und keine manuelle Verbindungskonfiguration in „Geteilte Fahrer“. Die Trainingsaufzeichnungen bleiben auf dem Datenträger. Historische Generationen kommen mit der neuen Live-Oberfläche zurück.
- **0.7.4.8 · Kopfzeile im Trainingsbereich.** Fahrerbibliothek und Fahrerprofil zeigen die Daten des Trainings. Die persönliche Bestzeit bleibt im Hauptmenü abrufbar.

- **0.7.4.9 · Modulares Live-Training.** Eingebaute Evolutionsstrategie und Python-Beispiel mit dynamischen Einstellungen und getrennt gespeicherten Setups. Der Trainingsmonitor zeigt das Feld ab der Outlap und wechselt sichtbar zur nächsten Generation. Aufzeichnungen lassen sich pro Fahrer abspielen. Der Lauf geht bis „Beenden“.
- **0.7.4.10 · Python-Starterpaket.** Importierbares ZIP mit Vorlage und v1-Spezifikation. Im Setup gibt es Fahrerzahl und, bei passenden Modulen, Mutationsstärke. Die gemeinsame Abnahme des externen Moduls steht an.
- **0.7.4.11 · Direkter Zugang zur Vorlage.** „Moduldateien öffnen“ zeigt den ausgelieferten Starterordner im Finder. Der Ordner enthält Vorlage, Anleitung und Protokoll und ist auch ohne Repository-Zugang verfügbar.
- **0.7.4.12 · Live-Steuerung.** Einzelfahrer, Simulationszeit und Generationsrückblick sind im Monitor sichtbar. Zurück pausiert und öffnet das nächste Setup. Vorzeitig beendete Generationen geben ihre Ergebnisse an das Modul weiter. Der Monitor bietet Tempo 1×, 2× und 4× sowie eine optionale Stoppgrenze. Frühere Läufe öffnen sich in einer Spielliste.
- **0.7.4.13 · Statistik zur Auswahl.** Im Replay zeigt der Rückblick links die gewählte Generation. Bei Live folgt er der zuletzt abgeschlossenen Generation.
- **0.7.4.14 · Rangfolge im Replay.** Abgeschlossene Generationen zeigen zuerst Fahrer nach Rundenzeit und danach ausgeschiedene Fahrer nach Fortschritt.
- **0.7.4.15 · Laufbestzeit.** Der Monitor zeigt die schnellste Runde des gesamten Trainingslaufs mit ihrer Generation. Der rote Live-Button ist auch aus dem Replay leicht zu finden.
- **0.7.4.16 · Archivnavigation.** Zurück aus einem Archiv-Replay führt in „Frühere Läufe“. Der aktuelle Lauf der Spielsitzung bleibt separat erreichbar.
- **0.7.4.17 · Laufparameter und Pause.** Der Monitor zeigt die beim Start gespeicherte Fahrerzahl und Mutationsstärke auch bei älteren Läufen mit Laufdatei. Die Haarnadel bleibt ein Entwicklungswerkzeug mit separatem Startargument.
- **0.7.4.18 · Eingabefokus.** Ein Klick außerhalb eines Textfelds im Trainingsfenster beendet die Eingabe und erreicht weiterhin das angeklickte Bedienelement.

## Umgesetzt in 0.7.2

- **Hauptmenü und Pause.** Fahren startet mit Enter. Kamera und Streckenlicht sind im Zahnrad erreichbar. Eigener Ghost, Max und Aus sind im Hauptmenü und in der Pause direkt wählbar. Max hat eine Infoansicht und ein Replay. Der Trainingsbutton zeigt den geplanten Einstieg.
- **Versionsunabhängige Rundendaten.** Die kompatiblen **10,756 s** samt persönlichem Replay wurden beim ersten Start aus 0.7.1 nach `kieselring-arcade.json` übernommen. Der enthaltene Max-Ghost fährt **10,781 s**. Beide Replays und die Bestzeit wurden nach dem Neustart geprüft.

## Vorbereitung vor dem Teilen

- **Privates Entwicklungsrepo.** Swift-Quellcode, Buildskripte und eigene Quelldateien für Assets behalten wir im privaten Projekt. Die erste Testgruppe bekommt ein separat gebautes Mac-Paket. Persönliche Runden, lokale Trainingsdaten und Zugangsdaten gehören nicht in einen öffentlichen Download. Vor dem Teilen prüfen, welche Nutzungsrechte für Assets, Sounds und eine öffentliche Darstellung von Max vorliegen. [GitHub-Zugriffsverwaltung](https://docs.github.com/en/repositories/creating-and-managing-repositories/access-to-repositories)
- **Erster Git-Stand.** 0.7.4.2 ist die Basis für das private GitHub-Repo. Der Checkout enthält die zum Bauen nötigen Max-Daten. Persönliche Replays und lokale Trainingsläufe bleiben außerhalb von Git.
- **Auslieferung.** Für eine direkte Mac-Beta ein mit Developer ID signiertes und notarisiertes Paket auf einem weiteren Mac testen. Im Paket enthaltene Assets und Teile des kompilierten Codes bleiben technisch analysierbar. [Apple zur Mac-Auslieferung](https://developer.apple.com/macos/distribution/)
- **Windows-Testgruppe.** Ziel ist ein fertiger Download, den Tester entpacken und starten können. Das Entwicklungsrepo dokumentiert den Build. Die Windows-Abnahme prüft den Download auf einem Rechner ohne Swift-Compiler und Visual Studio.
- **Offene Anbindung für Fahrer.** Für eine spätere Veröffentlichung die lokale Python-Schnittstelle und das Replay-Format als separates Paket prüfen. Das Spielprojekt bleibt privat. Die Auswertung spielt Eingaben mit der passenden Physik nach und bestimmt Zeit und Sektoren selbst.

## Nach der lokalen Abnahme

- **Alter Laptop als Server zu Hause.** Betriebssystem und Eignung für den Trainer prüfen. Der Laptop speichert geteilte Fahrer und prüft ihre Replays. Für das Anschaubarmachen laufender Trainingsläufe auf dem Mac gilt eine eigene Abnahme.
- **Windows-Spielversion.** Die Mac-App nutzt AppKit und SpriteKit. Für Windows eine kompatible Fenster-, Eingabe- und Grafikschicht wählen. Die Wiederverwendung von Physik, Zeitnahme und Replay zuerst mit einem identischen Satz aufgezeichneter Eingaben auf beiden Systemen prüfen. Der Windows-Spielport ist unabhängig vom Laptop als Trainingsserver. [Swift für Windows](https://www.swift.org/install/windows/)
- **Öffentliches Training und Competition.** Erst nach dem internen Ablauf entscheiden, ob und wie andere das Spiel laden, eigene Fahrer trainieren und Runden einreichen können.
- **Abnahme für geteilte Fahrer.** Den Dienst auf dem alten Laptop über HTTPS erreichbar machen. A gibt einen Fahrer über Mobilfunk oder ein fremdes WLAN frei. B drückt in einem zweiten fremden Netz **Aktualisieren**, spielt das Replay ab und fährt gegen den Ghost.

## Ideen für später

- **Schnelle Headless-Auswertung für eigene Module.** Bedarf und Einstieg separat prüfen. Ein erneuter Test mit einer frischen KI allein aus dem Starterpaket soll zeigen, welche Annahmen die Schnittstelle noch offenlässt.
- **CMA-ES-Fahrregler vergleichen.** Der separate Kurvenregler variiert Kurveneingang und -ausgang mit zusätzlichen Gewichten. Vergleich im Spiel nach Freigabe mit gleichem Versuchsbudget und bestätigten Rundenzeiten.

- **Sound und Effekte.** Motor und Gripverlust hörbar machen, Wandkontakt knapp und verständlich darstellen. Mit wenigen Signalen testen, ob sie beim Fahren helfen. Eigene visuelle Gestaltung für Spieler und Ghosts ausarbeiten.
- **Strecken und Autos.** Weitere Strecken erst mit klarer eigener Charakteristik. Autofarben und Skins sind ein naheliegender Einstieg. Autos mit unterschiedlichem Handling würden die Vergleichbarkeit der Zeitnahme erweitern und brauchen eine eigene Produktentscheidung.
- **Objectives und Cosmetics.** Als späteren Test eine konkrete Streckenzeit mit einer Cosmetic-Freischaltung verbinden. Eine Punktewirtschaft erst diskutieren, wenn mehrere sinnvolle Ziele und Cosmetics vorhanden sind.
