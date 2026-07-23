# Tierheim PSADT Deployment Framework

## Zweck

Dieses Framework verteilt PSADT-Pakete auf eine kleine Anzahl Windows-Clients,
ohne einen zentralen Management-Server zu benoetigen. Die Pakete liegen auf
einem Share. Jeder Client prueft selbststaendig, welche Pakete fuer ihn gelten,
cached diese lokal und startet anschliessend das jeweilige PSADT-Paket.

Das Framework ist fuer ein kleines Umfeld mit ungefaehr 10 Systemen ausgelegt.
Es ersetzt kein Enterprise-Produkt wie Intune, MECM oder Baramundi, bietet aber
kontrollierte Rollouts, Ringe, Gruppen, Integritaetspruefung und Reporting.

## Grundprinzip

Das System arbeitet pull-basiert:

```text
Share beschreibt den Soll-Zustand
Client liest Katalog und eigene Konfiguration
Client prueft Zielgruppen, Ring, Features und Voraussetzungen
Client installiert passende PSADT-Pakete lokal gecached
Client schreibt Status zurueck
```

Es gibt keinen zentralen Dienst, der Installationen aktiv ausloest. Der Share
ist die Quelle fuer Konfiguration, Paketversionen und Statusdaten.

## Verzeichnisstruktur

```text
12-Tierheim
  Framework
    Agent
      Invoke-TierheimDeploymentAgent.ps1
      Install-TierheimAgent.ps1
    AdminWeb
      Caddyfile
      Start-AdminWeb.ps1
      Stop-AdminWeb.ps1
      api
      www
    Clients
      <ClientId>.json
    Config
      catalog.json
      client.sample.json
    Logs
    Reports
      deployment-status.html
    State
      <ClientId>.json
    Tools
      Get-DeploymentStatus.ps1
      New-DeploymentStatusHtml.ps1
      New-PackageManifest.ps1
      Validate-Catalog.ps1
  GIMP
    1.0.0
      Invoke-AppDeployToolkit.ps1
      detection.ps1
      package-manifest.json
      Files
```

## Komponenten

### PSADT-Pakete

Jedes Softwarepaket bleibt fachlich ein PSAppDeployToolkit-Paket. Die
paketspezifische Installationslogik liegt weiterhin in
`Invoke-AppDeployToolkit.ps1`. Das generische PSADT-Toolkit wird jedoch nicht
mehr pro Paket dupliziert, sondern zentral gebootstrapped.

Erwartete Dateien pro Paketversion:

```text
Invoke-AppDeployToolkit.ps1
detection.ps1
package-manifest.json
Files\<Installerdatei>
```

Zentraler Bootstrap-Scaffold:

```text
..\Framework\Bootstrap\PackageScaffold
```

Der Deployment-Share muss die Repository-Wurzel enthalten, damit dieser relative
Pfad vom Tierheim-ShareRoot aus erreichbar ist.

Der Scaffold wird ueber `bootstrap.json` versioniert. Repo-weite Hilfswerkzeuge
liegen unter `..\Framework\Tools`; die alten Tierheim-Toolpfade bleiben als
Wrapper erhalten.

Dieser Scaffold enthaelt:

```text
Invoke-AppDeployToolkit.exe
Assets
Config
Strings
PSAppDeployToolkit
PSAppDeployToolkit.Extensions
```

Der Agent kopiert den Scaffold nach dem lokalen Cache-Aufbau in das Paket. So
bleiben Paketordner klein, sind zur Laufzeit aber weiterhin vollstaendige
PSADT-Pakete.

Standardaufruf:

```powershell
Invoke-AppDeployToolkit.exe -DeploymentType Install -DeployMode Silent -SuppressRebootPassThru
```

### Katalog

Der zentrale Katalog liegt unter:

```text
Framework\Config\catalog.json
```

Er definiert:

- Pakete
- Zielgruppen
- Ring-Versionen
- Retry-Policy
- Hash-Manifest-Pflicht
- Preflight-Defaults
- blockierte Versionen
- Rollback-Versionen
- Abhaengigkeiten
- Supersedence

### Client-Konfiguration

Lokal auf dem Client:

```text
C:\ProgramData\TierheimDeployment\client.json
```

Zentrale Overrides auf dem Share:

```text
Framework\Clients\<ClientId>.json
```

Der Agent liest zuerst die lokale Konfiguration und merged danach die zentrale
Client-Datei darueber. Dabei werden `clientId`, `shareRoot` und `localRoot`
nicht aus der zentralen Datei uebernommen.

