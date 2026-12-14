# Grundbegriffe in einfachen Worten

Diese Seite erklärt die Wörter, die in den Befehlen und Anleitungen immer wieder vorkommen. Lesen Sie sie einmal ganz, danach dient sie zum Nachschlagen.

## Paket

Ein **Paket** ist ein Programm in einer bestimmten Version, fertig verpackt zum automatischen Installieren. Zum Beispiel „7-Zip 25.01“ oder „Firefox ESR 128.5“. Ein Paket enthält:

- den **Installer** des Herstellers (die `.msi` oder `.exe`, die Sie sonst doppelklicken würden),
- ein **PSADT-Skript**, das den Installer still aufruft, vorher das Programm schließt und Fehler sauber meldet,
- eine **Erkennung** (Detection): eine Regel, an der der PC merkt, ob das Programm schon installiert ist,
- eine Beschreibungsdatei `package.json` mit Name, Version und Einstellungen.

Im Repository liegen **70 fertige Pakete** unter `packages\`, darunter Firefox, Chrome, LibreOffice, Thunderbird, KeePassXC, VLC und viele Einstellungs-Pakete (`clientconfig-…`, z. B. Bildschirmsperre, Drucker, Netzlaufwerke). Nur die Installer müssen Sie selbst herunterladen, denn sie dürfen nicht ins Git.

> **Wichtig:** Ein veröffentlichtes Paket wird nie mehr verändert. Eine Korrektur ist immer eine neue Version oder eine neue „Revision“ (z. B. `25.01-r2`). So weiß jeder PC genau, was er bekommen hat.

## Zuweisung

Eine **Zuweisung** verbindet ein Paket mit einer Gruppe von PCs und sagt, was passieren soll. Es gibt vier Arten (im Befehl heißt das `-Intent`):

| Intent | Bedeutung | Beispiel |
| --- | --- | --- |
| `Required` | **Pflicht.** Wird automatisch installiert und aktuell gehalten | Firefox auf allen PCs |
| `Available` | **Angebot.** Erscheint im Software-Katalog, Mitarbeitende installieren es bei Bedarf selbst | GIMP, Audacity |
| `Uninstall` | **Entfernen.** Wird automatisch deinstalliert | altes Programm, das niemand mehr nutzen soll |
| `Excluded` | **Verbot.** Darf auf diesen PCs nie installiert werden, auch nicht über den Katalog | Spiele auf dem Kassen-PC |

Treffen mehrere Zuweisungen auf denselben PC, gilt: **Excluded schlägt Uninstall schlägt Required schlägt Available.** Bei mehreren Versionen gewinnt die höchste, die schon freigegeben ist.

## Kategorie

Eine **Kategorie** ist eine Gruppe von PCs. Software weisen Sie immer einer Kategorie zu, nie einem einzelnen PC. Es gibt zwei Sorten:

- **Automatische Kategorien:** Der PC gehört dazu, weil eine Eigenschaft passt. Beispiele aus der Vorlage: `Alle` (jeder PC), `Notebooks` (alle Laptops), `Kiosk` (PC-Name beginnt mit `KIOSK-`), `Win11`.
- **Manuelle Kategorien:** Sie ordnen den PC von Hand zu. Beispiele aus der Vorlage: `Admin`, `Buchhaltung`, `Marketing`.

Ein PC kann in mehreren Kategorien sein. Die Vorlage passt nicht zu jedem Verein. Für ein Tierheim wären zum Beispiel `Büro`, `Tierpflege`, `Empfang` und `Vorstand` sinnvoll. Wie Sie Kategorien anlegen, umbenennen und löschen, steht unter [Alltagsaufgaben](03-Alltagsaufgaben.md#kategorien-anpassen).

## Ring

Ein **Ring** legt fest, **wie früh** ein PC neue Software bekommt. Die Idee: Ein Update geht nie gleichzeitig an alle PCs. Es landet zuerst auf einem Test-PC. Wenn dort nichts kaputtgeht, folgen ein paar weitere PCs, und erst danach der Rest.

| Ring | Name | Bekommt neue Versionen … | Empfehlung für einen kleinen Verein |
| --- | --- | --- | --- |
| 0 | Test | sofort | Ihr Test-PC oder Ihre Test-VM |
| 1 | Pilot | 2 Tage später | 1 bis 2 PCs von Leuten, die Probleme melden (z. B. Ihr eigener Vereins-Laptop) |
| 2 | Breit | 7 Tage später | alle normalen PCs. **Standard für neue PCs** |
| 3 | Kritisch | nur, wenn Sie es ausdrücklich freigeben | PCs, die nie ausfallen dürfen: Spendenverwaltung, Kasse, Tierarzt-Software |

„2 Tage später“ zählt ab dem Tag, an dem Sie die Zuweisung angelegt haben. Sie müssen also nicht nach zwei Tagen wiederkommen: Der Rest passiert von selbst.

## Notbremse

Merken Sie im Test- oder Pilot-Ring, dass ein Update Probleme macht, ziehen Sie die **Notbremse** (`Suspend-SWDistAssignment`). Dann bekommt **kein weiterer PC** diese Version. PCs, die sie schon haben, behalten sie. Alle anderen bleiben bei ihrer bisherigen Version. Mit `Resume-SWDistAssignment` geht es weiter.

## Wartungsfenster und Deadline

- **Wartungsfenster:** Zeiten, in denen Pflicht-Software installiert werden darf. In der Vorlage: werktags 12 bis 13 Uhr und 18 bis 24 Uhr, am Wochenende ganztags. So wird niemand mitten in der Arbeit unterbrochen. Software aus dem Katalog installiert sofort, weil die Person sie ja selbst angefordert hat.
- **Neustart:** Verlangt eine Installation einen Neustart, startet der PC im Wartungsfenster nach 5 Minuten Vorwarnung neu. Außerhalb des Fensters wartet er.
- **Deadline:** Ein Datum, ab dem die Installation nicht mehr verschoben werden kann. Vorher dürfen Mitarbeitende im Hinweisfenster „Später“ klicken (bei den mitgelieferten Paketen bis zu 3-mal). Nach der Deadline installiert der PC beim nächsten Lauf, auch außerhalb des Wartungsfensters und ohne „Später“-Knopf. Für Sicherheitsupdates sinnvoll, sonst optional.

Programme, die jemand über den Katalog installiert hat, hält SWDist ebenfalls aktuell: Kommt eine neue Version dazu, wird sie im Wartungsfenster nachgezogen.

## Freigabe-Ordner, Repository, Inbox

Auf dem Freigabe-Ordner gibt es drei Bereiche:

| Ordner | Wer schreibt | Inhalt |
| --- | --- | --- |
| `Repository\` | nur Sie (Admin) | Pakete, Zuweisungen, Ringe, Kategorien, Katalog. Die PCs lesen hier nur |
| `Inbox\` | die PCs | Statusmeldungen, Logs, Anmeldungen neuer PCs |
| `Admin\` | nur Sie | Ablage zum Vorbereiten (`Staging`), Verlauf (`History`) |

Die PCs melden sich mit einem eigenen Konto `swdist-client` am Freigabe-Ordner an. Sie selbst arbeiten mit dem Konto `swdist-admin`. Beide Konten legt das Einrichtungsskript an.

## Signierung

Wer im `Repository\` schreiben kann, könnte auf allen PCs beliebige Programme mit vollen Rechten ausführen. Deshalb unterschreibt (signiert) SWDist jede Regel und jedes Paket mit einem **Zertifikat**, das nur Sie haben. Die PCs prüfen die Unterschrift und ignorieren alles, was nicht von Ihnen stammt.

Für Sie bedeutet das im Alltag: **nichts**. Die Admin-Befehle unterschreiben automatisch. Wichtig ist nur:

- Das Zertifikat liegt auf Ihrem Admin-PC und als Sicherung (`.pfx`-Datei) auf einem USB-Stick im Tresor.
- Geht das Zertifikat verloren, müssen Sie auf **jedem** PC den Agent neu einrichten. Sichern Sie es also.
- Ändern Sie Dateien im `Repository\` nie von Hand im Explorer. Für Kategorien, Wartungsfenster und Ringe gibt es eigene Befehle (siehe [Alltagsaufgaben](03-Alltagsaufgaben.md#kategorien-anpassen)), die automatisch unterschreiben.

## PowerShell in fünf Minuten

Alle Admin-Aufgaben erledigen Sie in **Windows PowerShell** (blaues Fenster, nicht „PowerShell 7“ nötig).

1. **Öffnen als Administrator:** Startmenü → „PowerShell“ tippen → Rechtsklick auf „Windows PowerShell“ → „Als Administrator ausführen“. Für die Einrichtung von PCs und Server ist das Pflicht. Für die täglichen Admin-Befehle reicht ein normales Fenster.
2. **In den Repository-Ordner wechseln:** `cd C:\SWDist` (oder wo Sie das Repository abgelegt haben). Alle Befehle in diesem Handbuch gehen davon aus, dass Sie dort stehen.
3. **Skripte erlauben** (nur für dieses Fenster): `Set-ExecutionPolicy -Scope Process Bypass -Force`
4. **Admin-Befehle laden** (in jedem neuen Fenster einmal):
   ```powershell
   Import-Module .\src\SWDist.Admin\SWDist.Admin.psd1
   Set-SWDistShare -Path \\FS01\SWDist$
   ```
5. **Hilfe zu einem Befehl:** `Get-Help Add-SWDistAssignment -Full`

Lesehilfe für die Beispiele:

- `\\FS01\SWDist$` ersetzen Sie durch den Namen Ihres Servers und Freigabe-Ordners.
- Text in spitzen Klammern wie `<Thumbprint>` ersetzen Sie durch Ihren eigenen Wert, **ohne** die Klammern.
- Zeilen, die mit `#` beginnen, sind Kommentare. Die müssen Sie nicht abtippen.
- `|` (senkrechter Strich) reicht das Ergebnis eines Befehls an den nächsten weiter.
- Ein Befehl, der nichts ausgibt, hat meist einfach funktioniert. Rote Schrift heißt Fehler: Lesen Sie die erste rote Zeile, dort steht fast immer der Grund.

