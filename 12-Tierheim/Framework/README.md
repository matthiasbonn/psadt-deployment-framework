# Tierheim PSADT Deployment Framework

Dieses Framework ist ein kleiner Pull-basierter Orchestrator fuer PSADT-Pakete.
Es nutzt keinen zentralen Server. Der Share ist die zentrale Quelle fuer Katalog,
Pakete, Ringe und optionale Client-Statusdateien.

Ausfuehrliche Dokumentation:

```text
Framework\DOCUMENTATION.md
```

## Struktur

```text
12-Tierheim
  Framework
    Agent
      Invoke-TierheimDeploymentAgent.ps1
      Install-TierheimAgent.ps1
    Config
      catalog.json
      client.sample.json
    Tools
      New-PackageManifest.ps1
      Validate-Catalog.ps1
      Get-DeploymentStatus.ps1
      New-DeploymentStatusHtml.ps1
    AdminWeb
      Caddyfile
      Start-AdminWeb.ps1
      Stop-AdminWeb.ps1
    Logs
    State
  GIMP
    1.0.0
      Invoke-AppDeployToolkit.ps1
      detection.ps1
      package-manifest.json
      Files
```

Die bestehenden Paketordner bleiben PSADT-Pakete. Das Framework entscheidet nur,
welches Paket auf welchem Client gestartet wird.

## Hardening-Funktionen

Der Agent unterstuetzt:

- SHA256-Hash-Manifeste pro Paketversion
- Katalogvalidierung vor Rollout
- Statusreporting ueber Share-State-Dateien
- Retry-Zaehler und Cooldown nach Fehlern
- Client-seitige Paket-Pins und Blocklisten
- Wartungsfenster fuer Installationen
- Rollback-Versionen fuer gesperrte Paketversionen
- Paket-Abhaengigkeiten
- Preflight-Checks vor Installation
- User-Idle-Pruefung
- Pending-Reboot-Erkennung und optionale Reboot-Steuerung
- Supersedence/Deinstallation ersetzter Pakete
- Client-Inventar im Status
- HTML-Statusdashboard
- lokale Admin-Weboberflaeche mit Caddy
- zentrales PSADT-Bootstrap-Toolkit

## Ringe

Der Katalog unter `Framework\Config\catalog.json` legt pro Paket fest, welche
Version ein Ring bekommt:

```json
"rings": {
  "dev": "1.0.0",
  "pilot": "1.0.0",
  "broad": "1.0.0"
}
```

Fuer eine neue Paketversion wird zuerst ein neuer Versionsordner angelegt, z. B.
`GIMP\1.1.0`. Danach wird nur der gewuenschte Ring im Katalog auf `1.1.0`
gesetzt. Erst dann ziehen Clients diese Version.

## Deployment Groups

Ein Client hat Gruppen wie:

```json
"deploymentGroups": [
  "tierheim-standard",
  "tierheim-office"
]
```

Pakete haben Zielgruppen:

```json
"targets": {
  "groups": ["tierheim-office"],
  "features": ["windows", "x64"]
}
```

Ein Paket wird nur installiert, wenn mindestens eine Gruppe passt und alle
angegebenen Features vorhanden sind.

## Client installieren

Auf einem Client als Administrator ausfuehren:

```powershell
powershell.exe -ExecutionPolicy Bypass -File "\\SERVER\SoftwareDeployment\12-Tierheim\Framework\Agent\Install-TierheimAgent.ps1" -ShareRoot "\\SERVER\SoftwareDeployment\12-Tierheim" -Ring pilot -DeploymentGroups tierheim-standard,tierheim-office
```

Der Installer kopiert den Agent nach:

```text
C:\ProgramData\TierheimDeployment
```

und erstellt einen Scheduled Task:

```text
Tierheim PSADT Deployment Agent
```

Der Task laeuft als `SYSTEM` alle 4 Stunden.

Die erzeugte Client-Konfiguration liegt hier:

```text
C:\ProgramData\TierheimDeployment\client.json
```

Beispiel fuer Pins und Blocklisten:

```json
{
  "blockedPackages": ["Audacity"],
  "packagePins": {
    "GIMP": "1.0.0"
  }
}
```

