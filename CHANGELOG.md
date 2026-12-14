# Changelog

## Unveröffentlicht

**Neu**
- **Einstellungen ohne JSON-Handarbeit** (`src/SWDist.Admin/Settings.ps1`): Bisher ließen sich Kategorien, Wartungsfenster und Ringe nur durch Bearbeiten der JSON-Dateien auf dem Share und ein anschließendes `Update-SWDistSignature` ändern.
  - Kategorien: `Get-SWDistCategory` (Regel in Klartext, Anzahl Clients und Zuweisungen), `Add-SWDistCategory` (alle Regeltypen, Id ohne Leerzeichen und Umlaute), `Set-SWDistCategory` (Regel ändern; `-NewId` benennt um und stellt Zuweisungen, Client-Register und `clients.json` `defaults` mit um, in einer Reihenfolge, in der kein Agent eine verwendete Kategorie vermisst), `Remove-SWDistCategory` (verweigert verwendete Kategorien und nennt die Verwendung).
  - Wartungsfenster: `Get-SWDistMaintenanceWindow` (nummeriert, deutsch beschrieben; `-At` prüft einen Zeitpunkt mit der Agent-Logik), `Add-SWDistMaintenanceWindow` (Tage deutsch/englisch, `Werktage`, `Wochenende`, `Täglich`; Uhrzeit nur `HH:mm`, weil der Agent als Text vergleicht), `Remove-SWDistMaintenanceWindow -Number` (das letzte Fenster nur mit `-AllowNoWindow`, denn ohne Fenster installiert der Agent jederzeit).
  - Ringe: `Get-SWDistRing`, `Set-SWDistRing` (`-Name`, `-DelayDays`, `-ManualOnly`, `-Default`; `-Default` setzt auch `clients.json` `defaults.ring`, das beim Agent Vorrang hat).
  - Alles über `Save-SWDistConfigFile`: Sicherung in `Admin\History`, atomar, signiert. 16 neue Tests (`tests/Settings.Tests.ps1`).
- **Handbuch für Ehrenamtliche** (`docs/handbuch/`): Doku für kleine NGOs ohne PSADT-Vorwissen. Grundbegriffe mit Alltagsvergleichen, Ersteinrichtung als Checkliste mit Erfolgskontrolle je Schritt, Rezepte für Alltagsaufgaben (Update verteilen, Notbremse, Software entfernen, Kategorien anpassen), Fehlerhilfe, Betriebsblatt-Vorlage für Übergaben, Ein-Seiten-Anleitung zum Software-Katalog für Mitarbeitende. README und `docs/README.md` verweisen darauf.

**Behoben**
- `packages/7zip/25.01`: `origin.installerFile` nannte `7z2301-x64.msi`, das Skript installiert `7z2501-x64.msi`. `Test-SWDistPackageReadiness` hätte den richtigen Installer als fehlend gemeldet, `New-SWDistPackageVersion` ihn unter falschem Namen abgelegt. Neuer Konsistenztest für alle Pakete.
- `examples/packages/README.md` verwies auf eine nicht vorhandene Datei `Install-ADTDeployment.snippet.ps1`.

## 0.5.1 (14.12.2026)

Deinstallation abgesichert.

**Geändert**
- **Uninstall-Zuweisungen laufen über die Ringe:** `publishedAt` + `delayDays`, `ringOverrides` und die Notbremse (`Suspend-SWDistAssignment`) gelten jetzt auch für Deinstallationen. Bisher traf eine Uninstall-Zuweisung sofort alle Clients und ignorierte `halted`.
  - Bis zur Freigabe im jeweiligen Ring gelten die übrigen Zuweisungen weiter, z. B. die bisherige Required-Zuweisung.
  - `Add-SWDistAssignment -Intent Uninstall` setzt immer `publishedAt`. Uninstall-Zuweisungen ohne `publishedAt` (von Hand geschrieben) werden nicht mehr ausgeführt.
  - Notfall: `-Immediate` bei `Add-`/`Set-SWDistAssignment` gibt eine Deinstallation sofort für alle Ringe frei. `halted` wirkt auch dann.
  - Excluded und Client-Block wirken weiter sofort.

