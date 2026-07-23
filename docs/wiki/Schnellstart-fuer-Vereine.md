# Schnellstart fuer Vereine

Diese Seite beschreibt den einfachsten Weg, das Framework in einem kleinen
Verein auszuprobieren.

## Ziel

Am Ende gibt es:

- eine zentrale Paketablage
- einen Test-Laptop im Ring `dev`
- einen Pilot-Laptop im Ring `pilot`
- eine einfache Grundlage fuer den spaeteren Rollout

## Schritt 1: Paketablage Anlegen

Lege einen zentralen Ordner an. Das kann ein Server-Share, ein NAS-Ordner oder
ein Cloud-Sync-Ordner sein.

Beispiele:

```text
\\SERVER\SoftwareDeployment
C:\Users\Verein\OneDrive\SoftwareDeployment
C:\Users\Verein\pCloud Drive\SoftwareDeployment
```

Wichtig: Auf den Clients muss der Pfad erreichbar sein.

## Schritt 2: Repository Ablegen

Lade das Repository herunter oder klone es direkt in die Paketablage:

```powershell
git clone https://github.com/matthiasbonn/psadt-deployment-framework.git "\\SERVER\SoftwareDeployment"
```

Ohne Git kann das Repository auch als ZIP von GitHub heruntergeladen und in den
Ordner entpackt werden.

## Schritt 3: Grundstruktur Pruefen

Diese Ordner muessen vorhanden sein:

```text
Framework
12-Tierheim
12-Tierheim\Framework
12-Tierheim\Framework\Config
12-Tierheim\Framework\Agent
```

## Schritt 4: Ersten Test-Client Einrichten

Auf dem Test-Laptop PowerShell als Administrator starten und den Agent
installieren:

```powershell
powershell.exe -ExecutionPolicy Bypass -File "\\SERVER\SoftwareDeployment\12-Tierheim\Framework\Agent\Install-TierheimAgent.ps1" -ShareRoot "\\SERVER\SoftwareDeployment\12-Tierheim" -Ring dev -DeploymentGroups tierheim-standard
```

Bei Cloud-Sync muss `-ShareRoot` auf den lokalen Sync-Pfad zeigen.

Beispiel:

```powershell
powershell.exe -ExecutionPolicy Bypass -File "C:\Users\Verein\OneDrive\SoftwareDeployment\12-Tierheim\Framework\Agent\Install-TierheimAgent.ps1" -ShareRoot "C:\Users\Verein\OneDrive\SoftwareDeployment\12-Tierheim" -Ring dev -DeploymentGroups tierheim-standard
```

## Schritt 5: Ersten Lauf Starten

Der Agent laeuft automatisch per geplanter Aufgabe. Fuer einen manuellen Test:

```powershell
powershell.exe -ExecutionPolicy Bypass -File "C:\ProgramData\TierheimDeployment\Invoke-TierheimDeploymentAgent.ps1"
```

## Schritt 6: Status Pruefen

Lokale Logs liegen hier:

```text
C:\ProgramData\TierheimDeployment\Logs
```

Wenn Statusdaten auf den Share geschrieben werden, liegen sie hier:

```text
12-Tierheim\Framework\State
```

## Schritt 7: Danach Pilot Und Broad Nutzen

Wenn der Test-Client funktioniert:

- einen echten Vereins-Laptop in den Ring `pilot` setzen
- neue Pakete zuerst in `dev` testen
- danach fuer `pilot` freigeben
- erst am Ende fuer `broad` freigeben

So bleiben Updates kontrollierbar.