Ein Pin ueberschreibt die Ring-Version fuer diesen Client. Ein geblocktes Paket
wird auf diesem Client gar nicht installiert.

## Rollback

Eine Paketversion kann zentral gesperrt und auf eine Rollback-Version gelenkt
werden:

```json
{
  "id": "GIMP",
  "blockedVersions": ["1.1.0"],
  "rollbackVersion": "1.0.0"
}
```

Wenn ein Client im Ring eigentlich `1.1.0` bekommen wuerde, installiert der
Agent stattdessen `1.0.0`.

## Abhaengigkeiten

Pakete koennen voraussetzen, dass andere Pakete bereits erkannt werden:

```json
"dependsOn": ["VC_Redist"]
```

Fehlt eine Abhaengigkeit, wird das Paket mit `deferred-dependencies`
verschoben.

## Preflight

Globale oder paketweise Preflight-Checks:

```json
"preflight": {
  "minimumDiskSpaceMb": 1024,
  "requireNoPendingReboot": false,
  "requireIdleSeconds": 900,
  "requireACPower": true
}
```

Damit laesst sich steuern, dass Installationen nur bei ausreichend Speicher,
ohne offenen Neustart, nach Idle-Zeit oder bei Netzstrom starten.

## Supersedence

Ein Paket kann andere Pakete ersetzen und vorher deinstallieren:

```json
"supersedes": [
  {
    "id": "OldPDFTool",
    "version": "1.0.0",
    "uninstallArguments": "-DeploymentType Uninstall -DeployMode Silent -SuppressRebootPassThru"
  }
]
```

Die Deinstallation erfolgt nur, wenn die Detection des alten Pakets positiv ist.

## Reboot-Management

Der Agent erkennt PSADT-Reboot-Exit-Codes und schreibt lokal:

```text
C:\ProgramData\TierheimDeployment\State\pending-reboot.json
```

Automatische Neustarts sind standardmaessig aus:

```json
"rebootPolicy": {
  "allowAutomaticReboot": false,
  "onlyInMaintenanceWindow": true,
  "delaySeconds": 300
}
```

Wenn `allowAutomaticReboot` aktiviert wird, nutzt der Agent `shutdown.exe /r`
und beachtet auf Wunsch das Wartungsfenster.

## Wartungsfenster

Installationen laufen nur innerhalb der in `client.json` definierten Fenster:

```json
"maintenanceWindows": [
  {
    "days": ["Monday", "Tuesday", "Wednesday", "Thursday", "Friday"],
    "start": "20:00",
    "end": "06:00"
  }
]
```

Ein Fenster darf ueber Mitternacht laufen. Detection und Status werden trotzdem
ausgefuehrt; nur neue Installationen werden ausserhalb des Fensters verschoben.

## Manueller Testlauf

Auf einem Client:

```powershell
powershell.exe -ExecutionPolicy Bypass -File "C:\ProgramData\TierheimDeployment\Invoke-TierheimDeploymentAgent.ps1"
```

Nur pruefen, ohne zu installieren:

```powershell
powershell.exe -ExecutionPolicy Bypass -File "C:\ProgramData\TierheimDeployment\Invoke-TierheimDeploymentAgent.ps1" -WhatIfOnly
```

## Logging und Status

Lokale Logs:

```text
C:\ProgramData\TierheimDeployment\Logs\agent.log
```

Lokaler Status:

```text
C:\ProgramData\TierheimDeployment\State\<Computername>.json
```

Wenn `writeShareState` in `client.json` auf `true` steht, schreibt der Client
zusaetzlich nach:

```text
12-Tierheim\Framework\State\<Computername>.json
```

## Paketvoraussetzungen

Jedes Paket braucht:

```text
Invoke-AppDeployToolkit.ps1
detection.ps1
Files\<Installerdatei>
package-manifest.json
```

Das generische PSADT-Toolkit liegt zentral auf Repository-Ebene unter:

```text
..\Framework\Bootstrap\PackageScaffold
```

Der Agent kopiert diesen Scaffold beim lokalen Cache-Aufbau in das Paket. Im
Paketordner selbst bleiben nur paketbezogene Dateien.

Der Deployment-Share muss dafuer die Repository-Wurzel enthalten, nicht nur
einen isolierten Klon des Ordners `12-Tierheim`.

