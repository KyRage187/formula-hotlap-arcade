# Formula Hotlapt im Microsoft Store veröffentlichen

## Windows-Paket

Der GitHub-Workflow **Windows game client** baut das Spiel mit eingebetteten .NET- und Swift-Laufzeitdateien. Nach dem Starttest erstellt er ein MSIX, entpackt es zur Kontrolle und vergleicht die Hashes der wichtigsten Paketdateien. Das Ergebnis liegt im Artefakt `formula-hotlapt-windows-msix-x64`.

Ohne konfiguriertes Partner-Center-Produkt entsteht ein Paket mit Platzhalter-Identität und `Preview` im Dateinamen. Dieses Paket ist für die Paketprüfung gedacht. Für die Store-Einreichung sind die drei Werte aus **Product identity** als GitHub-Repository-Variablen erforderlich.

| Partner Center | Repository-Variable |
| --- | --- |
| Package/Identity/Name | `MSIX_STORE_IDENTITY_NAME` |
| Package/Identity/Publisher | `MSIX_STORE_PUBLISHER` |
| PublisherDisplayName | `MSIX_STORE_PUBLISHER_DISPLAY_NAME` |

Den Workflow danach auf `main` mit der gewünschten MSIX-Version ausführen. Die erste vorgesehene Paketversion ist `1.0.0.0`. Für jedes Store-Update eine höhere Version mit `.0` als letzter Komponente verwenden. Das Ergebnis mit `Store` im Namen unter **Packages** in Partner Center hochladen. Microsoft signiert das Paket nach der Zertifizierung. [MSIX-Paketanforderungen](https://learn.microsoft.com/en-us/windows/apps/publish/publish-your-app/package-version-numbering)

## Store-Eintrag

- **Name** Formula Hotlapt
- **Kategorie** Spiel, Rennspiel
- **Kurzbeschreibung** Fahre auf Zeit, trainiere eigene Fahrer und tritt gegen gespeicherte Ghosts an.
- **Sprache** Deutsch
- **Hinweise für die Prüfung** **Fahren** startet die Outlap. **Trainieren** öffnet das Setup für die eingebaute Evolutionsstrategie. **Geteilte Fahrer → Aktualisieren** lädt den Online-Katalog. Für diese Funktionen gibt es kein Spielkonto.

Für die Einreichung fehlen noch Screenshots aus der Windows-App, Angaben für Altersfreigabe und Datenschutz sowie die Entscheidung zur Sichtbarkeit im Store. Geteilte Ghosts und frei gewählte Fahrernamen sind von Spielern beigetragene Online-Inhalte. Die Anforderungen an Inhaltsregeln und eine Meldemöglichkeit oder proaktive Erkennung vor Einreichung prüfen. [Microsoft Store-Richtlinien](https://learn.microsoft.com/en-us/windows/apps/publish/store-policies#1112-user-generated-content) · [Datenschutzangaben](https://learn.microsoft.com/en-us/windows/apps/publish/publish-your-app/msix/support-info)
