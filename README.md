# Windows Software Packages

Share-basierte Windows-Softwarepakete und PSADT-Deployment-Frameworks fuer kleine Umgebungen.

Dieses Repository enthaelt Paketdefinitionen, PSAppDeployToolkit-Skripte,
Deployment-Metadaten, Dokumentation und Hilfswerkzeuge. Installer-Binaries
werden bewusst nicht versioniert und bleiben auf dem Deployment-Share.

## Schwerpunkt

Der aktuell ausgebaute Bereich ist:

```text
12-Tierheim
```

Darin liegt ein serverloses PSADT-Deployment-Framework fuer ca. 10 Windows-Clients.
Es arbeitet pull-basiert vom Share und unterstuetzt:

- PSAppDeployToolkit-Pakete
- zentrales PSADT-Bootstrap-Toolkit fuer alle Paketbereiche
- Deployment Groups
- Rollout-Ringe wie `dev`, `pilot`, `broad`
- lokale Paket-Caches
- SHA256-Hash-Manifeste
- Katalogvalidierung
- Retry und Cooldown
- Wartungsfenster
- Client-Pins und Blocklisten
- Rollback-Versionen
- Paket-Abhaengigkeiten
- Preflight-Checks
- Supersedence
- Reboot-State
- Client-Inventar
- Statusreports
- lokale Caddy-Adminoberflaeche

## Repository-Struktur

```text
00-Baseline
01-Office
02-Security
03-Backup
04-BrowserUX
05-Branding
06-Maintenance
07-Repair
08-Inventory
09-Drivers
10-Onboarding
11-Offboarding
12-Tierheim
13-Governance
```

Der Bereich `12-Tierheim` enthaelt das Framework:

```text
Framework
  Bootstrap
    PackageScaffold
  Tools

12-Tierheim
  Framework
    Agent
    AdminWeb
    Clients
    Config
    Logs
    Reports
    State
    Tools
    DOCUMENTATION.md
    README.md
```

## Dokumentation

Ausfuehrliche Dokumentation:

[12-Tierheim/Framework/DOCUMENTATION.md](12-Tierheim/Framework/DOCUMENTATION.md)

Einsatzanleitung:

[EINSATZ.md](EINSATZ.md)

Blogartikel zur Vorstellung des Frameworks:

[BLOG-ARTIKEL.md](BLOG-ARTIKEL.md)

Wiki-Vorlagen fuer Vereine:

[docs/wiki/Home.md](docs/wiki/Home.md)

Schnellstart:

[12-Tierheim/Framework/README.md](12-Tierheim/Framework/README.md)

AdminWeb mit Caddy:

[12-Tierheim/Framework/AdminWeb/README.md](12-Tierheim/Framework/AdminWeb/README.md)

## Installer-Binaries

Installer und heruntergeladene Payloads werden nicht in Git aufgenommen.

Ignoriert werden unter anderem Dateien unter `**/Files/**` mit Endungen wie:

```text
.exe
.msi
.msp
.msu
.appx
.msix
.cab
.iso
.zip
.7z
.rar
```

Die echten Installer-Dateien gehoeren auf den Deployment-Share, nicht ins
Repository. Versioniert werden sollen dagegen:

- PSADT-Skripte
- Detection-Skripte
- Paket-Metadaten
- Hash-Manifeste
- Konfigurationen
- Dokumentation
- Admin- und Reporting-Tools

Das generische PSADT-Toolkit wird nicht mehr pro Paket dupliziert. Es liegt
zentral unter:

```text
Framework\Bootstrap\PackageScaffold
```

Die Datei `Framework\Bootstrap\PackageScaffold\bootstrap.json` versioniert den
Scaffold und die verwendete PSADT-Version.

Der Agent kopiert diesen Scaffold beim lokalen Cache-Aufbau in das Paket, bevor
`Invoke-AppDeployToolkit.exe` gestartet wird.

Wichtig: Der Deployment-Share sollte die Repository-Wurzel bereitstellen, damit
`Framework` neben `12-Tierheim` erreichbar ist. Der Tierheim-Agent kann weiter
mit `-ShareRoot ".\12-Tierheim"` arbeiten; der Bootstrap-Pfad zeigt dann relativ
auf `..\Framework\Bootstrap\PackageScaffold`.

## Typischer Arbeitsablauf

1. Paketordner oder neue Paketversion erstellen
2. Installer lokal im `Files`-Ordner auf dem Share ablegen
3. Detection-Skript testen
4. Hash-Manifest erzeugen
5. Katalog validieren
6. Ring `dev` auf neue Version setzen
7. Pilot und Broad nach erfolgreichem Test anheben

Beispiel:

```powershell
powershell.exe -ExecutionPolicy Bypass -File ".\Framework\Tools\New-PackageManifest.ps1" -PackagePath ".\12-Tierheim\GIMP\1.0.0"
powershell.exe -ExecutionPolicy Bypass -File ".\12-Tierheim\Framework\Tools\Validate-Catalog.ps1" -ShareRoot ".\12-Tierheim"
powershell.exe -ExecutionPolicy Bypass -File ".\Framework\Tools\Test-PackageRepository.ps1"
```

## AdminWeb

Die lokale Adminoberflaeche nutzt Caddy fuer die statische UI und eine lokale
PowerShell-API fuer Katalogaenderungen.

Start:

```powershell
powershell.exe -ExecutionPolicy Bypass -File ".\12-Tierheim\Framework\AdminWeb\Start-AdminWeb.ps1"
```

Mit explizitem Caddy-Pfad:

```powershell
powershell.exe -ExecutionPolicy Bypass -File ".\12-Tierheim\Framework\AdminWeb\Start-AdminWeb.ps1" -CaddyPath "C:\Tools\caddy.exe"
```

URL:

```text
http://127.0.0.1:8085
```

## Sicherheit

Dieses Repository enthaelt Betriebslogik fuer Softwareverteilung. Vor Nutzung in
Produktionsumgebungen sollten mindestens folgende Punkte geprueft werden:

- Share-Rechte fuer Clients und Admins
- keine Installer-Binaries im Git-Repository
- keine geheimen Werte in Client-Konfigurationen
- AdminWeb nur lokal nutzen
- PSADT-Skripte und Detection-Regeln vor Rollout testen
- Katalog vor Ring-Promotion validieren

## Status

Das Framework ist fuer kleine, kontrollierte Windows-Umgebungen gedacht. Es ist
kein Ersatz fuer Enterprise Endpoint Management, bietet aber eine robuste,
serverlose Grundlage fuer PSADT-basierte Paketverteilung.