## Kurzes Wörterbuch

| Begriff | Bedeutung |
| --- | --- |
| Agent | Programm auf jedem PC, das alle 2 Stunden nachsieht und installiert |
| Bootstrap | Die gemeinsamen PSADT-Dateien, die jedes Paket braucht. Einmal zentral abgelegt, nicht in jedem Paket |
| ClientId | Eindeutige Kennung eines PCs, damit zwei PCs mit gleichem Namen sich nicht in die Quere kommen |
| Detection | Prüfregel: Ist das Programm in der richtigen Version installiert? |
| Exit-Code | Zahl, die ein Installer am Ende zurückgibt. `0` = Erfolg, `3010` = Erfolg, aber Neustart nötig |
| Log | Protokolldatei. Auf jedem PC unter `C:\ProgramData\SWDist\Logs\` |
| PSADT | PowerShell App Deployment Toolkit, das Werkzeug, das die Installation durchführt |
| Revision | Korrektur eines Pakets ohne neue Programmversion (`-r1`, `-r2`, …) |
| Share | Netzwerkfreigabe, hier der Freigabe-Ordner `\\Server\SWDist$`. Das `$` versteckt ihn in der Netzwerkumgebung |
| Staging | Vorbereitungsordner für Pakete, die noch nicht veröffentlicht sind |
| Thumbprint | Fingerabdruck des Signaturzertifikats, eine lange Zeichenkette aus Ziffern und Buchstaben A bis F |