### Agent

Der Agent ist:

```text
Framework\Agent\Invoke-TierheimDeploymentAgent.ps1
```

Er wird auf Clients per Scheduled Task ausgefuehrt. Die Installation dieses
Tasks erfolgt mit:

```text
Framework\Agent\Install-TierheimAgent.ps1
```

## Rollout-Modell

### Ringe

Ringe steuern die Geschwindigkeit des Rollouts:

```text
dev    frueher Test
pilot  kleine Testgruppe
broad  allgemeiner Rollout
```

Beispiel im Katalog:

```json
"rings": {
  "dev": "1.1.0",
  "pilot": "1.0.0",
  "broad": "1.0.0"
}
```

Damit bekommen nur Clients im Ring `dev` Version `1.1.0`.

### Deployment Groups

Deployment Groups steuern, welche Systeme ein Paket grundsaetzlich bekommen:

```json
"deploymentGroups": [
  "tierheim-standard",
  "tierheim-office"
]
```

Paket-Zielgruppen:

```json
"targets": {
  "groups": ["tierheim-office"],
  "features": ["windows", "x64"]
}
```

Ein Paket wird nur verarbeitet, wenn mindestens eine Gruppe passt und alle
geforderten Features vorhanden sind.

### Features

Features koennen automatisch erkannt oder in der Client-Konfiguration gesetzt
werden. Automatisch erkannt werden unter anderem:

- `windows`
- `x64` oder `x86`
- `windows10` oder `windows11`

Weitere Features koennen manuell gesetzt werden, zum Beispiel:

```json
"features": ["office-pc", "media-workstation"]
```

## Ablauf auf dem Client

Der Agent arbeitet in dieser Reihenfolge:

1. Lokale Client-Konfiguration laden
2. ShareRoot bestimmen
3. Katalog laden
4. Zentrale Client-Overrides laden
5. Systemfeatures und Inventar ermitteln
6. Wartungsfenster pruefen
7. Fuer jedes Paket Zielversion bestimmen
8. Client-Blocklisten und Pins auswerten
9. blockierte Versionen und Rollback auswerten
10. Gruppen und Features pruefen
11. Abhaengigkeiten pruefen
12. Paketpfad und Hash-Manifest pruefen
13. Detection ausfuehren
14. Preflight pruefen
15. Retry/Cooldown pruefen
16. Paket lokal cachen
17. Cache erneut per Hash pruefen
18. PSADT-Bootstrap-Scaffold in Cache kopieren
19. Supersedence ausfuehren
20. PSADT-Paket starten
21. Exit Code und Detection bewerten
22. Reboot-State schreiben
23. Status lokal und optional auf Share schreiben

## Paketintegritaet

Jede Paketversion benoetigt ein Hash-Manifest:

```text
package-manifest.json
```

Erzeugen:

```powershell
powershell.exe -ExecutionPolicy Bypass -File ".\Framework\Tools\New-PackageManifest.ps1" -PackagePath ".\GIMP\1.0.0"
```

Der Agent prueft:

- Paket auf dem Share
- Paket nach dem Kopieren im lokalen Cache

Bootstrap-Dateien werden bewusst nicht in Paketmanifesten aufgenommen. Sie
werden ueber den zentralen Scaffold validiert und bereitgestellt.

Geprueft werden:

- Dateipfad
- Dateigroesse
- SHA256-Hash

## Detection

Jede Paketversion braucht ein `detection.ps1`.

Regel:

```text
Exit Code 0 = Paket erkannt
anderer Exit Code = Paket nicht erkannt
```

Detection wird vor und nach der Installation ausgefuehrt.

## Retry und Cooldown

Globale Einstellung:

```json
"retryPolicy": {
  "maxAttempts": 3,
  "cooldownMinutes": 240
}
```

Bei fehlgeschlagenen Installationen schreibt der Client:

```text
C:\ProgramData\TierheimDeployment\State\retry-state.json
```

Nach Erreichen von `maxAttempts` wird dieselbe Paketversion nicht weiter
versucht, bis die Retry-State-Datei bereinigt oder eine andere Zielversion
freigegeben wird.

## Wartungsfenster

Installationen laufen nur innerhalb definierter Wartungsfenster.

Beispiel:

```json
"maintenanceWindows": [
  {
    "days": ["Monday", "Tuesday", "Wednesday", "Thursday", "Friday"],
    "start": "20:00",
    "end": "06:00"
  }
]
```

