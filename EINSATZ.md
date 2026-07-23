# Einsatz des PSADT Deployment Frameworks

Diese Anleitung beschreibt, wie das Framework in einer kleinen Windows-Umgebung
ohne zentralen Deployment-Server eingesetzt wird. Die Clients holen sich ihre
Pakete selbststaendig von einem Share. Die Pakete sind PSAppDeployToolkit-Pakete
mit zentralem Bootstrap-Scaffold.

## Zielbild

```text
\\SERVER\SoftwareDeployment
  Framework
    Bootstrap
      PackageScaffold
    Tools
  00-Baseline
  01-Office
  ...
  12-Tierheim
    Framework
      Agent
      Config
      Clients
      Logs
      Reports
      State
      Tools
```

Wichtig: Der Share muss die Repository-Wurzel bereitstellen. `Framework` muss
also neben `12-Tierheim` liegen, weil der zentrale PSADT-Bootstrap dort liegt.

## Voraussetzungen

- Windows-Clients mit PowerShell 5.1 oder neuer
- ein erreichbarer SMB-Share, z. B. `\\SERVER\SoftwareDeployment`
- Leserechte fuer Clients auf Paketordner, Framework und Bootstrap
- Schreibrechte nur dort, wo Statusdaten zentral abgelegt werden sollen
- lokale Adminrechte oder SYSTEM-Ausfuehrung fuer Installationen
- PSADT-Scaffold unter `Framework\Bootstrap\PackageScaffold`

Empfohlene Share-Rechte:

```text
Clients/Domain Computers: Lesen
Paket-Admins: Aendern
Deployment-Admins: Vollzugriff
Normale Benutzer: kein Zugriff oder Lesen nach Bedarf
```

Wenn Clients Status zurueckschreiben sollen, braucht der Ordner
`12-Tierheim\Framework\State` passende Schreibrechte fuer die Clients.

## Repository Bereitstellen

1. Repository auf dem Share klonen oder kopieren.

```powershell
git clone https://github.com/matthiasbonn/psadt-deployment-framework.git \\SERVER\SoftwareDeployment
```

2. Pruefen, dass diese Struktur existiert:

```powershell
Test-Path "\\SERVER\SoftwareDeployment\Framework\Bootstrap\PackageScaffold\Invoke-AppDeployToolkit.exe"
Test-Path "\\SERVER\SoftwareDeployment\12-Tierheim\Framework\Config\catalog.json"
```

3. Repo-weite Validierung ausfuehren:

```powershell
powershell.exe -ExecutionPolicy Bypass -File "\\SERVER\SoftwareDeployment\Framework\Tools\Test-PackageRepository.ps1" -RepositoryRoot "\\SERVER\SoftwareDeployment"
```

Erwartete Ausgabe:

```text
Package repository validation OK. Packages checked: 70.
```

## Paketstruktur

Eine Paketversion enthaelt nur die paketbezogenen Dateien:

```text
<Kategorie>\<Paket>\<Version>
  Invoke-AppDeployToolkit.ps1
  detection.ps1
  package-manifest.json
  package.json.txt
  Files
  SupportFiles
```

Nicht mehr pro Paket enthalten:

```text
Assets
Config
Strings
PSAppDeployToolkit
PSAppDeployToolkit.Extensions
Invoke-AppDeployToolkit.exe
```

Diese Bestandteile kommen zentral aus:

```text
Framework\Bootstrap\PackageScaffold
```

Der Client kopiert das Paket zuerst in seinen lokalen Cache und ergaenzt dort
den Bootstrap-Scaffold. Erst danach wird `Invoke-AppDeployToolkit.exe`
gestartet.

## Installer Ablegen

Installer-Binaries gehoeren auf den Share in den jeweiligen `Files`-Ordner,
werden aber nicht in Git versioniert.

Beispiel:

```text
\\SERVER\SoftwareDeployment\12-Tierheim\GIMP\1.0.0\Files\gimp-setup.exe
```

Nach dem Ablegen oder Austauschen eines Installers muss das Manifest neu erzeugt
werden:

```powershell
powershell.exe -ExecutionPolicy Bypass -File "\\SERVER\SoftwareDeployment\Framework\Tools\New-PackageManifest.ps1" -PackagePath "\\SERVER\SoftwareDeployment\12-Tierheim\GIMP\1.0.0"
```

