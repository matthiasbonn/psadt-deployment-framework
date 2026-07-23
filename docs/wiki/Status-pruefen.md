# Status Pruefen

Nach der Einrichtung sollte regelmaessig geprueft werden, ob Clients sauber
arbeiten.

## Lokale Logs

Auf jedem Client:

```text
C:\ProgramData\TierheimDeployment\Logs
```

Dort sieht man, welche Pakete geprueft, installiert oder uebersprungen wurden.

## Lokaler Cache

```text
C:\ProgramData\TierheimDeployment\Cache
```

Hier legt der Agent Pakete vor der Installation lokal ab.

## Zentraler Status

Wenn Statusrueckmeldung aktiviert ist:

```text
12-Tierheim\Framework\State
```

Dort liegt pro Client eine Statusdatei.

## HTML-Statusbericht

Das Framework kann aus den Statusdaten einen HTML-Bericht erzeugen.

Typischer Zielordner:

```text
12-Tierheim\Framework\Reports
```

## Was Sollte Geprueft Werden?

- Wann hat sich ein Client zuletzt gemeldet?
- Welche Pakete sind installiert?
- Gibt es Fehler?
- Gibt es verschobene Installationen?
- Gibt es Pending-Reboot-Hinweise?
- Sind alle Clients im richtigen Ring?

## Praktische Routine

Einmal pro Woche:

- Statusbericht oeffnen
- Fehler notieren
- betroffene Clients pruefen
- neue Versionen erst nach erfolgreichem Pilot ausrollen
