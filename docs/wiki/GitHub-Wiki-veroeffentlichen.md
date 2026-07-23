# GitHub Wiki Veroeffentlichen

Die Dateien in `docs/wiki` sind so aufgebaut, dass sie in ein GitHub-Wiki
uebernommen werden koennen.

## Variante 1: Manuell Kopieren

1. GitHub-Repository oeffnen.
2. Reiter `Wiki` oeffnen.
3. Erste Seite `Home` anlegen.
4. Inhalt aus `docs/wiki/Home.md` einfuegen.
5. Weitere Seiten mit denselben Dateinamen anlegen.
6. Inhalt jeweils aus dem Repository kopieren.
7. `_Sidebar.md` als Sidebar-Seite anlegen, falls GitHub sie nicht automatisch
   uebernimmt.

Diese Variante ist fuer den Anfang am einfachsten.

## Variante 2: Wiki Als Git-Repository Pflegen

GitHub-Wikis sind selbst Git-Repositories. Das Wiki kann geklont werden.

Beispiel:

```powershell
git clone https://github.com/matthiasbonn/psadt-deployment-framework.wiki.git
```

Danach koennen die Dateien aus `docs/wiki` in dieses Wiki-Repository kopiert,
committet und gepusht werden.

## Warum Die Dateien Trotzdem Im Haupt-Repository Liegen

Die Wiki-Dateien liegen bewusst auch im Haupt-Repository:

- Aenderungen sind zusammen mit dem Framework versioniert.
- Pull Requests koennen auch Doku verbessern.
- Das Wiki kann spaeter neu aufgebaut werden.
- Die Dokumentation geht nicht verloren, falls das Wiki deaktiviert wird.

## Empfehlung

Fuer dieses Projekt ist sinnvoll:

- `docs/wiki` bleibt die versionierte Quelle.
- Das GitHub-Wiki wird daraus befuellt.
- Groessere Doku-Aenderungen zuerst im Repository pflegen.
- Danach ins GitHub-Wiki uebernehmen.
