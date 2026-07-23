# Gruppen Und Laptop Typen

Deployment Groups beschreiben, welche Art von Rechner ein Client ist.

## Einfache Gruppen

Fuer einen kleinen Verein reichen oft wenige Gruppen:

```text
verein-standard
verein-office
verein-notebook
verein-verwaltung
verein-empfang
```

Im Tierheim-Beispiel:

```text
tierheim-standard
tierheim-office
tierheim-notebook
tierheim-verwaltung
```

## Beispiel

Ein Empfangsrechner koennte diese Gruppen haben:

```text
tierheim-standard
tierheim-empfang
```

Ein Verwaltungsnotebook:

```text
tierheim-standard
tierheim-office
tierheim-notebook
```

## Warum Gruppen Nuetzlich Sind

Nicht jeder Rechner braucht jedes Paket.

Beispiele:

- PDF-Reader fuer alle
- Office nur fuer Buero und Verwaltung
- Scanner-Software nur am Empfang
- Spezialsoftware nur fuer bestimmte Rechner

## Nicht Zu Viele Gruppen

Am Anfang lieber wenige Gruppen verwenden. Zu viele Gruppen machen die Pflege
schwerer.

Empfehlung:

- `standard` fuer alle
- eine Gruppe fuer Office-Arbeitsplaetze
- eine Gruppe fuer mobile Geraete
- Spezialgruppen nur bei echtem Bedarf