Der Scaffold ist ueber `..\Framework\Bootstrap\PackageScaffold\bootstrap.json`
versioniert. Gemeinsame Paket-Tools liegen auf Repository-Ebene unter
`..\Framework\Tools`; die Toolskripte in `12-Tierheim\Framework\Tools` sind
Kompatibilitaets-Wrapper.

Der Agent startet standardmaessig:

```powershell
Invoke-AppDeployToolkit.exe -DeploymentType Install -DeployMode Silent -SuppressRebootPassThru
```

Die Detection erfolgt ueber `detection.ps1`. Exit Code `0` bedeutet erkannt,
alles andere bedeutet nicht erkannt.

## Hash-Manifeste

Vor dem Rollout muss jede Paketversion ein `package-manifest.json` bekommen:

```powershell
powershell.exe -ExecutionPolicy Bypass -File ".\Framework\Tools\New-PackageManifest.ps1" -PackagePath ".\GIMP\1.0.0"
```

Das Manifest enthaelt Pfad, Dateigroesse und SHA256 fuer alle Dateien der
Paketversion. Der Agent prueft das Paket auf dem Share und nach dem lokalen
Cache-Kopiervorgang erneut.

## Katalog validieren

Vor einer Ring-Freigabe:

```powershell
powershell.exe -ExecutionPolicy Bypass -File ".\Framework\Tools\Validate-Catalog.ps1"
```

Die Validierung prueft unter anderem:

- JSON lesbar
- Paket-IDs eindeutig
- Ring-Versionen zeigen auf existierende Ordner
- PSADT-Einstieg, Detection und Hash-Manifest sind vorhanden

## Statusreporting

Wenn Clients `writeShareState` aktiviert haben, kann der Status am Share
zusammengefasst werden:

```powershell
powershell.exe -ExecutionPolicy Bypass -File ".\Framework\Tools\Get-DeploymentStatus.ps1"
```

Mit Paketdetails:

```powershell
powershell.exe -ExecutionPolicy Bypass -File ".\Framework\Tools\Get-DeploymentStatus.ps1" -ShowPackages
```

HTML-Dashboard erzeugen:

```powershell
powershell.exe -ExecutionPolicy Bypass -File ".\Framework\Tools\New-DeploymentStatusHtml.ps1"
```

Das Ergebnis liegt standardmaessig unter:

```text
Framework\Reports\deployment-status.html
```

Der Client-State enthaelt auch ein kleines Inventar: OS, Build, Modell,
Benutzer, Bootzeit und freien Speicher auf dem Systemlaufwerk.

## Admin-Weboberflaeche mit Caddy

Die lokale AdminWeb startet eine statische UI ueber Caddy und eine lokale
PowerShell-API:

```powershell
powershell.exe -ExecutionPolicy Bypass -File ".\Framework\AdminWeb\Start-AdminWeb.ps1"
```

Danach:

```text
http://127.0.0.1:8085
```

Stoppen:

```powershell
powershell.exe -ExecutionPolicy Bypass -File ".\Framework\AdminWeb\Stop-AdminWeb.ps1"
```

Die AdminWeb kann Ring-Versionen setzen, Versionen blockieren, Rollbacks
eintragen, Client-Pins schreiben und Pakete fuer einzelne Clients blockieren.
Details stehen in `Framework\AdminWeb\README.md`.

## Retry und Cooldown

Der Katalog enthaelt eine zentrale Retry-Policy:

```json
"retryPolicy": {
  "maxAttempts": 3,
  "cooldownMinutes": 240
}
```

Nach fehlgeschlagenen Installationen wartet der Client die Cooldown-Zeit ab.
Nach `maxAttempts` wird die Paketversion auf diesem Client nicht weiter
versucht, bis `C:\ProgramData\TierheimDeployment\State\retry-state.json`
bereinigt oder die Zielversion geaendert wird.

## Rollout-Ablauf

1. Neue PSADT-Version als neuen Versionsordner ablegen.
2. Detection testen.
3. `package-manifest.json` erzeugen.
4. `Validate-Catalog.ps1` ausfuehren.
5. In `catalog.json` nur den Ring `dev` auf die neue Version setzen.
6. Nach erfolgreichem Test `pilot` anheben.
7. Danach `broad` anheben.
