# PSADT Deployment Framework fuer Vereine

Willkommen im Wiki zum PSADT Deployment Framework.

Dieses Framework hilft kleinen Vereinen, NGOs, Tierheimen und sozialen
Einrichtungen dabei, Windows-Software auf mehreren Rechnern geordnet zu
installieren und aktuell zu halten. Es braucht keinen grossen
Deployment-Server. Die Pakete liegen auf einem Share oder in einem lokal
synchronisierten Ordner, zum Beispiel ueber OneDrive, pCloud oder Google Drive
for Desktop.

## Fuer Wen Ist Das Gedacht?

Das Framework passt gut, wenn:

- es ungefaehr 5 bis 30 Windows-Rechner gibt
- es keinen eigenen IT-Server fuer Softwareverteilung gibt
- Laptops auch ausserhalb des Vereinsnetzes genutzt werden
- Softwareupdates kontrollierter ablaufen sollen
- Installationen nachvollziehbar sein sollen
- ein kleiner Kreis die Paketablage pflegt

Es ersetzt keine Enterprise-Loesung wie Intune, MECM oder Baramundi. Es ist ein
pragmatischer Weg fuer kleine Umgebungen.

## Wie Funktioniert Es Einfach Erklaert?

```text
Paketablage enthaelt Softwarepakete und Freigaben
Client prueft regelmaessig, was fuer ihn gilt
Client kopiert passende Pakete lokal
Client installiert die Pakete mit PSAppDeployToolkit
Client schreibt optional Status zurueck
```

Die Rechner holen sich ihre Installationen selbst. Dadurch muessen sie nicht
dauerhaft im Vereinsnetz sein.

## Wichtige Seiten

- [Schnellstart fuer Vereine](Schnellstart-fuer-Vereine.md)
- [Paketablage vorbereiten](Paketablage-vorbereiten.md)
- [Cloud Sync mit OneDrive pCloud Google Drive](Cloud-Sync.md)
- [Ersten Client einrichten](Ersten-Client-einrichten.md)
- [Pakete aktualisieren](Pakete-aktualisieren.md)
- [Deployment Ringe einfach erklaert](Deployment-Ringe.md)
- [Gruppen und Laptop Typen](Gruppen-und-Laptop-Typen.md)
- [Status pruefen](Status-pruefen.md)
- [Fehlerbehebung](Fehlerbehebung.md)
- [Sicherheit und Berechtigungen](Sicherheit-und-Berechtigungen.md)
- [Begriffe einfach erklaert](Begriffe.md)
- [FAQ](FAQ.md)
- [GitHub Wiki veroeffentlichen](GitHub-Wiki-veroeffentlichen.md)

## Repository

Das Projekt liegt auf GitHub:

[https://github.com/matthiasbonn/psadt-deployment-framework](https://github.com/matthiasbonn/psadt-deployment-framework)

Bei Interesse, Fragen zur Einfuehrung oder Unterstuetzung bei der Anpassung an
die eigene Organisation kann Matthias Bonn kontaktiert werden:

[matthias.bonn@team-bonn.de](mailto:matthias.bonn@team-bonn.de)
