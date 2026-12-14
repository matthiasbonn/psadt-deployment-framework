# Handbuch: Software verteilen mit SWDist

**Für wen?** Für alle, die in einem kleinen Verein, Tierheim oder einer anderen NGO ehrenamtlich die IT betreuen. Sie müssen kein PSADT-Profi sein. Wenn Sie schon einmal ein Programm installiert und eine PowerShell geöffnet haben, reicht das für den Anfang.

**Was bringt es?** Statt an jedem PC einzeln Programme zu installieren und Updates nachzuziehen, legen Sie die Software **einmal** an einer zentralen Stelle ab. Die PCs holen sich dann selbst, was für sie gedacht ist. Das spart Zeit, und alle PCs haben denselben Stand, auch wenn Sie nur einmal im Monat vor Ort sind.

## So funktioniert es in einem Bild

```mermaid
flowchart LR
    A["Ihr Admin-PC<br/>(Sie legen fest, wer was bekommt)"] -->|legt Pakete und Regeln ab| S[("Freigabe-Ordner<br/>auf einem Server oder PC<br/>\\FS01\SWDist$")]
    S -->|"PC fragt alle 2 Stunden:<br/>Gibt es was für mich?"| C1["PC Büro"]
    S --> C2["Notebook Tierpflege"]
    S --> C3["PC Empfang"]
    C1 -.->|meldet: installiert / Fehler| S
    C2 -.-> S
    C3 -.-> S
```

Vergleich aus dem Alltag: Der Freigabe-Ordner ist wie das **schwarze Brett** im Pausenraum. Sie hängen dort Zettel auf („Alle PCs bekommen Firefox“, „Nur Notebooks bekommen das VPN“). Jeder PC geht regelmäßig am Brett vorbei, liest die Zettel, die ihn betreffen, und erledigt sie. Danach legt er eine Notiz in den Briefkasten, ob es geklappt hat.

## Die vier Bausteine

| Baustein | Was das ist | Wo |
| --- | --- | --- |
| **Freigabe-Ordner (Share)** | Ein normaler Windows-Netzwerkordner. Einziger zentraler Teil: kein Server-Dienst, keine Datenbank, kein Active Directory nötig | auf einem immer laufenden PC oder Server, z. B. `\\FS01\SWDist$` |
| **Agent** | Ein kleines Programm auf jedem PC. Es schaut regelmäßig im Freigabe-Ordner nach und installiert, was ansteht | auf jedem verwalteten PC |
| **Admin-Befehle** | PowerShell-Befehle, mit denen Sie Software freigeben, PCs einordnen und den Stand ansehen | auf Ihrem Admin-PC |
| **Software-Katalog** | Ein Fenster im Startmenü, in dem Mitarbeitende freigegebene Software selbst installieren | auf jedem verwalteten PC |

Die Installation selbst übernimmt **PSADT** (PowerShell App Deployment Toolkit). Das ist ein bewährtes, kostenloses Werkzeug, das Programme still oder mit freundlichen Hinweisfenstern installiert. Für die mitgelieferten Pakete müssen Sie PSADT nicht selbst bedienen.

## In welcher Reihenfolge lesen?

| Schritt | Dokument | Dauer |
| --- | --- | --- |
| 1 | [Grundbegriffe](01-Grundbegriffe.md): Ringe, Kategorien, Zuweisungen in einfachen Worten | 15 Min. |
| 2 | [Ersteinrichtung](02-Ersteinrichtung.md): Schritt für Schritt vom leeren Server zum ersten PC, der Software bekommt | 2 bis 3 Std. |
| 3 | [Alltagsaufgaben](03-Alltagsaufgaben.md): Rezepte zum Nachschlagen („Neuer PC“, „Update verteilen“, „Notbremse“) | bei Bedarf |
| 4 | [Wenn etwas nicht klappt](04-Wenn-etwas-nicht-klappt.md): typische Fehler und was hilft | bei Bedarf |
| 5 | [Betriebsblatt](05-Betriebsblatt.md): Vorlage zum Ausfüllen, damit Ihre Nachfolge weiterarbeiten kann | 20 Min. |
| 6 | [Anleitung für Mitarbeitende](06-Anleitung-Mitarbeitende.md): eine Seite zum Ausdrucken, wie der Software-Katalog funktioniert | zum Weitergeben |

## Was Sie brauchen

- **Einen Rechner, der fast immer läuft**, für den Freigabe-Ordner: ein kleiner Windows-Server, ein alter Büro-PC mit Windows 10/11 Pro oder ein vorhandener Fileserver. Ein NAS geht nur eingeschränkt (siehe [Wenn etwas nicht klappt](04-Wenn-etwas-nicht-klappt.md)).
- **Einen Admin-PC** mit Windows 10/11 und Windows PowerShell 5.1 (ist in Windows enthalten). Das kann Ihr eigener Vereins-Laptop sein.
- **Einen Test-PC oder eine virtuelle Maschine**, auf dem Sie neue Software ausprobieren, bevor die anderen sie bekommen.
- **Einen Passwortmanager** (z. B. KeePassXC oder Bitwarden) für zwei neue Passwörter und das Signaturzertifikat.
- **Einen USB-Stick**, um das Zertifikat sicher außerhalb des Netzwerks aufzubewahren.

## Was SWDist (noch) nicht kann

Ehrlich gesagt, damit Sie nicht suchen müssen:

- Es ist ein **Proof of Concept** (Stand 0.5.1). Der Code ist automatisch getestet, auf echten PCs mit echtem Netzwerk-Share aber noch nicht im Dauerbetrieb gelaufen. Fangen Sie mit wenigen PCs an.
- **Windows-Updates** verteilt SWDist nicht. Die laufen weiter über Windows Update (das Paket `clientconfig-windowsupdate` stellt nur die Einstellungen ein).
- Es gibt **keine Weboberfläche**. Alles läuft über PowerShell-Befehle, die in diesem Handbuch zum Kopieren bereitstehen.
- Der Agent aktualisiert sich **nicht selbst**. Eine neue SWDist-Version spielen Sie auf jedem PC neu ein.

## Technische Details

Wer tiefer einsteigen will, findet die technische Dokumentation im Ordner [`docs/`](../README.md): Architekturkonzept, Entscheidungen, Signierung, Testplan.