Fenster duerfen ueber Mitternacht laufen. Detection und Status werden auch
ausserhalb des Fensters ausgefuehrt; neue Installationen werden verschoben.

## Preflight-Checks

Preflight kann global oder paketweise gesetzt werden:

```json
"preflight": {
  "minimumDiskSpaceMb": 1024,
  "requireNoPendingReboot": false,
  "requireIdleSeconds": 900,
  "requireACPower": true
}
```

Unterstuetzte Checks:

- freier Speicher auf Systemlaufwerk
- kein Pending Reboot
- Mindest-Idle-Zeit
- Netzstrom bei mobilen Systemen

Wenn ein Check fehlschlaegt, bekommt das Paket den Status:

```text
deferred-preflight
```

## Pins und Blocklisten

### Client-Pin

Ein Client-Pin erzwingt eine Paketversion fuer einen bestimmten Client:

```json
"packagePins": {
  "GIMP": "1.0.0"
}
```

Pins ueberschreiben die Ring-Version.

### Client-Block

Ein Paket kann fuer einen Client blockiert werden:

```json
"blockedPackages": ["Audacity"]
```

Status:

```text
blocked-client
```

### Katalog-Block

Eine Version kann zentral blockiert werden:

```json
"blockedVersions": ["1.1.0"]
```

Optional mit Rollback:

```json
"rollbackVersion": "1.0.0"
```

Dann nutzt der Agent statt der blockierten Version die Rollback-Version.

## Abhaengigkeiten

Pakete koennen andere Pakete voraussetzen:

```json
"dependsOn": ["VC_Redist"]
```

Die Abhaengigkeit gilt als erfuellt, wenn deren Detection positiv ist. Fehlt sie,
wird die Installation verschoben:

```text
deferred-dependencies
```

## Supersedence

Ein Paket kann ein anderes Paket ersetzen:

```json
"supersedes": [
  {
    "id": "OldPDFTool",
    "version": "1.0.0",
    "uninstallArguments": "-DeploymentType Uninstall -DeployMode Silent -SuppressRebootPassThru"
  }
]
```

Der Agent prueft die Detection des alten Pakets und startet nur dann die
Deinstallation.

## Reboot-Management

PSADT-Reboot-Exit-Codes:

```text
3010 = Erfolg, Reboot erforderlich
1641 = Erfolg, Reboot initiiert
```

Der Agent schreibt bei Reboot-Anforderung:

```text
C:\ProgramData\TierheimDeployment\State\pending-reboot.json
```

Client-Policy:

```json
"rebootPolicy": {
  "allowAutomaticReboot": false,
  "onlyInMaintenanceWindow": true,
  "delaySeconds": 300
}
```

Automatische Neustarts sind standardmaessig deaktiviert.

## Reporting

### Textstatus

```powershell
powershell.exe -ExecutionPolicy Bypass -File ".\Framework\Tools\Get-DeploymentStatus.ps1"
```

Mit Paketdetails:

```powershell
powershell.exe -ExecutionPolicy Bypass -File ".\Framework\Tools\Get-DeploymentStatus.ps1" -ShowPackages
```

### HTML-Report

```powershell
powershell.exe -ExecutionPolicy Bypass -File ".\Framework\Tools\New-DeploymentStatusHtml.ps1"
```

Ausgabe:

```text
Framework\Reports\deployment-status.html
```

### Client-State

Clients schreiben ihren Status nach:

```text
C:\ProgramData\TierheimDeployment\State\<ClientId>.json
```

Wenn `writeShareState` aktiv ist, zusaetzlich nach:

```text
Framework\State\<ClientId>.json
```

Der State enthaelt:

- ClientId
- Ring
- Gruppen
- Features
- Inventar
- Pending-Reboot-Status
- Paketstatus
- Exit Codes
- Retry-Informationen

## AdminWeb mit Caddy

Die AdminWeb ist eine lokale Browser-Oberflaeche fuer den Admin-PC.

Start:

```powershell
powershell.exe -ExecutionPolicy Bypass -File ".\Framework\AdminWeb\Start-AdminWeb.ps1"
```

Mit explizitem Caddy-Pfad:

```powershell
powershell.exe -ExecutionPolicy Bypass -File ".\Framework\AdminWeb\Start-AdminWeb.ps1" -CaddyPath "C:\Tools\caddy.exe"
```

URL:

```text
http://127.0.0.1:8085
```

Stop:

