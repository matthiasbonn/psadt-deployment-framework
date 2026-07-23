# Sicherheit Und Berechtigungen

Softwareverteilung braucht klare Regeln, auch in kleinen Vereinen.

## Grundsatz

Nur wenige Personen sollten Pakete aendern duerfen. Viele Personen duerfen sie
lesen, aber nicht veraendern.

## Server-Share

Empfohlene Rechte:

```text
Clients: Lesen
Paketverantwortliche: Aendern
Admins: Vollzugriff
Normale Benutzer: kein Zugriff
```

Statusordner:

```text
12-Tierheim\Framework\State
```

Wenn Clients Status schreiben sollen, brauchen sie dort Schreibrechte.

## Cloud-Sync

Bei Cloud-Sync ist besonders wichtig:

- nur vertrauenswuerdige Personen duerfen schreiben
- Paketablage nicht mit privaten Geraeten teilen
- geloeschte Dateien koennen sich auf alle Clients synchronisieren
- Versionen lieber neu anlegen als bestehende Ordner zu ueberschreiben
- Wiederherstellung der Cloud-Loesung kennen

## GitHub

In GitHub gehoeren:

- Skripte
- Konfigurationen
- Manifeste
- Dokumentation
- Hilfswerkzeuge

Nicht in GitHub gehoeren:

- Installer-Binaries
- Lizenzdateien mit vertraulichen Schluesseln
- Zugangsdaten
- interne Passwoerter
- personenbezogene Client-Daten

## Empfehlung

Vor dem produktiven Einsatz:

- Test-Client nutzen
- Backup der Paketablage einrichten
- Verantwortliche festlegen
- Aenderungen dokumentieren
- keine ungeprueften Installer verteilen
