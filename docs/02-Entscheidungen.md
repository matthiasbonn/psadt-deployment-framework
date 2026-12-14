# Entscheidungen, Abweichungen und Risiken

Hier steht alles, was beim Bau des PoC bewusst anders entschieden wurde als im [Architekturkonzept](01-Architekturkonzept.md), und die Risiken, die der PoC-Test klären muss. Neue Entscheidungen unten anhängen, mit Datum.

## Grundentscheidungen (13.12.2026)

| Thema | Entscheidung |
| --- | --- |
| Zentrale Ablage | SMB-Share, keine Datenbank, kein Server-Dienst |
| Paketformat | unveränderte PSADT-v4-Pakete plus `package.json`; Basis PSADT 4.1.x (aktuell 4.1.8) |
| Verzeichnisdienst | kein AD: Workgroup-Clients, alternativ Entra-joined |
| Share-Zugriff | lokale Fileserver-Konten `swdist-client` (lesen + Inbox schreiben) und `swdist-admin` |
| Vorgehen | erst Konzept, dann PoC 0.1.0, Test auf echter Hardware nach [Testplan](03-PoC-Testplan.md) |

## Abweichungen des PoC vom Konzept

| Konzept | PoC | Grund |
| --- | --- | --- |
| Passwort per `Export-Clixml` im SYSTEM-Kontext | DPAPI mit Bereich LocalMachine, Datei nur für SYSTEM/Admins lesbar | Das Onboarding läuft als Admin, nicht als SYSTEM. Schutzniveau gleich, weil lokale Admins die Datei ohnehin lesen können |
| `Inbox\status\<HOSTNAME>.json` | `Inbox\status\<ClientId>.json` | Doppelte Hostnamen in der Workgroup überschreiben sich sonst |
| Paketordner `<Version>` | `<Version>-r<Revision>` | Korrekturen ohne Überschreiben |
| UninstallEntry-Detection über `Get-ADTApplication` | eigene Registry-Abfrage | Agent braucht kein PSADT-Modul |
| Self-Service per Ereignis-Trigger | `schtasks /Run` mit freigegebener Task-Sicherheitsbeschreibung | einfacher, keine Event-Quelle nötig |

## Entscheidungen in 0.2.0 (14.12.2026)

