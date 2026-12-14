> **Schnappschuss vom 14.12.2026.** Maßgeblich ist das lebende Dokument: [Architekturkonzept (Claude Doc)](https://claude.ai/artifact/97ux5nnTaqQNpdjK1Aqedc). Änderungen bitte dort machen und diese Datei bei Bedarf neu exportieren. Das Komponenten-Diagramm ist hier nachgezeichnet, das Phasen-Diagramm gibt es nur im Claude Doc.

# Architekturkonzept PSADT-Softwareverteilung (SMB, PSADT v4)

Dec 13, 2026 · @Matthias Bonn

## Zielbild und Anforderungen

Ein serverloses Pull-Framework: Ein SMB-Share ist die einzige zentrale Komponente, jeder Client holt sich per geplantem Task selbst ab, was für ihn freigegeben ist, und installiert es mit PSADT v4 als SYSTEM. Es gibt keine Datenbank, keinen Webdienst und keinen eigenen Server-Dienst. Der gesamte Zustand liegt als JSON-Dateien auf dem Share und lokal auf dem Client.

### Funktionale Anforderungen

| ID | Anforderung |
| --- | --- |
| F1 | Clients prüfen periodisch und bei Anmeldung/Start selbstständig, ob Installationen, Updates oder Deinstallationen anstehen (Pull). |
| F2 | Software wird über mehrstufige Ringe ausgerollt (z. B. Ring 0 Test bis Ring 3 Breit), mit Zeitversatz oder manueller Freigabe pro Ring. |
| F3 | Clients gehören Kategorien an (z. B. Büro, Buchhaltung, Entwicklung, Kiosk). Zuweisungen erfolgen an Kategorien, nicht an einzelne Rechner. |
| F4 | Zuweisungsarten: Required (Pflicht), Available (Self-Service), Uninstall (Entfernung), Excluded (gesperrt). |
| F5 | Self-Service-Katalog: Benutzer sehen freigegebene Available-Software und lösen die Installation ohne Adminrechte aus. |
| F6 | Pakete sind versioniert, Updates ersetzen Vorversionen kontrolliert (Supersedence). |
| F7 | Jeder Client meldet Status und Logs zentral zurück, damit der Admin sieht, was wo installiert ist oder fehlschlägt. |

### Nicht-funktionale Anforderungen

- Zielgröße 5 bis ca. 250 Clients, ein Standort oder wenige Standorte mit VPN.
- Keine zusätzliche Lizenz, keine Server-Rolle außer Dateifreigabe. Betrieb mit Bordmitteln (PowerShell 5.1, Aufgabenplanung, SMB).
- Kein Active Directory: Clients sind Workgroup-Rechner. Alternative sind Entra-joined Clients (eigener Abschnitt). Alle Zuordnungen und Anmeldungen funktionieren ohne Domäne.
- Pakete bleiben Standard-PSADT-v4-Pakete: Sie lassen sich jederzeit auch manuell, über Intune oder ConfigMgr verteilen.
- Nachvollziehbar: Jede Entscheidung des Agenten (warum installiert, warum übersprungen) steht im Log.

### Nicht-Ziele

- Kein Ersatz für Intune/ConfigMgr in großen Umgebungen (kein Peer-Cache, keine Bandbreitensteuerung, kein Echtzeit-Push).
- Kein Patchmanagement für Windows-Updates.
- Keine Erfassung beliebiger installierter Software (Inventar), nur der über das Framework verwalteten Pakete.
- Clients außerhalb des Netzes (ohne VPN) werden in Version 1 nicht bedient.

## Architekturüberblick

```mermaid
flowchart LR
  Admin["Admin-PC<br/>SWDist.Admin"] -->|schreibt| Repo["SMB-Share<br/>Repository\\ (Config, Packages, Catalog)"]
  Agent["Client<br/>SWDist.Agent (SYSTEM-Task)"] -->|liest| Repo
  Agent -->|meldet| Inbox["SMB-Share<br/>Inbox\\ (status, register, logs)"]
  Admin -->|wertet aus| Inbox
  App["Software-Katalog<br/>(Benutzerkontext)"] -->|Auftrag in Queue| Agent
  Agent -->|startet| PSADT["PSADT v4 Paket"]
```
_(Diagramm nachgezeichnet; das Original ist im Claude Doc.)_

Das Framework hat drei Bausteine: das Admin-Modul, den SMB-Share als einzige zentrale Ablage und den Agenten auf jedem Client. Kein Baustein ruft einen anderen aktiv auf. Der Admin schreibt ins Repository, der Client liest von dort und meldet über die Inbox zurück.

| Komponente | Technik | Aufgabe |
| --- | --- | --- |
| SWDist.Admin | PowerShell-Modul auf dem Admin-PC | Pakete anlegen, testen, veröffentlichen, zuweisen, Berichte |
| SMB-Share | Windows-Dateifreigabe | Pakete, Konfiguration, Katalog, Agent-Updates, Rückmeldungen |
| SWDist.Agent | PowerShell-Modul, geplanter Task als SYSTEM | Sollzustand ermitteln, Pakete laden und mit PSADT ausführen, Status melden |
| PSADT v4 | PSAppDeployToolkit-Modul je Paket | eigentliche Installation inklusive Dialoge, Verschieben, Neustart-Abfrage |
| Self-Service-App | WPF-Oberfläche im Benutzerkontext | verfügbare Software anzeigen und Installationsaufträge an den Agenten geben |

## SMB-Share: Struktur und Berechtigungen

Der Share trennt strikt zwischen einem Bereich, den Clients nur lesen (Repository), und einem Bereich, in den sie nur schreiben (Inbox). So kann ein kompromittierter Client weder Pakete noch die Konfiguration anderer Clients manipulieren.

### Verzeichnisstruktur

```
\\fs01\SWDist$\
├── Repository\                       (Clients: Lesen)
│   ├── Config\
│   │   ├── framework.json            globale Einstellungen (Intervalle, Wartungsfenster, Agent-Version)
│   │   ├── rings.json                Ring-Definitionen und Freigaberegeln
│   │   ├── categories.json           Kategorien und Zuordnungsregeln
│   │   ├── assignments.json          welches Paket an welche Kategorie, welcher Modus
│   │   └── clients.json              Client-Register: Ring und Kategorien je Client
│   ├── Packages\
│   │   └── <PaketId>\
│   │       └── <Version>\
│   │           ├── package.json      Metadaten, Detection, Abhängigkeiten
│   │           ├── package.zip       komplettes PSADT-v4-Paket (Invoke-AppDeployToolkit.ps1, Files\, ...)
│   │           └── package.zip.sha256
│   ├── Catalog\
│   │   ├── catalog.json              generiert: Self-Service-Ansicht
│   │   └── icons\<PaketId>.png
│   ├── Agent\
│   │   ├── <AgentVersion>\           Agent-Modul + Self-Service-App
│   │   └── current.json              aktuelle Agent-Version + Hash
│   └── Toolkit\
│       └── PSAppDeployToolkit\<Version>\   gemeinsam genutztes PSADT-Modul (optional)
├── Inbox\                            (Clients: nur Dateien anlegen/überschreiben)
│   ├── status\<HOSTNAME>.json        letzter Gesamtstatus des Clients
│   ├── logs\<HOSTNAME>\              hochgeladene PSADT- und Agent-Logs
│   └── register\                     Anmeldung neuer Clients (Onboarding)
│   └── requests\                     reserviert, z. B. Lizenz-Anfragen aus dem Self-Service
└── Admin\                            (nur Admins)
    ├── Tools\                        Admin-Modul, Build- und Publish-Skripte
    └── Staging\                      Pakete in Arbeit, noch nicht veröffentlicht
```

### Designentscheidungen

- **Versionen als Ordner, nie überschreiben.** Eine veröffentlichte Version ist unveränderlich. Ein korrigiertes Paket bekommt eine neue Paketrevision (z. B. 24.09-r2). Das verhindert, dass Clients mitten im Kopieren eine halb ersetzte Version erwischen.
- **ZIP statt loser Dateien.** Ein Archiv pro Version lässt sich atomar kopieren und per SHA-256 prüfen. Der Client lädt es in einen lokalen Cache und entpackt dort. Viele kleine Dateien über SMB sind außerdem deutlich langsamer.
- **Konfiguration als wenige, kleine JSON-Dateien.** Ein Client liest pro Lauf nur Config\\ (wenige KB) und lädt Pakete nur bei Bedarf. Das hält die Last auf dem Fileserver auch bei 250 Clients im Minutenbereich gering.
- **Veröffentlichen in zwei Schritten.** Das Admin-Tool kopiert zuerst nach Packages, prüft den Hash und ändert erst danach assignments.json. Clients sehen ein Paket also nie, bevor es vollständig liegt.
- **Versteckter Share ($).** Kein Sicherheitsgewinn, nur weniger Neugier beim Durchstöbern der Netzwerkumgebung.

### Anmeldung am Share ohne AD

Ohne Domäne hat ein Client kein Computerkonto, mit dem SYSTEM sich am Share anmelden könnte. Der Agent meldet sich deshalb mit einem lokalen Konto des Fileservers an. Es gibt genau zwei Konten:

| Konto (lokal auf dem Fileserver) | Genutzt von | Repository\\ | Inbox\\ | Admin\\ |
| --- | --- | --- | --- | --- |
| swdist-client | Agent auf allen Clients | Lesen | Dateien erstellen und schreiben, kein Auflisten | kein Zugriff |
| swdist-admin | Admin-Modul | Ändern | Lesen, Löschen | Vollzugriff |

Benutzer brauchen keinen Zugriff auf den Share. Der Self-Service-Katalog liest nur die lokale Sicht, die der Agent schreibt.

**Anmeldedaten auf dem Client.** Das Onboarding-Skript verschlüsselt das Passwort von swdist-client im SYSTEM-Kontext mit DPAPI (`Export-Clixml`) und legt es unter `C:\ProgramData\SWDist\State\share.cred` ab, NTFS-Rechte nur für SYSTEM. Der Agent verbindet pro Lauf mit `New-SmbMapping` ohne Laufwerksbuchstaben und trennt am Ende. Für angemeldete Benutzer ist keine Verbindung sichtbar.

**Warum ein gemeinsames Konto vertretbar ist.** swdist-client kann nur lesen und in die Inbox schreiben. Wer es von einem Client stiehlt (dafür braucht er lokale Adminrechte), kann keine Pakete verändern. Er kann aber alle Pakete lesen und fremde Statusdateien überschreiben. Daraus folgen zwei Regeln: keine Lizenzschlüssel oder Passwörter im Klartext in Paketen, und die Inbox dient nur der Anzeige, nie der Steuerung.

**Optional strenger:** ein Konto pro Client (`swdist-<ClientId>`), das das Admin-Modul auf dem Fileserver anlegt. Dann kann ein Client nur seine eigene Statusdatei schreiben. Der Pflegeaufwand lohnt sich in Version 1 nicht.

### Fileserver ohne Domäne

| Variante | Eignung | Hinweis |
| --- | --- | --- |
| Windows Server (Workgroup) | empfohlen | volle NTFS-ACLs, SMB-Signierung und -Verschlüsselung, keine Verbindungsgrenze |
| NAS (z. B. Synology, QNAP) | gut | ACL-Modell vorher prüfen: "nur schreiben, nicht auflisten" für die Inbox ist nicht überall abbildbar. SMB 3 und Signierung aktivieren |
| Windows 10/11-PC | nur bis ca. 15 Clients | Client-Windows erlaubt höchstens 20 gleichzeitige eingehende SMB-Verbindungen |

### Absicherung der SMB-Verbindung

- Ohne Domäne authentifiziert SMB mit lokalen Konten über NTLMv2. Am Fileserver und an den Clients nur NTLMv2 zulassen (`LmCompatibilityLevel` 5) und SMB-Signierung erzwingen.
- SMB-Verschlüsselung am Share aktivieren, SMB1 abschalten.
- Microsoft schaltet Netzwerk-NTLM in einer künftigen Windows-Hauptversion standardmäßig ab. Für lokale Konten soll Local KDC den NTLM-Fallback ersetzen ([Help Net Security, 02.02.2026](https://www.helpnetsecurity.com/2026/02/02/microsoft-windows-ntlm-disabling/)). Das betrifft genau dieses Szenario und steht deshalb unter Risiken.

## Paketformat: PSADT v4 plus package.json

Jedes Paket ist ein unverändertes PSADT-v4-Paket (erzeugt mit `New-ADTTemplate`), ergänzt um eine `package.json` mit allem, was der Agent zum Entscheiden braucht. Die Installationslogik bleibt vollständig in `Invoke-AppDeployToolkit.ps1`. Der Agent weiß nur, wann er welches Paket mit welchem DeploymentType aufruft.

Aktueller Stand: PSADT 4.1.x ist stabil (4.1.8 vom 14.01.2026), 4.2 lag im Herbst 2026 als Release Candidate vor ([Releases](https://github.com/psappdeploytoolkit/psappdeploytoolkit/releases)). Das Konzept setzt 4.1 voraus, weil seitdem Dialoge aus dem SYSTEM-Kontext ohne ServiceUI über den eigenen Client/Server-Prozess angezeigt werden.

### Beispiel package.json

```json
{
  "schemaVersion": 1,
  "id": "7zip",
  "name": "7-Zip",
  "publisher": "Igor Pavlov",
  "version": "24.09",
  "revision": 1,
  "description": "Packprogramm für ZIP, 7z, RAR",
  "architecture": "x64",
  "psadtVersion": "4.1.8",
  "install":   { "deploymentType": "Install",   "deployMode": "Auto" },
  "uninstall": { "deploymentType": "Uninstall", "deployMode": "Silent" },
  "repair":    { "deploymentType": "Repair",    "deployMode": "Silent" },
  "detection": {
    "type": "MsiProductCode",
    "productCode": "{23170F69-40C1-2702-2409-000001000000}"
  },
  "requirements": {
    "minOsBuild": 19045,
    "freeDiskMB": 200,
    "architecture": ["x64"]
  },
  "dependencies": ["vcredist-2015-2022"],
  "supersedes": [ { "id": "7zip", "versionBelow": "24.09", "action": "Upgrade" } ],
  "rebootBehavior": "Suppress",
  "maxRuntimeMinutes": 30,
  "closeApps": ["7zFM"],
  "catalog": { "visible": true, "category": "Werkzeuge", "icon": "7zip.png" },
  "sha256": "…"
}
```

### Detection-Methoden

Die Detection entscheidet, ob ein Paket als installiert gilt. Sie ist der wichtigste Teil jedes Pakets, weil eine falsche Detection zu Endlosschleifen (Installation bei jedem Lauf) oder zu stillen Lücken führt.

| Typ | Prüft | Einsatz |
| --- | --- | --- |
| MsiProductCode | Uninstall-Key mit ProductCode, optional Mindestversion | Standard für MSI-Pakete |
| UninstallEntry | DisplayName (Wildcard) und DisplayVersion in den Uninstall-Keys (64 und 32 Bit) | EXE-Installer, nutzt `Get-ADTApplication` |
| File | Existenz und FileVersion einer Datei | portable Programme, Sonderfälle |
| Registry | Wert und Vergleich in einem Registry-Pfad | Konfigurationspakete |
| Script | eigenes Skript `detect.ps1` im Paket, Exit-Code 0 = installiert | alles andere |

Zusätzlich schreibt der Agent nach jeder erfolgreichen Installation einen eigenen Eintrag unter `HKLM:\SOFTWARE\SWDist\Packages\<PaketId>` (Version, Zeitpunkt, Quelle). Dieser Eintrag dient nur dem Reporting und der Self-Service-Anzeige, nie als alleinige Detection. Sonst würde eine manuell entfernte Software als installiert gelten.

### Konventionen für Invoke-AppDeployToolkit.ps1

- Exit-Codes nach PSADT-Standard: 0 Erfolg, 3010 Erfolg mit Neustart, 1602 vom Benutzer abgebrochen bzw. verschoben, 60000 bis 68999 PSADT-Fehler. Der Agent wertet diese Codes aus.
- `-DeployMode` wird vom Agenten übergeben, nicht im Skript hart gesetzt. Damit kann dasselbe Paket still (Pflicht-Rollout nachts) oder interaktiv (Self-Service) laufen.
- Logs gehen in den PSADT-Standardpfad. Der Agent sammelt sie danach ein. In `config.psd1` sollte `LogPath` auf einen festen Ordner zeigen, etwa `C:\ProgramData\SWDist\Logs\PSADT`.
- Kein Netzwerkzugriff aus dem Paket heraus. Alles, was das Paket braucht, liegt in `Files\` bzw. `SupportFiles\`. Das Paket läuft aus dem lokalen Cache, nicht vom Share.

## Client-Agent: Pull-Mechanismus

Der Agent ist ein PowerShell-Modul (`SWDist.Agent`), das ein geplanter Task als SYSTEM startet. Er rechnet bei jedem Lauf den Sollzustand für genau diesen Client aus, vergleicht ihn per Detection mit dem Istzustand und arbeitet die Differenz ab. Er ist idempotent: Zwei Läufe hintereinander ändern beim zweiten Mal nichts.

### Lokale Ablage

```
C:\ProgramData\SWDist\
├── Agent\            Agent-Modul (lokal installiert, nicht vom Share ausgeführt)
├── Cache\<PaketId>\<Version>\   entpackte Pakete, aufgeräumt nach Erfolg oder nach N Tagen
├── State\
│   ├── identity.json   ermittelter Ring und Kategorien (letzter Lauf)
│   ├── state.json      je Paket: Status, Versuche, letzter Fehler, nächster Versuch
│   └── config-cache\   letzte gelesene Config (für Offline-Betrieb und Self-Service)
├── Queue\            Self-Service-Aufträge vom Benutzer
└── Logs\             Agent-Log + PSADT-Logs
```

Rechte: SYSTEM und Administratoren Vollzugriff. Benutzer dürfen nur `Queue\` beschreiben und `State\` lesen (näheres unter Self-Service).

### Auslöser des geplanten Tasks

| Trigger | Zweck |
| --- | --- |
| Systemstart + 5 Min. Verzögerung | Nachholen nach Ausfallzeiten |
| Alle 2 Stunden mit zufälliger Verzögerung bis 30 Min. | Regelmäßige Prüfung, Last auf dem Share verteilen |
| Ereignis „Self-Service-Auftrag“ (eigene Event-ID im Anwendungslog) | Sofortige Ausführung, wenn ein Benutzer etwas anfordert |
| Manuell (`Start-ScheduledTask`) | Admin-Test, Fernauslösung per `Invoke-Command` |

Einstellungen: „Nur bei Netzwerkverbindung“, „Keine neue Instanz starten“, Laufzeitlimit 4 Stunden. Zusätzlich schützt ein Mutex gegen parallele Läufe, falls ein Admin den Agenten von Hand startet.

### Ablauf eines Laufs

1. **Sperre und Vorprüfung.** Mutex setzen. Mit den lokal gespeicherten Anmeldedaten von swdist-client zum Share verbinden. Erreichbar? Wenn nicht: Self-Service-Queue nur aus dem lokalen Cache bedienen (wenn Paket dort liegt), sonst beenden.
2. **Selbst-Update.** `Agent\current.json` lesen. Ist eine neuere Agent-Version freigegeben und passt der Hash, lokal aktualisieren und neu starten.
3. **Config laden.** `framework.json`, `rings.json`, `categories.json`, `assignments.json` und clients`.json` lesen und lokal cachen.
4. **Identität bestimmen.** Eigene ClientId aus der Registry lesen, Ring und Kategorien dieses Clients ermitteln (siehe nächster Abschnitt) und in `identity.json` ablegen.
5. **Sollzustand berechnen.** Alle Zuweisungen der eigenen Kategorien filtern, Ring-Freigabe prüfen, Konflikte auflösen (Uninstall und Excluded schlagen Required), Abhängigkeiten auflösen und in Reihenfolge bringen.
6. **Istzustand prüfen.** Für jedes Paket im Sollzustand die Detection ausführen. Ergebnis: installiert, veraltet, fehlt, muss weg.
7. **Aktionsliste bilden.** Required + fehlt → Install. Required + veraltet → Update (neues Paket, Supersedence regelt, ob vorher deinstalliert wird). Uninstall + vorhanden → Uninstall. Dazu Self-Service-Aufträge aus `Queue\`.
8. **Ausführungsfenster prüfen.** Pflichtinstallationen nur im Wartungsfenster oder nach Ablauf der Deadline. Self-Service sofort.
9. **Pro Aktion:** Anforderungen prüfen (OS, Platz) → ZIP in Cache kopieren → SHA-256 prüfen → entpacken → `Invoke-AppDeployToolkit.exe -DeploymentType <Typ> -DeployMode <Modus>` starten → Exit-Code auswerten → Detection erneut ausführen → Ergebnis in `state.json`.
10. **Neustart behandeln.** 3010 sammeln. Am Ende höchstens einmal über `Show-ADTInstallationRestartPrompt` fragen bzw. nach Richtlinie neu starten.
11. **Bericht.** Statusdatei und neue Logs in die Inbox schreiben. Cache aufräumen. Mutex freigeben.

### Fehler- und Wiederholungslogik

- Fehlgeschlagene Installationen werden mit wachsendem Abstand wiederholt (z. B. nach 2 h, 8 h, 24 h), maximal 5 Versuche je Paketversion. Danach Status „Failed“ bis zur nächsten Paketrevision oder einem Admin-Reset.
- 1602 (Benutzer hat verschoben) zählt nicht als Fehler. Die PSADT-eigene Defer-Logik (`-AllowDefer -DeferTimes`) bleibt im Paket und bestimmt, wie oft verschoben werden darf.
- Erfolg mit fehlgeschlagener Detection danach gilt als Fehler („DetectionMismatch“). Das ist der häufigste Hinweis auf eine fehlerhafte Detection-Regel.
- Jeder Agent-Lauf protokolliert seine Entscheidungen im CMTrace-Format, damit es neben den PSADT-Logs im selben Viewer lesbar ist.

### Benutzerinteraktion

Der Agent selbst zeigt nichts an. Alle Dialoge (Programme schließen, Verschieben, Fortschritt, Neustart) kommen aus PSADT. Seit 4.1 zeigt PSADT diese Dialoge aus dem SYSTEM-Kontext in der Sitzung des angemeldeten Benutzers an, ohne ServiceUI. Mit `-DeployMode Auto` läuft ein Paket still, wenn niemand angemeldet ist, und interaktiv, wenn ein Benutzer da ist. Das Verhalten von Auto ändert sich in 4.2 (siehe Risiken) und muss beim Wechsel getestet werden.

## Ringe und Kategorien: Targeting-Logik

Kategorien beantworten die Frage „wer bekommt die Software“, Ringe beantworten „ab wann“. Beides ist unabhängig voneinander: Ein Client gehört genau einem Ring und beliebig vielen Kategorien an. Eine Zuweisung verbindet Paket, Kategorie und Modus und trägt pro Ring einen Freigabezeitpunkt.

### Ringe

| Ring | Name | Typische Mitglieder | Standard-Verzögerung |
| --- | --- | --- | --- |
| 0 | Test | VMs und Admin-Rechner | sofort nach Veröffentlichung |
| 1 | Pilot | 5 bis 10 % technikaffine Anwender | +2 Tage |
| 2 | Breit | Mehrheit der Clients | +7 Tage |
| 3 | Kritisch | Kasse, Produktion, Geschäftsführung | +14 Tage oder nur manuell |

```json
// rings.json
{
  "defaultRing": 2,
  "rings": [
    { "id": 0, "name": "Test",     "delayDays": 0 },
    { "id": 1, "name": "Pilot",    "delayDays": 2 },
    { "id": 2, "name": "Breit",    "delayDays": 7 },
    { "id": 3, "name": "Kritisch", "delayDays": null }
  ]
}
```

Ohne AD-Gruppen steht die Ring-Zuordnung im Client-Register `clients.json` (nächster Abschnitt). Reihenfolge, der erste Treffer gewinnt: Eintrag im Client-Register, dann lokaler Tag `Ring` in der Registry, dann `defaultRing`. `delayDays: null` heißt: Dieser Ring bekommt nur, was der Admin ausdrücklich freigibt.

### Client-Register statt AD-Gruppen

Das Client-Register ist die zentrale Liste aller Clients mit Ring und Kategorien. Es ersetzt die Gruppenmitgliedschaft aus dem AD und wird nur über das Admin-Modul gepflegt (`Set-SWDistClient -Name PC-0142 -Ring 1 -AddCategory Buchhaltung`).

```json
// clients.json
{
  "defaults": { "ring": 2, "categories": ["Alle"] },
  "clients": [
    { "clientId": "8c1f…", "hostname": "PC-ADMIN01", "ring": 0, "categories": ["Alle", "Admin"] },
    { "clientId": "2a77…", "hostname": "PC-0142",    "ring": 1, "categories": ["Alle", "Buchhaltung"] },
    { "clientId": "f03d…", "hostname": "NB-0007",    "ring": 2, "categories": ["Alle", "Marketing"] }
  ]
}
```

- **ClientId statt Hostname als Schlüssel.** Das Onboarding erzeugt eine GUID und legt sie unter `HKLM:\SOFTWARE\SWDist\ClientId` ab. In einer Workgroup ist der Hostname nicht garantiert eindeutig und ändert sich bei Umbenennung. Der Hostname steht nur zur Lesbarkeit im Register.
- **Neue Clients melden sich selbst an.** Das Onboarding schreibt `Inbox\register\<ClientId>.json` mit Hostname, Seriennummer, Modell und optionalen Tags. `Get-SWDistPendingClient` zeigt diese Anmeldungen, `Approve-SWDistClient` übernimmt sie ins Register.
- **Unbekannte Clients** bekommen die `defaults` (Ring 2, nur Kategorie Alle), bis der Admin sie einordnet. Wer das strenger will, setzt `defaults.categories` auf eine leere Liste: Dann erhält ein nicht freigegebener Client gar nichts.

### Freigabe einer Version durch die Ringe

Jede Zuweisung trägt das Veröffentlichungsdatum und einen Stopp-Schalter. Der Agent berechnet: freigegeben, wenn `heute >= publishedAt + delayDays(Ring)` und `halted` nicht gesetzt ist. Will der Admin schneller oder langsamer sein, setzt er pro Zuweisung `ringOverrides`.

```json
// assignments.json (Auszug)
{
  "assignments": [
    {
      "package": "7zip", "version": "24.09", "revision": 1,
      "category": "Alle", "intent": "Required",
      "publishedAt": "2026-12-15",
      "ringOverrides": { "3": "2027-01-10" },
      "deadline": "2026-12-29T18:00",
      "halted": false
    },
    {
      "package": "gimp", "version": "3.0.4", "revision": 1,
      "category": "Marketing", "intent": "Available",
      "publishedAt": "2026-12-10"
    },
    { "package": "winrar", "category": "Alle", "intent": "Uninstall" }
  ]
}
```

- **Stopp-Schalter (`halted: true`):** hält einen Rollout sofort an. Clients, die schon installiert haben, bleiben, alle anderen warten. Das ist die wichtigste Notbremse, wenn Ring 1 Probleme meldet.
- **Vorgängerversion bleibt zugewiesen,** solange die neue Version nicht für den Ring freigegeben ist. Ring 2 behält also 24.08, während Ring 0 und 1 schon 24.09 haben. Der Agent nimmt pro Paket immer die höchste für seinen Ring freigegebene Version.
- **Deadline:** Bis dahin installiert PSADT mit Verschieben-Option. Danach erzwingt der Agent die Installation (PSADT ohne `-AllowDefer`).

### Kategorien

```json
// categories.json
{
  "categories": [
    { "id": "Alle",        "rule": { "type": "All" } },
    { "id": "Buchhaltung", "rule": { "type": "Register" } },
    { "id": "Marketing",   "rule": { "type": "Register" } },
    { "id": "Notebooks",   "rule": { "type": "Chassis",  "value": "Laptop" } },
    { "id": "Kiosk",       "rule": { "type": "Hostname", "value": "KIOSK-*" } },
    { "id": "Werkstatt",   "rule": { "type": "Tag",      "value": "Werkstatt" } }
  ]
}
```

| Regeltyp | Ermittlung durch den Agenten | Bemerkung |
| --- | --- | --- |
| All | immer wahr | Basissoftware für alle |
| Register | Kategorie steht beim Client im Client-Register | Standardweg für Abteilungen, ersetzt AD-Gruppen |
| Hostname | Wildcard auf `$env:COMPUTERNAME` | einfach, aber an Namenskonventionen gebunden |
| Chassis / Hardware | WMI (`Win32_SystemEnclosure`, Hersteller, Modell) | z. B. Treiber- oder VPN-Pakete nur für Notebooks |
| OS | Edition und Build (`Win32_OperatingSystem`) | z. B. Pakete nur für Windows 11 |
| Tag | Registry-Werte unter `HKLM:\SOFTWARE\SWDist\Tags` | beim Onboarding gesetzt, bei Entra-joined Clients per Intune-Skript aus Entra-Gruppen befüllt |

### Konfliktregeln

1. **Excluded** schlägt alles. Ein Paket, das für eine Kategorie gesperrt ist, wird auf Clients dieser Kategorie weder installiert noch angeboten.
2. **Uninstall** schlägt Required und Available.
3. **Required** schlägt Available. Ein Pflichtpaket erscheint im Katalog als „installiert, verwaltet“.
4. Bei mehreren Versionen desselben Pakets gewinnt die höchste für den Ring freigegebene.

Diese Reihenfolge ist bewusst schlicht. Wer mehr braucht (Ausnahmen pro Client, Prioritäten), sollte zuerst prüfen, ob eine zusätzliche Kategorie das Problem löst.

## Self-Service-Katalog

Der Katalog ist eine kleine WPF-Oberfläche in PowerShell, die im Benutzerkontext läuft und nur Aufträge erteilt. Installiert wird ausschließlich vom Agenten als SYSTEM. Der Benutzer bekommt so nie erhöhte Rechte, und es gibt nur einen Installationsweg, der geprüft und protokolliert wird.

### Ablauf

1. Benutzer öffnet „Software-Katalog“ (Startmenü-Verknüpfung).
2. Die App liest die lokal gecachte Sicht aus `C:\ProgramData\SWDist\State\catalog-view.json`. Diese Datei schreibt der Agent bei jedem Lauf: alle Pakete, die für diesen Client Available sind, mit Status (installiert, Update verfügbar, nicht installiert, fehlgeschlagen).
3. Benutzer klickt „Installieren“. Die App legt einen Auftrag `Queue\<Guid>.json` an: `{ "package": "gimp", "action": "Install", "user": "FIRMA\\jdoe", "requestedAt": "…" }`.
4. Die App startet den Agent-Task. Benutzer dürfen diesen einen Task starten, weil der Task bei der Einrichtung eine angepasste Sicherheitsbeschreibung bekommt (Lesen und Ausführen für Authenticated Users). Starten heißt nicht ändern: Was der Task tut, bleibt fest.
5. Der Agent nimmt den Auftrag an, prüft ihn gegen den Sollzustand und führt PSADT mit `-DeployMode Interactive` aus. Der Benutzer sieht die gewohnten PSADT-Dialoge.
6. Die App zeigt den Fortschritt an, indem sie `state.json` beobachtet.

### Schutz gegen Missbrauch

Die Queue ist die einzige Stelle, an der ein Benutzer Daten an einen SYSTEM-Prozess übergibt. Der Agent behandelt jeden Auftrag deshalb als nicht vertrauenswürdig:

- Er akzeptiert nur eine Paket-ID und eine Aktion aus einer festen Liste (Install, Uninstall, Repair). Pfade, Parameter oder Versionen aus dem Auftrag werden ignoriert.
- Die Paket-ID muss für diesen Client in der aktuellen Config als Available freigegeben sein. Sonst wird der Auftrag verworfen und protokolliert.
- Uninstall über den Katalog ist nur für Pakete möglich, die auch über den Katalog kamen (nicht für Required).
- Aufträge werden nach dem Lesen gelöscht. Pro Benutzer und Stunde gilt ein Limit (z. B. 10), damit niemand den Agenten in einer Schleife beschäftigt.
- Benutzer haben auf `Queue\` nur „Dateien erstellen“, kein Lesen fremder Aufträge und kein Löschen.

### Katalog-Inhalt

Der zentrale `Catalog\catalog.json` wird vom Admin-Tool beim Veröffentlichen erzeugt und enthält Name, Beschreibung, Kategorie im Katalog (Werkzeuge, Grafik, Office …), Icon und Version. Was ein Client tatsächlich sieht, filtert der Agent aus Zuweisungen, Ring und Kategorien. Der Katalog zeigt damit nie etwas an, das der Client nicht installieren dürfte.

### Erweiterung: Genehmigungspflichtige Software

Für lizenzpflichtige Programme kann ein Paket `"approval": true` tragen. Der Agent schreibt den Auftrag dann nach `Inbox\requests\`, statt ihn auszuführen. Gibt der Admin frei, entsteht ein Client-Override mit Required für diesen Rechner. Das ist für Version 1 optional.

## Sicherheit

Das größte Risiko des Konzepts: Wer Schreibrechte auf `Repository\` hat, kann auf allen Clients Code als SYSTEM ausführen. Der Share ist damit so schützenswert wie ein Domänencontroller-nahes System und wird entsprechend behandelt.

| Bedrohung | Maßnahme |
| --- | --- |
| Manipuliertes Paket auf dem Share | Schreibrechte auf Repository\\ nur für das Konto swdist-admin, dessen Passwort nur im Passwortmanager der Admins liegt. Zugriff überwacht (Objektzugriffs-Auditing). SHA-256 je Paket in `package.json`. |
| Manipulierte package.json samt passendem Hash | Optional: Hash-Manifest `Config\manifest.json` mit Authenticode signieren (Code-Signing-Zertifikat aus interner PKI). Agent prüft Signatur und Thumbprint gegen einen lokal hinterlegten Wert. Empfohlen ab Phase 2. |
| Kompromittierter Client schreibt in fremde Statusdateien | Alle Clients teilen sich swdist-client, daher gelten Statusdaten als unzuverlässig: Sie werden nur angezeigt, nie ausgeführt. Optional ein Konto je Client. |
| Benutzer schleust über Self-Service Befehle ein | Queue-Aufträge enthalten nur Paket-ID und Aktion, Abgleich mit Freigabeliste (siehe Self-Service). |
| Agent-Code wird auf dem Client verändert | Agent liegt unter ProgramData mit Schreibrechten nur für SYSTEM und Administratoren. Selbst-Update nur mit Hash- bzw. Signaturprüfung. |
| Abfangen oder Ändern im Netz | SMB-Signierung erzwingen, SMB 3 mit Verschlüsselung am Share, SMB1 deaktiviert. |
| Skripte aus dem Netz ausgeführt | Pakete laufen immer aus dem lokalen Cache. ExecutionPolicy AllSigned ist möglich, wenn Agent und Pakete signiert werden; sonst RemoteSigned und Aufruf mit `-ExecutionPolicy Bypass` nur für den Task. |

### Anmeldedaten ohne Domäne

| Bedrohung | Maßnahme |
| --- | --- |
| Lokaler Admin liest `share.cred` aus und erhält swdist-client | Akzeptiertes Restrisiko: Das Konto kann nichts verändern außer Statusdateien. Pakete enthalten keine Geheimnisse. |
| Passwort von swdist-client muss gewechselt werden | Neues Passwort zuerst zusätzlich gültig machen geht bei lokalen Konten nicht. Daher: zweites Konto swdist-client2 anlegen, per Agent-Update verteilen, altes Konto nach Umstellung aller Clients sperren. |
| Passwort im Onboarding-Skript | Skript fragt das Passwort interaktiv ab oder bekommt es als Parameter; nie im Skript auf dem Share speichern. |

Ausbaustufe für Phase 4: Jeder Client erzeugt beim Onboarding ein eigenes Schlüsselpaar im Zertifikatsspeicher des Computers (nicht exportierbar) und meldet den öffentlichen Schlüssel über `Inbox\register\`. Das Admin-Modul kann neue Anmeldedaten dann pro Client verschlüsselt im Repository ablegen, und ein Passwortwechsel läuft ohne Eingriff am Client.

### Zusätzliche Empfehlungen

- Admin-Arbeit an Paketen auf einem eigenen Admin-Rechner, nicht auf dem Fileserver.
- Snapshots oder Schattenkopien auf dem Share-Volume, damit sich eine fehlerhafte Veröffentlichung schnell zurücknehmen lässt.
- Antivirus-Ausnahmen nur für den Cache-Ordner prüfen, nicht pauschal setzen. Moderne EDR-Lösungen schätzen PowerShell aus SYSTEM-Tasks gern als verdächtig ein, daher früh im Pilot testen.

## Reporting und Monitoring

Jeder Client schreibt am Ende jedes Laufs eine einzige Statusdatei `Inbox\status\<HOSTNAME>.json`. Ein Admin-Cmdlet liest alle Dateien ein und baut daraus die Gesamtsicht. Eine Datenbank ist bei bis zu 250 Clients nicht nötig: 250 Dateien zu je ca. 5 KB lassen sich in wenigen Sekunden auswerten.

```json
{
  "hostname": "PC-0142",
  "agentVersion": "1.0.3",
  "lastRun": "2026-12-13T14:02:11+01:00",
  "lastRunResult": "Success",
  "ring": 2,
  "categories": ["Alle", "Buchhaltung", "Notebooks"],
  "os": { "caption": "Windows 11 Pro", "build": 26100 },
  "pendingReboot": false,
  "packages": [
    { "id": "7zip", "version": "24.09", "intent": "Required", "state": "Installed", "lastAction": "2026-12-12T22:14" },
    { "id": "datev", "version": "18.1", "intent": "Required", "state": "Failed", "exitCode": 60001, "attempts": 3, "log": "logs/PC-0142/datev_18.1_Install.log" }
  ]
}
```

### Auswertungen (Admin-Modul)

| Cmdlet | Liefert |
| --- | --- |
| `Get-SWDistClientStatus` | Liste aller Clients mit letztem Lauf, Ring, Fehleranzahl |
| `Get-SWDistPackageCompliance -Package 7zip` | je Ring: installiert, ausstehend, fehlgeschlagen, nicht zuständig |
| `Get-SWDistStaleClients -Days 7` | Clients, die sich länger nicht gemeldet haben |
| `Export-SWDistReport` | HTML-Bericht für den täglichen Blick oder als Mail-Anhang |

### Wichtige Kennzahlen

- **Erfolgsquote je Paketversion und Ring.** Entscheidet, ob der nächste Ring freigegeben oder `halted` gesetzt wird.
- **Stale Clients.** Ein Client ohne Meldung ist entweder aus oder hat einen kaputten Agenten. Beides fällt sonst niemandem auf.
- **DetectionMismatch.** Zeigt fehlerhafte Detection-Regeln.
- **Pending Reboot.** Viele offene Neustarts blockieren spätere Installationen.

Optional kann ein nächtlicher Task auf dem Admin-Rechner den HTML-Bericht erzeugen und per Mail versenden oder Kennzahlen an ein vorhandenes Monitoring (z. B. Home Assistant, PRTG, Uptime Kuma) melden.

## Betrieb, Paket-Lifecycle und Admin-Tooling

Alle Admin-Tätigkeiten laufen über ein PowerShell-Modul `SWDist.Admin`. Kein Admin bearbeitet JSON-Dateien auf dem Share von Hand: Das Modul validiert gegen ein JSON-Schema, schreibt atomar (temporäre Datei, dann umbenennen) und legt vor jeder Änderung eine Kopie in `Admin\History\` ab.

### Lebenszyklus eines Pakets

1. **Erstellen:** `New-SWDistPackage -Id 7zip -Version 24.09` legt in `Admin\Staging\` ein PSADT-v4-Template (`New-ADTTemplate`) plus vorausgefülltes `package.json` an.
2. **Bauen und lokal testen:** Paket in einer Test-VM direkt mit `Invoke-AppDeployToolkit.exe` prüfen, dann `Test-SWDistPackage` (prüft Schema, Detection vor und nach der Installation, Uninstall, Exit-Codes).
3. **Veröffentlichen:** `Publish-SWDistPackage` packt das ZIP, berechnet den Hash, kopiert nach `Repository\Packages\` und aktualisiert den Katalog. Noch keine Zuweisung.
4. **Zuweisen:** `Add-SWDistAssignment -Package 7zip -Version 24.09 -Category Alle -Intent Required -Deadline …` setzt `publishedAt` auf heute. Ab jetzt läuft die Ring-Uhr.
5. **Beobachten:** Kennzahlen für Ring 0 und 1 prüfen. Bei Problemen `Suspend-SWDistAssignment` (setzt `halted`).
6. **Ablösen:** Neue Version veröffentlichen und zuweisen. Die alte Zuweisung bleibt, bis die neue in allen Ringen freigegeben ist.
7. **Aufräumen:** `Remove-SWDistPackageVersion` löscht alte Versionen, sobald kein Client sie mehr meldet. Mindestens die Vorversion behalten (Rollback).

### Rollback

Ein echter Rollback ist bei Software oft nicht möglich, weil Installer Downgrades verweigern. Praktikabel ist: Rollout anhalten (`halted`), betroffene Clients über die Uninstall-Zuweisung der neuen Version bereinigen, dann die Vorversion erneut als Required zuweisen. Das muss pro Paket im Test einmal durchgespielt werden.

### Einrichtung eines Clients (Onboarding)

Ohne AD gibt es keine GPO, daher läuft das Onboarding über ein Skript `Install-SWDistAgent.ps1`. Es kopiert den Agenten nach ProgramData, erzeugt die ClientId, speichert die Anmeldedaten verschlüsselt, registriert den geplanten Task mit der Sicherheitsbeschreibung für Self-Service, legt die Startmenü-Verknüpfung an und schreibt die Anmeldung nach `Inbox\register\`.

| Weg | Wann |
| --- | --- |
| Manuell als Admin vom Share oder USB-Stick | Bestandsgeräte, wenige Clients |
| Bereitstellungspaket (PPKG, Windows Configuration Designer) | Neugeräte: Paket enthält Skript und Parameter, läuft bei der Einrichtung |
| Intune-Plattformskript oder Win32-App | Entra-joined Clients (siehe Variante Entra-joined) |

Entfernen: `Uninstall-SWDistAgent.ps1` entfernt Task, Agent, Anmeldedaten und Cache, lässt installierte Software unberührt.

### PSADT-Versionspflege

Jedes Paket bringt sein eigenes PSADT-Modul im Paketordner mit, wie von `New-ADTTemplate` angelegt. Das entkoppelt Pakete voneinander: Ein PSADT-Update betrifft nur neu gebaute Pakete. Ein gemeinsames Modul unter `Toolkit\` spart Platz, koppelt aber alle Pakete an eine Version. Empfehlung: pro Paket mitliefern und `psadtVersion` in `package.json` führen, damit das Reporting zeigt, welche Pakete noch auf alten Versionen stehen.

## Variante: Entra-joined Clients

Entra-joined Clients laufen mit derselben Architektur wie Workgroup-Clients. Gegenüber einem Fileserver ohne AD haben auch sie keine Maschinenidentität, also meldet sich der Agent ebenfalls mit swdist-client an. Anders sind nur die Verteilung des Agenten und die Herkunft der Kategorien.

| Thema | Workgroup | Entra-joined |
| --- | --- | --- |
| Anmeldung am Share | swdist-client, DPAPI-verschlüsselt | gleich |
| Onboarding | Skript manuell oder per Bereitstellungspaket | Intune: Agent als Win32-App (selbst ein PSADT-Paket) |
| Ring und Kategorien | Client-Register, lokale Tags | zusätzlich Tags aus Entra-Gruppen: je Gruppe ein Intune-Skript, das `HKLM:\SOFTWARE\SWDist\Tags` setzt |
| Clients außerhalb des Netzes | nur per VPN | VPN oder SMB über QUIC (Windows Server 2025, Serverzertifikat nötig) |
| Self-Service | Katalog-App | Katalog-App oder Intune-Unternehmensportal |

Die Anmeldedaten für swdist-client kommen bei Entra-joined Clients mit der Intune-App. Damit sind sie für Intune-Admins sichtbar, was vertretbar ist, weil es dieselben Admins sind und das Konto nur lesen darf. Das Passwort darf aber in keinem Log landen (PSADT-Log, Intune-Management-Extension-Log).

### Abgrenzung zu Intune

Wenn die Clients Entra-joined sind, sind sie meist auch in Intune registriert (enthalten z. B. in Microsoft 365 Business Premium). Intune deckt mit Win32-Apps den Großteil dieses Frameworks bereits ab: Pull durch die Intune Management Extension, Ringe über Gruppen, Pflicht-, verfügbare und Deinstallations-Zuweisungen, Self-Service über das Unternehmensportal und Reporting. PSADT-v4-Pakete laufen dort unverändert.

Das eigene Framework lohnt sich für Entra-joined Clients nur, wenn keine Intune-Lizenz vorhanden ist, große Pakete schnell aus dem LAN kommen sollen oder Workgroup- und Entra-Clients einheitlich verwaltet werden sollen. Gibt es Intune, ist ein Mischbetrieb sinnvoll: dieselben PSADT-Pakete, für Workgroup-Clients über den Share, für Entra-Clients über Intune. Das Admin-Modul kann dann aus `package.json` zusätzlich die Intune-Detection-Regel erzeugen.

## Risiken, Grenzen und offene Entscheidungen

| Risiko | Auswirkung | Gegenmaßnahme |
| --- | --- | --- |
| Share nicht erreichbar (Ausfall, Notebook unterwegs) | Keine neuen Installationen, Self-Service eingeschränkt | Agent arbeitet mit gecachter Config weiter, holt nach. Später optional HTTPS-Spiegel (siehe Roadmap). |
| Fehlerhafte Detection | Installation bei jedem Lauf oder fehlende Software bleibt unbemerkt | `Test-SWDistPackage` als Pflicht vor Veröffentlichung, DetectionMismatch im Reporting |
| Verhalten von DeployMode Auto ändert sich mit PSADT 4.2 | Pakete laufen unerwartet still oder interaktiv | PSADT-Version je Paket festhalten, 4.2 erst nach Test in Ring 0 einsetzen; ggf. `NoProcessDetection` setzen |
| Gleichzeitiger Ansturm nach Veröffentlichung großer Pakete | Fileserver und Netz ausgelastet | Zufällige Verzögerung im Task, Ringe staffeln die Last, Pakete über 1 GB nur im Wartungsfenster |
| Admin bearbeitet JSON von Hand | Syntaxfehler legt alle Clients lahm | Nur über Admin-Modul; Agent verwirft ungültige Config und nutzt die letzte gültige |
| Schreibrechte auf Repository zu weit gefasst | Codeausführung als SYSTEM auf allen Clients | Kleine Admin-Gruppe, Auditing, später signiertes Manifest |
| EDR blockiert PowerShell aus SYSTEM-Task | Agent läuft nicht | Im Pilot testen, Agent signieren, ggf. Ausnahme für signierten Agenten |
| Eigenentwicklung muss gepflegt werden | Abhängigkeit von einer Person | Code in Git, Pester-Tests, kurze Betriebsdoku; Pakete bleiben Standard-PSADT und damit portabel |
| Microsoft schaltet Netzwerk-NTLM standardmäßig ab (künftige Windows-Hauptversion, noch ohne Datum) | SMB-Anmeldung mit lokalen Konten ohne Domäne schlägt fehl | NTLM-Auditing auf dem Fileserver aktivieren, Local KDC nach Verfügbarkeit testen, NTLM notfalls per Richtlinie gezielt wieder zulassen. Langfristig HTTPS-Quelle als Alternative zum Share vorsehen. |
| Gemeinsames Konto swdist-client wird von einem Client entwendet | Lesezugriff auf alle Pakete, gefälschte Statusdateien | Keine Geheimnisse in Paketen, Inbox nur zur Anzeige, Passwortwechsel über zweites Konto |
| Doppelte Hostnamen in der Workgroup | Falsche Zuordnung von Ring und Kategorien | ClientId (GUID) als Schlüssel im Client-Register, Hostname nur zur Anzeige |

### Bewusste Grenzen

- Kein Echtzeit-Push: Eine dringende Installation dauert bis zum nächsten Lauf (bis 2,5 h) oder wird per Fernauslösung des Tasks beschleunigt.
- Kein Bandbreiten-Management und kein Peer-to-Peer. Bei mehreren Standorten mit schwacher Leitung braucht jeder Standort einen eigenen Share (DFS-N/DFS-R).
- Kein Ersatz für Windows Update oder Treiberverwaltung.

### Offene Entscheidungen

- [ ] Fileserver: Windows Server, NAS oder Windows-PC? Bestimmt, wie genau sich die Inbox-Rechte abbilden lassen.
- [ ] Anzahl Clients und Standorte, damit Intervalle und Ringgrößen passen. Wie viele davon sind Workgroup, wie viele Entra-joined, und gibt es Intune-Lizenzen?
- [ ] Wartungsfenster für Pflichtinstallationen (z. B. werktags 12–13 Uhr und ab 18 Uhr)?
- [ ] Neustart-Richtlinie: nur fragen, nach Frist erzwingen oder nie erzwingen?
- [ ] Code-Signing-Zertifikat vorhanden (interne PKI) oder Signierung erst in Phase 2?
- [ ] Self-Service-Oberfläche: WPF in PowerShell (keine Abhängigkeiten) oder kleine .NET-App (schöner, aber Build-Kette nötig)?
- [ ] Statt eigenem Agenten auf ein bestehendes Projekt aufsetzen? Vor dem Bau kurz prüfen, ob es inzwischen ein gepflegtes Open-Source-Projekt mit diesem Ansatz gibt.

## Roadmap

_(Diagramm „Umsetzungsphasen: 4 Phasen, 3 Gates“ nur im Claude Doc.)_

Jede Phase endet mit einem Gate, das im echten Betrieb erfüllt sein muss, bevor die nächste beginnt. Phase 1 ist allein schon nutzbar: Pflichtsoftware wird verteilt und gemeldet. Zeitschätzungen fehlen bewusst, bis die offenen Entscheidungen geklärt sind.
