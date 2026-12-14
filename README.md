# SWDist: Softwareverteilung mit PSADT v4 über einen SMB-Share

[![CI](https://github.com/matthiasbonn/psadt-deployment-framework/actions/workflows/ci.yml/badge.svg)](https://github.com/matthiasbonn/psadt-deployment-framework/actions/workflows/ci.yml)

Ein SMB-Share ist die einzige zentrale Komponente. Jeder Client holt sich per geplantem Task (SYSTEM) selbst ab, was für seinen Ring und seine Kategorien freigegeben ist, und installiert es mit PSADT v4. Kein AD, keine Datenbank, kein Server-Dienst.

Stand: **PoC 0.5.1** (14.12.2026), PowerShell 5.1, PSADT 4.1.8. Dieses Repository ist der einzige gültige Stand: Code, Doku und alle 70 Pakete aus dem früheren Tierheim-Framework (alter Stand: Tag `tierheim-final`).

**Tests:** 127 Funktionstests und 450 Konsistenzprüfungen des Paketbestands laufen überall. Dazu kommen 15 Windows-Tests ohne Mocks, davon ein Ende-zu-Ende-Lauf mit echtem PSADT und Signierung. Die CI führt alles unter Windows PowerShell 5.1 und PowerShell 7 aus. Auf einem echten Client mit SMB-Share ist der Code noch nicht gelaufen: siehe [VM-Testanleitung](docs/08-VM-Testanleitung.md) und [Testplan](docs/03-PoC-Testplan.md).

> **Sie betreuen die IT ehrenamtlich, z. B. in einem Tierheim oder Verein, und kennen PSADT kaum?** Starten Sie mit dem **[Handbuch](docs/handbuch/README.md)**. Es erklärt die Begriffe in einfachen Worten, führt Schritt für Schritt durch die Einrichtung und enthält Rezepte für den Alltag. Die Abschnitte unten sind die technische Kurzfassung.

## Wo finde ich was?

| Ich suche … | Datei |
| --- | --- |
| eine verständliche Anleitung für Einsteiger und Ehrenamtliche | [docs/handbuch/README.md](docs/handbuch/README.md) |
| das Konzept | [docs/01-Architekturkonzept.md](docs/01-Architekturkonzept.md) (lebendes Original: [Claude Doc](https://claude.ai/artifact/97ux5nnTaqQNpdjK1Aqedc)) |
| Entscheidungen, Abweichungen, Risiken | [docs/02-Entscheidungen.md](docs/02-Entscheidungen.md) |
| den Testplan | [docs/03-PoC-Testplan.md](docs/03-PoC-Testplan.md) |
| die letzte Bewertung (gut / behoben / offen) | [docs/04-Review-2026-12-14.md](docs/04-Review-2026-12-14.md) |
| die Migration der Tierheim-Pakete | [docs/06-Migration-Tierheim.md](docs/06-Migration-Tierheim.md) |
| den Vergleich mit dem lokalen Tierheim-Framework | [docs/05-Abgleich-Tierheim-Framework.md](docs/05-Abgleich-Tierheim-Framework.md) |
| was sich geändert hat | [CHANGELOG.md](CHANGELOG.md) |
| den Paketbestand und wie eine neue Version entsteht | [packages/README.md](packages/README.md) |
| die Signierung (Einrichtung, Modi, Zertifikatswechsel) | [docs/07-Signierung.md](docs/07-Signierung.md) |
| wie ich in einer VM teste | [docs/08-VM-Testanleitung.md](docs/08-VM-Testanleitung.md) |
| ein Paket bauen | [examples/packages/README.md](examples/packages/README.md) |

## Inhalt

| Pfad | Inhalt |
| --- | --- |
| `src/SWDist.Agent/` | Agent-Modul. `Private/Targeting.ps1` und `Private/Planning.ps1` sind reine Logik (testbar), `Private/Platform.ps1` die Windows-Teile, `Public/Invoke-SWDistAgent.ps1` der Ablauf eines Laufs |
| `src/Start-SWDistAgent.ps1` | Einstieg für den geplanten Task, `-PlanOnly` für Trockenläufe |
| `src/SelfService/SWDist.Catalog.ps1` | Software-Katalog (WPF, Benutzerkontext) |
| `src/SWDist.Admin/` | Admin-Modul: Pakete, Bootstrap, Zuweisungen, Client-Register, Einstellungen (`Settings.ps1`: Kategorien, Wartungsfenster, Ringe), Vorschau, Reporting (inkl. HTML); `Tierheim.ps1` = Übernahme aus dem Tierheim-Framework |
| `packages/<id>/<version>/` | Paketbestand (70 Pakete): `package.json`, `detect.ps1`, `Source\` mit PSADT-Skript und SupportFiles. Installer nicht im Git |
| `bootstrap/psadt-4.1.8/` | Zentraler PSADT-Bootstrap (unveränderte PSADT-4.1.8-Vorlage: Toolkit, Assets, Config, Strings), einmal für alle Pakete |
| `migration/tierheim/` | Alter `catalog.json` und Client-Beispiel, nur für die einmalige Übernahme |
| `setup/` | `Initialize-SWDistFileServer.ps1`, `Install-SWDistAgent.ps1`, `Uninstall-SWDistAgent.ps1` |
| `share-template/` | Ordnerstruktur und Standard-Config des Shares |
| `examples/packages/` | Beispiel-`package.json` (7-Zip) und PSADT-Konvention für Deadlines |
| `tests/` | Pester-5-Tests, Start mit `tests/Invoke-SWDistTests.ps1` (`-E2E` in einer VM); `tests/Windows` = Tests ohne Mocks; `tests/fixtures` = Tierheim-Beispielpakete und das E2E-Testpaket |
| `.github/workflows/ci.yml`, `PSScriptAnalyzerSettings.psd1` | CI: Analyse, Tests unter PS 5.1 und 7 (Windows) und Linux |
| `docs/` | Konzept, Entscheidungen, Testplan, Review; `docs/handbuch/` = Handbuch für Einsteiger und Ehrenamtliche |

## Schnellstart im Testlabor

```powershell
# 1. Fileserver (Windows Server oder Win11-PC als Notlösung), als Admin
.\setup\Initialize-SWDistFileServer.ps1 -Path D:\SWDist -ShareName 'SWDist$' -Harden

# 2. Admin-PC
Import-Module .\src\SWDist.Admin\SWDist.Admin.psd1
Set-SWDistShare -Path \\FS01\SWDist$
$cert = New-SWDistSigningCertificate -PfxPath E:\Tresor\swdist-signing.pfx          # einmalig, PFX offline sichern
Enable-SWDistSigning -Thumbprint $cert.Thumbprint                                    # ab jetzt signiert jeder Admin-Befehl
Publish-SWDistBootstrap -Path .\bootstrap\psadt-4.1.8 -Id psadt-4.1.8             # einmal je PSADT-Version
#    Installer nach packages\7zip\25.01\Source\Files legen, Paket in einer VM testen, dann:
Publish-SWDistPackage -Path .\packages\7zip\25.01
Add-SWDistAssignment -Package 7zip -Version 25.01 -Category Alle -Intent Required
#    Ring 2 vorziehen oder Deadline ändern: Set-SWDistAssignment -Package 7zip -Version 25.01 -Category Alle -RingOverrides @{ 2 = (Get-Date) }
#    Neues Paket von Grund auf: New-SWDistPackage (braucht das PSAppDeployToolkit-Modul)

# 3. Client, als Admin (Repository-Kopie z. B. per USB oder vom Share)
.\setup\Install-SWDistAgent.ps1 -SharePath \\FS01\SWDist$ -ShareUser FS01\swdist-client -TrustedThumbprint <Thumbprint> -StartNow

# 4. Admin-PC: neuen Client einordnen und Ergebnis ansehen
Get-SWDistPendingClient | Approve-SWDistClient -Ring 0 -Category Alle
Get-SWDistTargetPreview -Hostname PC-TEST01
Get-SWDistClientStatus | Format-Table
```

Trockenlauf auf einem Client: `powershell -ExecutionPolicy Bypass -File C:\ProgramData\SWDist\Agent\Start-SWDistAgent.ps1 -PlanOnly`. Log im CMTrace-Format: `C:\ProgramData\SWDist\Logs\SWDistAgent.log`.

## Was der PoC kann

- **Pull:** Task bei Start (+5 Min.), bei Anmeldung (+2 Min.), alle 2 h mit bis zu 30 Min. Zufallsverzögerung, plus Start durch die Katalog-App. Mutex gegen Parallelläufe.
- **Ringe 0 bis 3:** Freigabe ab `publishedAt + delayDays`, `delayDays: null` = nur manuell, `ringOverrides`, Notbremse `halted` (Vorversion bleibt gültig).
- **Kategorien:** Register, All, Hostname, Chassis, Hardware, OS, Tag. Unbekannte Clients bekommen die Defaults oder im strikten Modus nichts.
- **Intents und Konflikte:** Excluded > Uninstall > Required > Available, höchste freigegebene Version gewinnt.
- **Ausführung:** SHA-256-geprüfter lokaler Cache, PSADT aus dem Cache, Exit-Code-Auswertung (0, 3010, 1602, 1618, 60000+), Detection danach (DetectionMismatch), Wiederholung nach 2/8/24 h, max. 5 Versuche je Revision.
- **Wartungsfenster und Deadline:** Pflicht nur im Fenster (auch über Mitternacht), nach der Deadline sofort und ohne Verschieben (`SWDIST_NODEFER=1`).
- **Abhängigkeiten und Supersedence:** Reihenfolge nach `dependencies`, fehlende blockieren; `supersedes` mit `action: Uninstall` entfernt die Vorversion.
- **Self-Service:** Auftrag in `Queue\`, Agent prüft (nur ID + Aktion, nur Available, Uninstall nur für selbst Installiertes, 10 Aufträge/h), Benutzer wird aus dem Dateibesitzer ermittelt.
- **Zentraler PSADT-Bootstrap:** Pakete bringen nur ihr Skript, Files und SupportFiles mit; Toolkit kommt hash-geprüft aus `Repository\Bootstrap`.
- **Automatischer Neustart:** wenn eine SWDist-Installation einen Neustart verlangt (3010), plant der Agent `shutdown /r` mit Vorwarnung, standardmäßig nur im Wartungsfenster (`framework.json` → `reboot`, je Client `Set-SWDistClient -AutomaticReboot On|Off|Default`).
- **Signierung:** Config, Katalog und `package.json` werden beim Schreiben signiert. Der Agent prüft gegen lokal hinterlegte Thumbprints (Off/Audit/Enforce) und lehnt ältere Stände ab ([Details](docs/07-Signierung.md)).
- **Pins und Blocklisten je Client**, **Preflight** (Akku, ausstehender Neustart).
- **Einstellungen per Befehl:** Kategorien (`Get-/Add-/Set-/Remove-SWDistCategory`, Umbenennen stellt Zuweisungen und Clients mit um), Wartungsfenster (`Get-/Add-/Remove-SWDistMaintenanceWindow`, deutsche Tagesnamen) und Ringe (`Get-/Set-SWDistRing`). Kein JSON von Hand, jede Änderung wird gesichert und signiert.
- **Reporting:** `Inbox\status\<ClientId>.json`, Logs (nur nach Aktionen oder Fehlern), Selbstanmeldung. Admin-Cmdlets für Status, Compliance je Ring, Stale Clients, HTML-Bericht (`New-SWDistStatusReport`).
- **Offline:** letzte gültige Config aus dem Cache, kaputte Config auf dem Share legt keinen Client lahm.

## Bewusst nicht im PoC

Selbst-Update des Agenten (`Agent\current.json`), AdminWeb, Genehmigungsworkflow (`approval`), interaktiver Neustart-Dialog (Benutzer kann den geplanten Neustart nicht verschieben), Offline-Installation aus dem Cache, Icons im Katalog, JSON-Schema-Dateien (stattdessen Prüfung in `Test-SWDistPackageDefinition`).

## Abweichungen und Risiken

Abweichungen vom Konzept, offene Entscheidungen und die Risiken für den PoC-Test stehen in [docs/02-Entscheidungen.md](docs/02-Entscheidungen.md).