**Neu**
- **`uninstallDetection` für alle 70 Pakete:** versionsfrei, damit auch Versionen unter der Mindestversion entfernt werden und die Erfolgskontrolle nach der Deinstallation stimmt.
  - Detection-Typ `UninstallEntry` kann `displayNameRegex` (regulärer Ausdruck) statt `displayName`.
  - Detection-Typ `Script` kann über `file` ein eigenes Skript nutzen (z. B. `detect-uninstall.ps1`). `Publish-SWDistPackage` hasht und kopiert es mit.
  - `Test-SWDistPackageDefinition` prüft `uninstallDetection` wie `detection`. `Publish-SWDistPackage` warnt bei Script-Detection ohne `uninstallDetection`.
  - `New-SWDistPackage` legt eine versionsfreie `uninstallDetection` an.
- Testplan B6 bis B9 für Deinstallationen.

**Behoben**
- `00-onboarding`: `detect.ps1` las `AgentVersion`, das Paket schreibt `Version`. Die Installation wurde nie erkannt. Außerdem gilt das Paket nach der Deinstallation (`Enabled = 0`) nicht mehr als installiert.

## 0.5.0 (14.12.2026)

Vorbereitung auf den ersten echten Einsatz: Tests unter Windows, CI, Signierung, Paketbestand bereinigt.

**Neu**
- **Signierung von Config, Katalog und package.json** ([docs/07-Signierung.md](docs/07-Signierung.md)):
  - Die Admin-Befehle signieren automatisch: `<Datei>.sig`, RSA/SHA-256, Pfad und Zeitstempel sind mit signiert.
  - Der Agent prüft gegen die Thumbprints in der lokalen `agent.json`, in den Modi Off, Audit oder Enforce, und hat einen Rollback-Schutz für Config-Dateien.
  - Neue Befehle: `New-SWDistSigningCertificate`, `Set-SWDistSigningCertificate`, `Enable-SWDistSigning`, `Update-SWDistSignature`, `Test-SWDistRepositorySignature`.
  - `Install-SWDistAgent.ps1` hat neu `-TrustedThumbprint` und `-SigningMode`.
- **Paketversionen aus dem Installer:**
  - `New-SWDistPackageVersion` liest die Version aus MSI, EXE oder MSIX und setzt Version, AppVersion und Mindestversion in `detect.ps1`.
  - `Get-SWDistInstallerVersion` liest die Version eines Installers.
  - `Test-SWDistPackageReadiness` prüft die Veröffentlichungsreife.
- `Publish-SWDistPackage` verweigert Pakete mit `AppVersion 'Current'`, Pakete ohne Mindestversion in der Detection und Pakete, deren Installer fehlt.
- **Tests:**
  - `tests/Windows` läuft ohne Mocks: CIM, Detection, DPAPI, Paket-Cache mit echtem PSADT-Bootstrap und der PSADT-Aufruf.
  - Ein Ende-zu-Ende-Test mit echtem PSADT 4.1.8 und Signierung Enforce kommt dazu.
  - Neue Konsistenzprüfungen des Paketbestands: package.json, Bootstrap, Parsebarkeit und BOM.
  - `tests/Invoke-SWDistTests.ps1` hat neu `-E2E`, `-Tag` und `-ResultPath`.
- **CI** (`.github/workflows/ci.yml`): PSScriptAnalyzer mit Ziel PS 5.1 und 7 (`PSScriptAnalyzerSettings.psd1`), Tests unter Windows PowerShell 5.1 und PowerShell 7 auf `windows-latest` inklusive E2E, dazu die Logik-Tests unter Linux.
- [docs/08-VM-Testanleitung.md](docs/08-VM-Testanleitung.md) und Testplan-Gruppe G.

**Geändert**
- Bootstrap auf PSADT 4.1.8 (`bootstrap/psadt-4.1.8`, unveränderte Vorlage aus dem offiziellen Release). Alle 70 Pakete verweisen darauf.
- Die 9 „Current“-Pakete sind jetzt Vorlagen. Ihre `detect.ps1` prüfen eine Mindestversion, die `New-SWDistPackageVersion` setzt.

**Behoben**
- Windows Terminal (MSIX) wurde nie erkannt, weil es keinen Uninstall-Eintrag hat. Die Detection läuft jetzt über `Get-AppxProvisionedPackage`, die Deinstallation entfernt Bereitstellung und Pakete.
- Sysinternals Suite (ZIP) wurde nie erkannt. Das Paket schreibt jetzt `swdist.version`, die Detection prüft Programmdatei und Version.
- Leere `catch`-Blöcke im Agenten protokollieren jetzt (Befunde von PSScriptAnalyzer).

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
