# Ersten Client Einrichten

Diese Seite beschreibt, wie ein erster Windows-Client eingerichtet wird.

## Voraussetzungen

Auf dem Client wird benoetigt:

- Windows mit PowerShell
- lokale Administratorrechte
- Zugriff auf die Paketablage
- bei Cloud-Sync ein voll synchronisierter lokaler Ordner

## Ring Auswaehlen

Fuer den ersten Test immer `dev` verwenden.

```text
dev    Testgeraet
pilot  kleiner echter Test
broad  regulaerer Rollout
```

## Deployment Group Auswaehlen

Fuer einfache Umgebungen reicht am Anfang:

```text
tierheim-standard
```

Spaeter koennen weitere Gruppen ergaenzt werden, zum Beispiel:

```text
tierheim-office
tierheim-verwaltung
tierheim-notebook
```

## Installation Bei Server-Share

PowerShell als Administrator starten:

```powershell
powershell.exe -ExecutionPolicy Bypass -File "\\SERVER\SoftwareDeployment\12-Tierheim\Framework\Agent\Install-TierheimAgent.ps1" -ShareRoot "\\SERVER\SoftwareDeployment\12-Tierheim" -Ring dev -DeploymentGroups tierheim-standard
```

## Installation Bei Cloud-Sync

Beispiel mit OneDrive:

```powershell
powershell.exe -ExecutionPolicy Bypass -File "C:\Users\Verein\OneDrive\SoftwareDeployment\12-Tierheim\Framework\Agent\Install-TierheimAgent.ps1" -ShareRoot "C:\Users\Verein\OneDrive\SoftwareDeployment\12-Tierheim" -Ring dev -DeploymentGroups tierheim-standard
```

## Was Wird Lokal Angelegt?

```text
C:\ProgramData\TierheimDeployment
  Cache
  Logs
  State
  client.json
  Invoke-TierheimDeploymentAgent.ps1
```

Ausserdem wird eine geplante Aufgabe erstellt:

```text
Tierheim PSADT Deployment Agent
```

## Manueller Testlauf

```powershell
powershell.exe -ExecutionPolicy Bypass -File "C:\ProgramData\TierheimDeployment\Invoke-TierheimDeploymentAgent.ps1"
```

## Ergebnis Pruefen

Pruefen:

- Wurde die geplante Aufgabe erstellt?
- Gibt es Logs unter `C:\ProgramData\TierheimDeployment\Logs`?
- Wurde ein Paket in den lokalen Cache kopiert?
- Steht der Client im Statusordner, falls Statusrueckmeldung aktiviert ist?