## Paket Erstellen Oder Aktualisieren

1. Neuen Versionsordner anlegen:

```text
12-Tierheim\GIMP\1.1.0
```

2. Aus einer bestehenden Paketversion kopieren:

```text
Invoke-AppDeployToolkit.ps1
detection.ps1
package.json.txt
Files
SupportFiles
```

3. Installer in `Files` ablegen.

4. `Invoke-AppDeployToolkit.ps1` anpassen.

5. `detection.ps1` testen. Es muss `exit 0` liefern, wenn die Software korrekt
installiert ist, sonst `exit 1`.

6. Manifest erzeugen:

```powershell
powershell.exe -ExecutionPolicy Bypass -File ".\Framework\Tools\New-PackageManifest.ps1" -PackagePath ".\12-Tierheim\GIMP\1.1.0"
```

7. Katalog auf die neue Version zeigen lassen, zunaechst nur im `dev`-Ring.

## Katalog Und Ringe

Der Tierheim-Katalog liegt hier:

```text
12-Tierheim\Framework\Config\catalog.json
```

Typischer Ring-Aufbau:

```text
dev    -> einzelne Testsysteme
pilot  -> kleine reale Testgruppe
broad  -> regulaerer Rollout
```

Beispiel:

```json
"rings": {
  "dev": "1.1.0",
  "pilot": "1.0.0",
  "broad": "1.0.0"
}
```

Nach erfolgreichem Test wird dieselbe Version weitergeschoben:

```json
"rings": {
  "dev": "1.1.0",
  "pilot": "1.1.0",
  "broad": "1.0.0"
}
```

Vor jeder Ring-Aenderung:

```powershell
powershell.exe -ExecutionPolicy Bypass -File ".\12-Tierheim\Framework\Tools\Validate-Catalog.ps1" -ShareRoot ".\12-Tierheim"
```

## Client Installieren

Der Client-Agent wird per Scheduled Task installiert. Beispiel fuer einen Pilot-
Client:

```powershell
powershell.exe -ExecutionPolicy Bypass -File "\\SERVER\SoftwareDeployment\12-Tierheim\Framework\Agent\Install-TierheimAgent.ps1" `
  -ShareRoot "\\SERVER\SoftwareDeployment\12-Tierheim" `
  -Ring "pilot" `
  -DeploymentGroups "tierheim-standard","tierheim-office"
```

Der Installer legt lokal an:

```text
C:\ProgramData\TierheimDeployment
  Cache
  Logs
  State
  client.json
  Invoke-TierheimDeploymentAgent.ps1
```

Der Scheduled Task laeuft standardmaessig als `SYSTEM` und startet alle vier
Stunden.

## Client Konfigurieren

Die lokale Client-Konfiguration liegt hier:

```text
C:\ProgramData\TierheimDeployment\client.json
```

Wichtige Werte:

```json
{
  "clientId": "PC-001",
  "ring": "pilot",
  "deploymentGroups": ["tierheim-standard", "tierheim-office"],
  "features": [],
  "blockedPackages": [],
  "packagePins": {},
  "shareRoot": "\\\\SERVER\\SoftwareDeployment\\12-Tierheim",
  "localRoot": "C:\\ProgramData\\TierheimDeployment",
  "writeShareState": true
}
```

Zentrale Client-Overrides koennen im Share abgelegt werden:

```text
12-Tierheim\Framework\Clients\<ClientId>.json
```

Damit lassen sich z. B. Ring, Gruppen, Pins oder Blocklisten zentral steuern.

## Deployment Groups Und Features

Pakete werden ueber Gruppen und Features gezielt zugewiesen.

Beispiel im Katalog:

```json
"targets": {
  "groups": ["tierheim-office"],
  "features": ["windows", "x64"]
}
```

Ein Client bekommt das Paket nur, wenn:

- mindestens eine Zielgruppe passt
- alle geforderten Features vorhanden sind
- das Paket im Ring eine Version hat
- das Paket nicht blockiert ist

Automatisch erkannte Features:

```text
windows
x64 oder x86
windows10 oder windows11
```

Weitere Features koennen in `client.json` gesetzt werden.

## Manueller Testlauf

Auf einem Client kann der Agent manuell gestartet werden:

```powershell
powershell.exe -ExecutionPolicy Bypass -File "C:\ProgramData\TierheimDeployment\Invoke-TierheimDeploymentAgent.ps1" `
  -ShareRoot "\\SERVER\SoftwareDeployment\12-Tierheim" `
  -ClientConfigPath "C:\ProgramData\TierheimDeployment\client.json"
