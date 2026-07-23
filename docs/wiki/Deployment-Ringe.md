# Deployment Ringe Einfach Erklaert

Ringe helfen dabei, Updates nicht sofort auf allen Rechnern zu installieren.

## Die Drei Standard-Ringe

```text
dev    fuer Testgeraete
pilot  fuer wenige echte Arbeitsgeraete
broad  fuer alle regulaeren Clients
```

## Warum Ringe Wichtig Sind

Neue Softwareversionen koennen Fehler enthalten. Mit Ringen wird eine Version
schrittweise verteilt.

Beispiel:

```text
Tag 1: Version 1.1.0 nur auf dev
Tag 3: Version 1.1.0 auf pilot
Tag 7: Version 1.1.0 auf broad
```

## Beispiel Im Katalog

```json
"rings": {
  "dev": "1.1.0",
  "pilot": "1.0.0",
  "broad": "1.0.0"
}
```

Nur Testgeraete bekommen hier `1.1.0`.

Nach erfolgreichem Test:

```json
"rings": {
  "dev": "1.1.0",
  "pilot": "1.1.0",
  "broad": "1.0.0"
}
```

Danach:

```json
"rings": {
  "dev": "1.1.0",
  "pilot": "1.1.0",
  "broad": "1.1.0"
}
```

## Empfehlung Fuer Vereine

- mindestens ein Test-Laptop im Ring `dev`
- ein echter Arbeitsplatz im Ring `pilot`
- alle anderen im Ring `broad`

So bleibt der Aufwand klein, aber Updates werden trotzdem getestet.
