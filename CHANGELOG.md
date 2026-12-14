# Changelog

## 0.4.0 (14.12.2026)

Ein gültiger Stand: Das Repository `psadt-deployment-framework` enthält jetzt SWDist samt Paketbestand. Der alte Tierheim-Stand bleibt als Tag `tierheim-final` erreichbar.

**Neu**
- Automatischer Neustart: Nach einer Installation mit 3010 plant der Agent `shutdown /r` mit Vorwarnung (Standard 5 Min.), nur im Wartungsfenster und nur einmal je ausstehendem Neustart. Einstellung in `framework.json` → `reboot` (`automatic`, `onlyInMaintenanceWindow`, `delayMinutes`, `message`), je Client `Set-SWDistClient -AutomaticReboot On|Off|Default`.
- `packages/`: alle 70 Tierheim-Pakete, konvertiert ins SWDist-Format (`package.json`, `detect.ps1`, `Source\`), Herkunft in `origin`.
- `bootstrap/psadt-4.1.7/`: zentraler PSADT-Bootstrap (vorher `Framework/Bootstrap/PackageScaffold`).
- `migration/tierheim/`: alter `catalog.json` für `Import-SWDistTierheimCatalog`.
- `.gitattributes` (PowerShell CRLF, JSON/Markdown LF, Bootstrap unverändert) und neue `.gitignore` (nur Installer-Binaries ausgeschlossen, SupportFiles-Skripte bleiben drin).

**Entfernt** (im Tag `tierheim-final` erhalten)
- Bereichsordner `00-Baseline` … `13-Governance`, `12-Tierheim/Framework` (alter Agent, AdminWeb), `Framework/`, alte Doku und Wiki-Quellen.

**Korrigiert**
- 7-Zip: Paketversion 25.01 statt 1.0.0/23.01 (Skript und Detection erwarteten schon 25.01).

**Tests:** 86 Pester-Tests grün.

## 0.3.0 (14.12.2026)

Tierheim-Framework in SWDist übernommen (Entscheidung: SWDist ist der Kern). Anleitung: [docs/06-Migration-Tierheim.md](docs/06-Migration-Tierheim.md).

**Neu**
- Konverter `ConvertFrom-SWDistTierheimPackage` / `ConvertFrom-SWDistTierheimRepository` mit Plausibilitätswarnungen (fehlende Installer, Versionswidersprüche, „Current“-Versionen, Streukopien).
- `Import-SWDistTierheimCatalog`: Deployment Groups → Kategorien, Ring-Versionen → Zuweisungen mit `ringOverrides`.
- `Get-SWDistTierheimClientMapping`: Tierheim-`client.json` → Ring, Kategorien, Pins, Blocklisten, Tags.
- Zentraler PSADT-Bootstrap: `Publish-SWDistBootstrap`, `Get-SWDistBootstrap`, `Publish-SWDistPackage -Bootstrap`; der Agent ergänzt ihn hash-geprüft im Cache.
- Client-Pins und Blocklisten (`Set-SWDistClient -Pin/-RemovePin/-Block/-Unblock`).
- Preflight `requireACPower` und `requireNoPendingReboot` (vorübergehend: später erneut, kein Fehlversuch).
- `New-SWDistStatusReport`: eigenständiger HTML-Bericht.
- Paket-Cache wird erst vollständig in einem Arbeitsordner aufgebaut und dann umbenannt.

**Behoben**
- `Publish-SWDistPackage` lehnte Pakete mit Detection-Typ `Script` ab, weil die Prüfung `sha256` verlangte, bevor er berechnet wurde.
- `Publish-SWDistPackage` verweigert Pakete ohne PSAppDeployToolkit, wenn kein Bootstrap angegeben ist.

**Tests:** 83 Pester-Tests grün, davon 15 mit echten Tierheim-Beispielpaketen (GIMP, 7-Zip, ScreenLock, Role-Laptop) als Fixtures.

## 0.2.0 (14.12.2026)

Review-Stand vor dem ersten Test auf echter Hardware. Details: [docs/04-Review-2026-12-14.md](docs/04-Review-2026-12-14.md).

**Behoben**
- `New-SWDistPackage` setzt jetzt `Toolkit.LogPath` und `MSI.LogPath` (vorher nur den ersten Treffer, in PSADT 4.1 der MSI-Abschnitt).
- `supersedes.versionBelow` wird ausgewertet.
- Agent lädt Logs nur nach Aktionen oder Fehlern hoch, nicht mehr bei jedem Lauf.

**Neu**
- `Set-SWDistAssignment`: Ring-Overrides, Deadline und `publishedAt` bestehender Zuweisungen ändern.
- Wartungsfenster über Mitternacht (`end < start`).
- `Get-SWDistTargetPreview` nutzt Chassis, Modell und Tags aus der Selbstanmeldung des Clients.
- `Install-SWDistAgent.ps1` ersetzt bei erneutem Aufruf das Agent-Modul vollständig (Update-Weg bis zum Selbst-Update).

**Entfernt**
- Ungenutzter Share-Ordner `Inbox\requests`.

**Doku**
- Neue Ordnung unter `docs/` (01 Konzept, 02 Entscheidungen, 03 Testplan, 04 Review), Konzept als Markdown-Schnappschuss.

**Tests:** 68 Pester-Tests grün (pwsh 7.5 unter Linux, Windows-Teile gemockt).

## 0.1.0 (13.12.2026)

Erster PoC: Agent, Self-Service-Katalog, Admin-Modul, Setup-Skripte, 7-Zip-Beispiel, Testplan. 64 Pester-Tests.