```

Planung ohne Installation:

```powershell
powershell.exe -ExecutionPolicy Bypass -File "C:\ProgramData\TierheimDeployment\Invoke-TierheimDeploymentAgent.ps1" `
  -ShareRoot "\\SERVER\SoftwareDeployment\12-Tierheim" `
  -ClientConfigPath "C:\ProgramData\TierheimDeployment\client.json" `
  -WhatIfOnly
```

## Logs Und Status

Lokaler Client-Log:

```text
C:\ProgramData\TierheimDeployment\Logs\agent.log
```

Lokaler Client-Status:

```text
C:\ProgramData\TierheimDeployment\State\<ClientId>.json
```

Zentraler Status, wenn `writeShareState` aktiv ist:

```text
12-Tierheim\Framework\State\<ClientId>.json
```

Statusreport erzeugen:

```powershell
powershell.exe -ExecutionPolicy Bypass -File ".\12-Tierheim\Framework\Tools\New-DeploymentStatusHtml.ps1" -ShareRoot ".\12-Tierheim"
```

## AdminWeb Mit Caddy

Die lokale Adminoberflaeche kann fuer Katalogpflege und Statusuebersicht genutzt
werden.

Start:

```powershell
powershell.exe -ExecutionPolicy Bypass -File ".\12-Tierheim\Framework\AdminWeb\Start-AdminWeb.ps1"
```

URL:

```text
http://127.0.0.1:8085
```

Die AdminWeb sollte nur lokal oder in einem geschuetzten Admin-Kontext genutzt
werden.

## Betriebsablauf

Empfohlener Ablauf fuer Aenderungen:

1. Paketversion erstellen oder aktualisieren.
2. Installer im Share ablegen.
3. Manifest erzeugen.
4. Repo-Validator ausfuehren.
5. Katalog validieren.
6. Version im `dev`-Ring setzen.
7. Testclient laufen lassen.
8. Logs und Detection pruefen.
9. Version in `pilot` setzen.
10. Nach erfolgreichem Pilot auf `broad` setzen.
11. Aenderungen in Git committen und pushen.

Pruefkommandos:

```powershell
powershell.exe -ExecutionPolicy Bypass -File ".\Framework\Tools\Test-PackageRepository.ps1"
powershell.exe -ExecutionPolicy Bypass -File ".\12-Tierheim\Framework\Tools\Validate-Catalog.ps1" -ShareRoot ".\12-Tierheim"
```

## Rollback

Eine fehlerhafte Version kann blockiert und durch eine vorherige Version ersetzt
werden.

Beispiel:

```json
"blockedVersions": ["1.1.0"],
"rollbackVersion": "1.0.0"
```

Danach Katalog validieren und den Agent auf einem Testclient laufen lassen.

## Backup

Da kein zentraler Deployment-Server existiert, sind zwei Dinge kritisch:

- GitHub-Repository fuer Skripte, Kataloge, Manifeste und Doku
- Deployment-Share fuer reale Installer und Client-Statusdaten

Der Share sollte regelmaessig gesichert werden, insbesondere:

```text
**\Files
12-Tierheim\Framework\State
12-Tierheim\Framework\Clients
```

## Checkliste Fuer Produktiven Einsatz

- Share-Rechte gesetzt
- Repository-Wurzel liegt auf dem Share
- zentraler Bootstrap vorhanden
- Installer liegen in `Files`
- keine Installer-Binaries in Git
- alle Manifeste aktuell
- Katalog validiert
- Repo-Validator erfolgreich
- ein echter `dev`-Client wurde end-to-end getestet
- Logs und Statusdaten werden geschrieben
- Rollback wurde mindestens einmal getestet
- Backup fuer Share und GitHub-Repo ist vorhanden

