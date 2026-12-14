# SWDist: Softwareverteilung mit PSADT v4 über einen SMB-Share

Ein SMB-Share ist die einzige zentrale Komponente. Jeder Client holt sich per geplantem Task (SYSTEM) selbst ab, was für seinen Ring und seine Kategorien freigegeben ist, und installiert es mit PSADT v4. Kein AD, keine Datenbank, kein Server-Dienst.

Stand: **PoC 0.4.0** (14.12.2026), PowerShell 5.1, PSADT 4.1.x. Dieses Repository ist der einzige gültige Stand: Code, Doku und alle 70 Pakete aus dem früheren Tierheim-Framework (alter Stand: Tag `tierheim-final`). 86 Pester-Tests grün (Logik, Admin-Ablauf, kompletter Agent-Lauf mit gemockten Windows-Teilen). Auf echter Windows-Hardware ist der Code noch nicht gelaufen: Das ist der nächste Schritt, siehe [Testplan](docs/03-PoC-Testplan.md).

## Wo finde ich was?

| Ich suche … | Datei |
| --- | --- |
| das Konzept | [docs/01-Architekturkonzept.md](docs/01-Architekturkonzept.md) (lebendes Original: [Claude Doc](https://claude.ai/artifact/97ux5nnTaqQNpdjK1Aqedc)) |
| Entscheidungen, Abweichungen, Risiken | [docs/02-Entscheidungen.md](docs/02-Entscheidungen.md) |
| den Testplan | [docs/03-PoC-Testplan.md](docs/03-PoC-Testplan.md) |
| die letzte Bewertung (gut / behoben / offen) | [docs/04-Review-2026-12-14.md](docs/04-Review-2026-12-14.md) |
| die Migration der Tierheim-Pakete | [docs/06-Migration-Tierheim.md](docs/06-Migration-Tierheim.md) |
| den Vergleich mit dem lokalen Tierheim-Framework | [docs/05-Abgleich-Tierheim-Framework.md](docs/05-Abgleich-Tierheim-Framework.md) |
| was sich geändert hat | [CHANGELOG.md](CHANGELOG.md) |
| den Paketbestand | [packages/README.md](packages/README.md) |
| ein Paket bauen | [examples/packages/README.md](examples/packages/README.md) |

## Inhalt

| Pfad | Inhalt |
| --- | --- |
| `src/SWDist.Agent/` | Agent-Modul. `Private/Targeting.ps1` und `Private/Planning.ps1` sind reine Logik (testbar), `Private/Platform.ps1` die Windows-Teile, `Public/Invoke-SWDistAgent.ps1` der Ablauf eines Laufs |
| `src/Start-SWDistAgent.ps1` | Einstieg für den geplanten Task, `-PlanOnly` für Trockenläufe |
| `src/SelfService/SWDist.Catalog.ps1` | Software-Katalog (WPF, Benutzerkontext) |
| `src/SWDist.Admin/` | Admin-Modul: Pakete, Bootstrap, Zuweisungen, Client-Register, Vorschau, Reporting (inkl. HTML); `Tierheim.ps1` = Übernahme aus dem Tierheim-Framework |
| `packages/<id>/<version>/` | Paketbestand (70 Pakete): `package.json`, `detect.ps1`, `Source\` mit PSADT-Skript und SupportFiles. Installer nicht im Git |
| `bootstrap/psadt-4.1.7/` | Zentraler PSADT-Bootstrap (Toolkit, Assets, Config, Strings), einmal für alle Pakete |
| `migration/tierheim/` | Alter `catalog.json` und Client-Beispiel, nur für die einmalige Übernahme |
| `setup/` | `Initialize-SWDistFileServer.ps1`, `Install-SWDistAgent.ps1`, `Uninstall-SWDistAgent.ps1` |
| `share-template/` | Ordnerstruktur und Standard-Config des Shares |
| `examples/packages/` | Beispiel-`package.json` (7-Zip) und PSADT-Konvention für Deadlines |
| `tests/` | Pester-5-Tests, Start mit `tests/Invoke-SWDistTests.ps1`; `tests/fixtures/Tierheim` = echte Tierheim-Beispielpakete ohne Installer |
| `docs/` | Konzept, Entscheidungen, Testplan, Review |

## Schnellstart im Testlabor

```powershell
# 1. Fileserver (Windows Server oder Win11-PC als Notlösung), als Admin
.\setup\Initialize-SWDistFileServer.ps1 -Path D:\SWDist -ShareName 'SWDist$' -Harden

# 2. Admin-PC
Import-Module .\src\SWDist.Admin\SWDist.Admin.psd1
Set-SWDistShare -Path \\FS01\SWDist$
Publish-SWDistBootstrap -Path .\bootstrap\psadt-4.1.7 -Id psadt-4.1.7             # einmal je PSADT-Version
#    Installer nach packages\7zip\25.01\Source\Files legen, Paket in einer VM testen, dann:
Publish-SWDistPackage -Path .\packages\7zip\25.01
Add-SWDistAssignment -Package 7zip -Version 25.01 -Category Alle -Intent Required
#    Ring 2 vorziehen oder Deadline ändern: Set-SWDistAssignment -Package 7zip -Version 25.01 -Category Alle -RingOverrides @{ 2 = (Get-Date) }
#    Neues Paket von Grund auf: New-SWDistPackage (braucht das PSAppDeployToolkit-Modul)

# 3. Client, als Admin (Repository-Kopie z. B. per USB oder vom Share)
.\setup\Install-SWDistAgent.ps1 -SharePath \\FS01\SWDist$ -ShareUser FS01\swdist-client -StartNow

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
- **Pins und Blocklisten je Client**, **Preflight** (Akku, ausstehender Neustart).
- **Reporting:** `Inbox\status\<ClientId>.json`, Logs (nur nach Aktionen oder Fehlern), Selbstanmeldung. Admin-Cmdlets für Status, Compliance je Ring, Stale Clients, HTML-Bericht (`New-SWDistStatusReport`).
- **Offline:** letzte gültige Config aus dem Cache, kaputte Config auf dem Share legt keinen Client lahm.

## Bewusst nicht im PoC

Selbst-Update des Agenten (`Agent\current.json`), Signaturprüfung eines Manifests, AdminWeb, Genehmigungsworkflow (`approval`), interaktiver Neustart-Dialog (Benutzer kann den geplanten Neustart nicht verschieben), Offline-Installation aus dem Cache, Icons im Katalog, JSON-Schema-Dateien (stattdessen Prüfung in `Test-SWDistPackageDefinition`).

## Abweichungen und Risiken

Abweichungen vom Konzept, offene Entscheidungen und die Risiken für den PoC-Test stehen in [docs/02-Entscheidungen.md](docs/02-Entscheidungen.md).
