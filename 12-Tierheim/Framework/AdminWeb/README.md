# Tierheim AdminWeb mit Caddy

Die AdminWeb ist eine lokale Admin-Oberflaeche fuer den Share-basierten
Deployment-Katalog. Caddy liefert die statische UI aus und leitet `/api/*` an
eine lokale PowerShell-API weiter.

```text
Browser -> Caddy http://127.0.0.1:8085 -> AdminApi http://127.0.0.1:8787
```

Die API bindet nur an `127.0.0.1`. Sie ist fuer den Admin-PC gedacht, nicht fuer
Clients.

## Starten

Voraussetzung: `caddy.exe` ist im `PATH` oder wird per `-CaddyPath` angegeben.

```powershell
powershell.exe -ExecutionPolicy Bypass -File ".\Framework\AdminWeb\Start-AdminWeb.ps1"
```

Mit explizitem Caddy-Pfad:

```powershell
powershell.exe -ExecutionPolicy Bypass -File ".\Framework\AdminWeb\Start-AdminWeb.ps1" -CaddyPath "C:\Tools\caddy.exe"
```

Danach im Browser oeffnen:

```text
http://127.0.0.1:8085
```

## Stoppen

```powershell
powershell.exe -ExecutionPolicy Bypass -File ".\Framework\AdminWeb\Stop-AdminWeb.ps1"
```

## Funktionen

- Clients und Paketstatus anzeigen
- Paketdetails ansehen
- Ring-Version fuer Paket setzen
- Paketversion zentral blockieren
- Rollback-Version setzen
- Client-Pin setzen
- Paket fuer einzelnen Client blockieren
- Katalogvalidierung aus der UI starten

## Geschriebene Dateien

Katalogaenderungen werden hier geschrieben:

```text
Framework\Config\catalog.json
```

Client-spezifische Overrides werden hier geschrieben:

```text
Framework\Clients\<ClientId>.json
```

Der Agent liest diese zentralen Client-Dateien beim naechsten Lauf und merged
sie ueber die lokale `client.json`. `clientId`, `shareRoot` und `localRoot`
werden dabei nicht ueberschrieben.

Vor jeder JSON-Aenderung erzeugt die API eine Backup-Datei mit Zeitstempel.

## Sicherheit

Diese Weboberflaeche ist bewusst lokal:

- Caddy lauscht auf `127.0.0.1:8085`
- Die Admin-API lauscht auf `127.0.0.1:8787`
- Es gibt keine Benutzerverwaltung
- Nicht auf `0.0.0.0` oder eine LAN-IP umstellen, solange keine Authentisierung davor liegt