```powershell
powershell.exe -ExecutionPolicy Bypass -File ".\Framework\AdminWeb\Stop-AdminWeb.ps1"
```

Funktionen:

- Clientstatus anzeigen
- Paketstatus anzeigen
- Ring-Version setzen
- Version blockieren
- Rollback-Version setzen
- Client-Pins schreiben
- Pakete fuer Clients blockieren
- Katalogvalidierung starten

Die AdminWeb schreibt:

```text
Framework\Config\catalog.json
Framework\Clients\<ClientId>.json
```

Vor Aenderungen an JSON-Dateien wird eine Backup-Datei mit Zeitstempel erzeugt.

Sicherheit:

- Caddy lauscht auf `127.0.0.1:8085`
- API lauscht auf `127.0.0.1:8787`
- Keine Authentisierung
- Nicht ins LAN oeffnen, solange keine Authentisierung davor liegt

## Tools

### New-PackageManifest.ps1

Erzeugt `package-manifest.json` fuer eine Paketversion.

```powershell
powershell.exe -ExecutionPolicy Bypass -File ".\Framework\Tools\New-PackageManifest.ps1" -PackagePath ".\GIMP\1.0.0"
```

### Validate-Catalog.ps1

Prueft Katalog und Paketstruktur.

```powershell
powershell.exe -ExecutionPolicy Bypass -File ".\Framework\Tools\Validate-Catalog.ps1"
```

### Get-DeploymentStatus.ps1

Zeigt Clientstatus aus `Framework\State`.

```powershell
powershell.exe -ExecutionPolicy Bypass -File ".\Framework\Tools\Get-DeploymentStatus.ps1"
```

### New-DeploymentStatusHtml.ps1

Erzeugt den HTML-Statusbericht.

```powershell
powershell.exe -ExecutionPolicy Bypass -File ".\Framework\Tools\New-DeploymentStatusHtml.ps1"
```

## Empfohlener Betriebsablauf

### Neue Paketversion vorbereiten

1. Neuen Versionsordner anlegen, z. B. `GIMP\1.1.0`
2. Paketspezifische PSADT-Dateien ablegen
3. Installer in `Files` ablegen
4. `detection.ps1` testen
5. Hash-Manifest erzeugen
6. Katalog validieren
7. Ring `dev` auf neue Version setzen

### Rollout promoten

1. Dev-Client pruefen
2. Status und Logs kontrollieren
3. `pilot` auf neue Version setzen
4. Pilot-Clients pruefen
5. `broad` auf neue Version setzen

### Defekte Version stoppen

1. Version in AdminWeb blockieren
2. Rollback-Version setzen
3. Katalog validieren
4. Clients laufen lassen
5. State und Logs pruefen

## Rechteempfehlung

Empfohlene Share-Rechte:

```text
Admins:
  Vollzugriff auf Framework\Config, Framework\Clients und Paketordner

Clients:
  Lesen auf Framework\Config
  Lesen auf Paketordner
  Schreiben nur auf Framework\State\<ClientId>.json

Normale Benutzer:
  kein Schreibrecht auf Framework oder Paketordner
```

Die konkrete ACL-Umsetzung ist bewusst nicht automatisiert, weil sie zur
vorhandenen Domäne, Share-Struktur und Benutzerverwaltung passen muss.

## Fehleranalyse

Wichtige Orte:

```text
C:\ProgramData\TierheimDeployment\Logs\agent.log
C:\ProgramData\TierheimDeployment\State\<ClientId>.json
C:\ProgramData\TierheimDeployment\State\retry-state.json
C:\ProgramData\TierheimDeployment\State\pending-reboot.json
Framework\State\<ClientId>.json
PSADT-Logpfad des jeweiligen Pakets
```

Typische Statuswerte:

```text
detected
installed
installed-reboot-required
deferred-maintenance-window
deferred-preflight
deferred-dependencies
deferred-cooldown
blocked-client
blocked-catalog
failed
failed-detection
failed-source-integrity
failed-cache-integrity
failed-max-retries
```

## Grenzen

Das Framework ist bewusst klein und serverlos. Es bietet keine:

- Benutzerverwaltung
- zentrale Datenbank
- Push-Installationen
- garantierte Echtzeitsteuerung
- integrierte Softwarequellen-Synchronisierung
- vollstaendige Rechteverwaltung

Fuer ca. 10 Clients ist diese Einfachheit ein Vorteil. Fuer groessere Umgebungen
waere ein vollwertiges Endpoint-Management-System sinnvoller.
