# Fehlerbehebung

Diese Seite hilft bei typischen Problemen.

## Agent Startet Nicht

Pruefen:

- Wurde PowerShell als Administrator gestartet?
- Existiert `C:\ProgramData\TierheimDeployment`?
- Gibt es die geplante Aufgabe `Tierheim PSADT Deployment Agent`?
- Kann der Client die Paketablage erreichen?

## Paket Wird Nicht Installiert

Pruefen:

- Ist der Client im richtigen Ring?
- Hat der Client die passende Deployment Group?
- Ist das Paket im Katalog fuer diesen Ring freigegeben?
- Ist die Detection vielleicht schon erfolgreich?
- Ist das Paket auf dem Client geblockt?
- Gibt es einen Package Pin?

## Fehler Bei Cloud-Sync

Pruefen:

- Sind alle Paketdateien lokal synchronisiert?
- Ist OneDrive Files On-Demand deaktiviert oder der Ordner lokal verfuegbar?
- Ist der lokale Pfad im Client korrekt?
- Hat sich der Sync-Ordner verschoben?

## Hash-Fehler

Ein Hash-Fehler bedeutet meistens:

- Installer wurde nach dem Manifest geaendert
- Datei wurde nicht vollstaendig synchronisiert
- falsche Datei liegt im `Files`-Ordner

Loesung:

1. Datei pruefen.
2. Sync abwarten.
3. Manifest neu erzeugen.
4. Paket erneut testen.

## Installation Schlaegt Fehl

Pruefen:

- PSADT-Log lesen
- Exitcode notieren
- Installer manuell auf Testgeraet pruefen
- Detection-Skript pruefen
- Paket im Ring `dev` lassen, bis der Fehler geklaert ist

## Schneller Sicherheitsweg

Wenn eine neue Version Probleme macht:

- Version nicht nach `pilot` oder `broad` schieben
- problematische Version im Katalog blockieren
- auf bekannte funktionierende Version zurueckrollen