| Thema | Entscheidung | Grund |
| --- | --- | --- |
| Log-Upload | Agent lädt Logs nur noch nach Aktionen oder Fehlern in `Inbox\logs` | Vorher ging bei jedem Lauf (alle 2 h) das komplette Agent-Log (bis 2 MB) je Client über das Netz |
| Wartungsfenster | `end < start` heißt Fenster über Mitternacht; `days` gilt für den Starttag | Nachtfenster wie 22:00 bis 06:00 sind in kleinen Umgebungen üblich |
| PSADT-Logpfad | `New-SWDistPackage` setzt `Toolkit.LogPath` **und** `MSI.LogPath` | In 4.1 steht der MSI-Abschnitt zuerst; vorher wurde nur `MSI.LogPath` umgebogen |
| `Inbox\requests` | entfernt | wurde nirgends benutzt; Self-Service läuft über die lokale `Queue\` |
| PSADT 4.2 | vorerst nicht; 4.1.8 bleibt Basis | 4.2 ist noch RC und ändert das Verhalten von `DeployMode Auto` (siehe Risiken) |

## Entscheidungen in 0.3.0 (14.12.2026)

| Thema | Entscheidung | Grund |
| --- | --- | --- |
| Zwei Frameworks | SWDist ist der Kern, das Tierheim-Framework wird übernommen (Entscheidung Matthias) | ein Framework statt zwei; SWDist deckt Self-Service, Zeit-Ringe und Betrieb ohne AD ab |
| PSADT-Bootstrap | zentral unter `Repository\Bootstrap\<id>`, je Paket per Id + SHA-256 gebunden, unveränderlich | Toolkit nicht 70-mal kopieren; ein Paket läuft immer mit dem Bootstrap, mit dem es getestet wurde |
| Client-Pins | Pin = feste Version für einen Client, unabhängig vom Ring; Notbremse gilt weiter | aus dem Tierheim-Framework; Notbremse muss immer greifen |
| Blocklisten | `blockedPackages` je Client wirkt wie Excluded | einfacher Ausschluss ohne eigene Kategorie |
| Preflight | `requireACPower`, `requireNoPendingReboot`; Nichterfüllung = später erneut, kein Fehlversuch | vorübergehende Zustände dürfen den Fehlerzähler nicht hochtreiben |
| Leerlauf-Preflight | nicht übernommen | als SYSTEM misst `GetLastInputInfo` Sitzung 0, nicht den Benutzer |
| Tierheim-Ringe | Import als `ringOverrides` ohne `publishedAt` | bildet „Version je Ring, manuell hochschieben“ exakt ab |
| Automatischer Neustart (Matthias, 14.12.2026) | eingebaut, in der Share-Vorlage an: nach 3010 plant der Agent `shutdown /r` mit 5 Min. Vorwarnung, nur im Wartungsfenster, höchstens einmal je ausstehendem Neustart; je Client `Set-SWDistClient -AutomaticReboot On/Off/Default` | ersetzt Tierheim `rebootPolicy`; ohne Wartungsfenster kein automatischer Neustart, damit niemand mitten in der Arbeit neu startet |
| Ein gültiger Stand (Matthias, 14.12.2026) | Das Git-Repo `psadt-deployment-framework` ist der einzige gültige Stand: SWDist-Code + Pakete unter `packages/` + Bootstrap unter `bootstrap/`. Alter Tierheim-Stand bleibt nur als Tag `tierheim-final`. Installer sind nicht im Git | eine Quelle statt PoC-Ordner, Tierheim-Ordner und Repo nebeneinander |
| Zeilenenden | `.gitattributes`: PowerShell-Dateien CRLF, JSON/Markdown LF; die signierten PSADT-Dateien kommen damit byte-identisch zum Original heraus | beendet die „465 geänderte Dateien“ durch CRLF/LF-Wechsel |
| Signierung (0.5.0) | eigene Detached-Signatur (`.sig`, RSA/SHA-256) über Pfad + SHA-256 + Zeitstempel statt Authenticode oder CMS; Vertrauen nur über Thumbprints in der lokalen `agent.json`; Config mit Rollback-Schutz | Authenticode gibt es nicht für JSON; CMS/SignedCms ist unter PS 5.1 und pwsh unterschiedlich verfügbar. Pinning statt PKI-Kette passt zu kleinen Umgebungen ohne CA |
| Signierung Standard | Share: Pflicht, sobald `Enable-SWDistSigning` lief. Client: Enforce, wenn bei der Installation ein Thumbprint angegeben ist, sonst Off mit Warnung im Log | Einführung über Audit möglich, ohne dass Altinstallationen sofort stehen bleiben |
| „Current“-Pakete | Bleiben als Vorlage `1.0.0`, Veröffentlichung gesperrt; feste Versionen entstehen mit `New-SWDistPackageVersion` aus dem heruntergeladenen Installer | Versionen vorab „zu raten“ würde nicht zum tatsächlich geladenen Installer passen |
| Uninstall über Ringe (Matthias, 14.12.2026, 0.5.1) | Uninstall-Zuweisungen laufen wie Required über `publishedAt` + `delayDays`, `ringOverrides` und die Notbremse `halted`. Bis zur Freigabe im Ring gelten die übrigen Zuweisungen weiter. Notfall: `-Immediate` gibt sofort für alle Ringe frei, `halted` wirkt trotzdem. Excluded und Client-Block wirken weiter sofort | ein Fehlgriff trifft zuerst nur Ring 0 und lässt sich mit der Notbremse stoppen |
| Uninstall-Detection (Matthias, 14.12.2026, 0.5.1) | Jedes Paket hat eine versionsfreie `uninstallDetection` (Uninstall-Eintrag per Regex, Marker-Schlüssel, Datei oder eigenes Skript `detect-uninstall.ps1`). Sie gilt für Uninstall-Zuweisungen und die Erfolgskontrolle danach | die Install-Detection prüft eine Mindestversion: ältere Versionen wären bei einer Deinstallation unsichtbar geblieben |
| PSADT 4.1.8 | Bootstrap auf 4.1.8 (unveränderte Release-Vorlage), alle Pakete umgestellt. 4.2 erst nach Test in Ring 0 | aktuelle stabile Version; 4.1.7-Scaffold war ebenfalls unverändert, es gingen keine Anpassungen verloren |

## Entscheidungen nach 0.5.1 (14.12.2026)

| Thema | Entscheidung | Grund |
| --- | --- | --- |
| Zielgruppe der Doku (Matthias) | zusätzlich Ehrenamtliche in kleinen NGOs ohne PSADT-Wissen: Handbuch unter `docs/handbuch/`, technische Doku bleibt | die Leute, die SWDist betreiben sollen, sind selten PSADT-Profis |
| Einstellungen per Befehl (Matthias) | Kategorien, Wartungsfenster und Ringe über Admin-Cmdlets statt JSON von Hand; Kategorie-Ids ohne Leerzeichen und Umlaute | JSON-Handarbeit plus Neu-Signieren war die größte Stolperfalle; Umlaute in Ids machen unter PS 5.1 und in Dateinamen leicht Ärger |

## Offene Entscheidungen

- **Entra + Intune Mischbetrieb:** weiterhin offen (siehe Konzept).
- **Neustart-Verschiebung durch Benutzer:** heute plant der Agent den Neustart fest (5 Min. Vorwarnung). Ein Verschieben-Dialog wäre ein Ausbau für später.
- **Installer-Ablage:** Installer sind nicht im Git. Offen, ob sie dauerhaft nur auf dem Share (`Admin\Staging`) liegen oder zusätzlich lokal neben dem Repo.

## Risiken für den PoC-Test

- Task-Start durch Standardbenutzer (`GRGX` für Authenticated Users) muss auf Windows 11 24H2/25H2 verifiziert werden.
- Inbox-Rechte "nur anlegen, nicht auflisten" funktionieren auf Windows Server sicher, auf NAS-Geräten nicht immer.
- `-WindowStyle Hidden` zeigt beim Start der Katalog-App kurz ein Konsolenfenster.
- EDR-Produkte können PowerShell aus einem SYSTEM-Task blockieren: früh im Pilot prüfen.
- Die Share-Anmeldung mit lokalen Konten läuft über NTLM(v2). Microsoft baut NTLM schrittweise ab; Entwicklung beobachten.
- Alle Clients teilen sich das Konto `swdist-client`. Ein Client, der eine fremde ClientId kennt, könnte deren Statusdatei überschreiben. Für kleine Umgebungen vertretbar, Status ist nur Anzeige.
- PSADT 4.2: `DeployMode Auto` installiert still, wenn im Paket keine Prozesse zum Schließen definiert sind (abschaltbar mit `NoProcessDetection`). Vor einem Wechsel in Ring 0 testen.
- `Compress-Archive` unter PowerShell 5.1 ist langsam und auf 2 GB begrenzt. Für große Pakete (z. B. Office, CAD) beim Veröffentlichen auf `System.IO.Compression.ZipFile` umstellen.
