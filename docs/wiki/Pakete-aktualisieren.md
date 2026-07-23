# Pakete Aktualisieren

Diese Seite beschreibt, wie eine neue Softwareversion vorbereitet und
kontrolliert verteilt wird.

## Grundregel

Eine bestehende aktive Paketversion sollte nicht einfach ueberschrieben werden.
Besser ist eine neue Versionsnummer.

Beispiel:

```text
GIMP\1.0.0
GIMP\1.1.0
```

## Ablauf

1. Bestehende Paketversion kopieren.
2. Neue Version als neuen Ordner anlegen.
3. Neuen Installer in `Files` ablegen.
4. `Invoke-AppDeployToolkit.ps1` anpassen.
5. `detection.ps1` pruefen.
6. Manifest neu erzeugen.
7. Katalog zuerst auf `dev` setzen.
8. Testen.
9. Danach auf `pilot` setzen.
10. Erst danach auf `broad` setzen.

## Manifest Erzeugen

```powershell
powershell.exe -ExecutionPolicy Bypass -File ".\Framework\Tools\New-PackageManifest.ps1" -PackagePath ".\12-Tierheim\GIMP\1.1.0"
```

Das Manifest enthaelt Hashwerte. Damit erkennt der Client, ob Dateien vollstaendig
und unveraendert sind.

## Katalog Validieren

Vor jeder Freigabe:

```powershell
powershell.exe -ExecutionPolicy Bypass -File ".\12-Tierheim\Framework\Tools\Validate-Catalog.ps1" -ShareRoot ".\12-Tierheim"
```

Erwartet:

```text
Catalog validation OK.
```

## Gute Praxis

- neue Version immer erst in `dev`
- niemals direkt in `broad`
- bei Cloud-Sync warten, bis alle Dateien synchronisiert sind
- bei Fehlern Version blockieren oder auf Rollback-Version zeigen lassen
- alte funktionierende Versionen nicht sofort loeschen
