# FAQ

## Brauchen Wir Einen Server?

Nein. Ein Server-Share ist moeglich, aber nicht zwingend. Das Framework kann auch
mit einer lokal synchronisierten Paketablage arbeiten.

## Funktioniert Das Mit Vereinslaptops Unterwegs?

Ja, wenn die Paketablage ueber OneDrive, pCloud, Google Drive for Desktop oder
eine aehnliche Loesung lokal synchronisiert wird.

## Muessen Alle Rechner Immer Online Sein?

Nein. Die Clients pruefen beim naechsten Lauf, was fuer sie gilt. Wenn ein Laptop
laenger offline war, holt er spaeter nach, was freigegeben ist.

## Koennen Normale Benutzer Pakete Installieren?

Installationen brauchen normalerweise lokale Adminrechte oder laufen ueber die
geplante Aufgabe als `SYSTEM`.

## Was Passiert Bei Einem Fehler?

Der Fehler wird geloggt. Je nach Konfiguration versucht der Agent es spaeter
erneut oder wartet wegen Retry/Cooldown.

## Werden Installer In GitHub Gespeichert?

Nein. Installer-Binaries gehoeren auf die Paketablage, aber nicht ins
Repository.

## Ist Das Fuer Grosse Organisationen Gedacht?

Nein. Das Framework ist fuer kleine Umgebungen gedacht. Fuer grosse Umgebungen
sind professionelle Deployment- und MDM-Loesungen besser geeignet.

## Wer Kann Bei Der Einfuehrung Helfen?

Bei Interesse, Fragen zur Einfuehrung oder Unterstuetzung bei der Anpassung an
die eigene Organisation kann Matthias Bonn kontaktiert werden:

[matthias.bonn@team-bonn.de](mailto:matthias.bonn@team-bonn.de)
