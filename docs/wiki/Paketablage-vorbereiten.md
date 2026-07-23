# Paketablage Vorbereiten

Die Paketablage ist der zentrale Ort, an dem Framework, Konfigurationen und
Pakete liegen.

## Moegliche Ablageorte

Geeignet sind:

- Windows-Dateiserver
- NAS
- OneDrive-Sync-Ordner
- pCloud-Sync-Ordner
- Google Drive for Desktop
- andere zuverlaessige Cloud-Sync-Loesungen

Fuer lokale Netzwerke ist ein SMB-Share oft am einfachsten. Fuer Vereinslaptops,
die selten im Vereinsnetz sind, ist ein Cloud-Sync-Ordner oft praktischer.

## Empfohlene Struktur

```text
SoftwareDeployment
  Framework
    Bootstrap
    Tools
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

Wichtig: `Framework` und `12-Tierheim` muessen nebeneinander liegen.

## Rechte Bei Einem Server-Share

Empfohlen:

```text
Clients oder Domain Computers: Lesen
Paketverantwortliche: Aendern
Admins: Vollzugriff
Normale Benutzer: kein Zugriff oder nur Lesen
```

Wenn Clients Status zurueckschreiben sollen, brauchen sie Schreibrechte auf:

```text
12-Tierheim\Framework\State
```

## Rechte Bei Cloud-Sync

Bei Cloud-Sync sollte nur ein kleiner Kreis Schreibrechte auf die Paketablage
haben. Clients sollten die Dateien normalerweise nur synchronisieren und lesen.

Wichtig:

- keine Installer direkt auf Clients bearbeiten
- keine halb fertigen Pakete in `broad` freigeben
- Sync-Status pruefen, bevor ein Paket getestet wird
- grosse Installer moeglichst ausserhalb der Arbeitszeit synchronisieren

## Was Gehoert Nicht In Git?

Installer-Binaries werden nicht ins Git-Repository aufgenommen.

Beispiele:

```text
.exe
.msi
.msp
.msu
.zip
.iso
```

Diese Dateien gehoeren in den jeweiligen `Files`-Ordner auf der Paketablage.
