# Softwareverteilung fuer kleine NGOs ohne grossen Deployment-Server

Viele kleine gemeinnuetzige Organisationen arbeiten mit einer sehr praktischen
Realitaet: einige Windows-Clients, wenig IT-Zeit, begrenztes Budget und trotzdem
der Anspruch, Systeme sicher, nachvollziehbar und aktuell zu halten.

Genau fuer dieses Umfeld ist das PSADT Deployment Framework entstanden. Es ist
ein leichtgewichtiges, share-basiertes Framework fuer Windows-Softwareverteilung,
das ohne zentralen Deployment-Server auskommt und trotzdem wichtige Konzepte aus
professionellen Softwareverteilungsloesungen mitbringt.

Das Projekt ist auf GitHub verfuegbar:

[https://github.com/matthiasbonn/psadt-deployment-framework](https://github.com/matthiasbonn/psadt-deployment-framework)

## Das Problem in kleinen Organisationen

In NGOs, Vereinen, Tierheimen, sozialen Einrichtungen oder kleinen
Hilfsorganisationen gibt es oft keine voll ausgebaute IT-Infrastruktur. Ein
Microsoft Configuration Manager, Intune, eine MDM-Plattform oder ein anderer
zentraler Deployment-Server ist entweder zu teuer, zu aufwendig oder fuer zehn
bis zwanzig Clients schlicht ueberdimensioniert.

Trotzdem muessen typische Aufgaben geloest werden:

- Software muss auf mehreren Computern gleich installiert werden.
- Updates sollen nicht vergessen werden.
- Neue Versionen sollen zuerst getestet werden.
- Nicht jeder Client braucht jedes Paket.
- Installationen sollen nachvollziehbar bleiben.
- Fehler sollen sichtbar werden.
- Installer-Dateien sollen nicht ungeordnet auf einzelnen PCs liegen.

Der klassische manuelle Weg funktioniert anfangs, wird aber schnell
unuebersichtlich: ein USB-Stick hier, ein Download dort, verschiedene Versionen
auf verschiedenen Rechnern und niemand weiss mehr genau, was wo installiert ist.

## Die Idee: Clients holen sich ihre Pakete selbst

Das Framework verfolgt bewusst einen einfachen Ansatz: Es gibt keinen zentralen
Serverdienst, keine Datenbank und keinen komplexen Agent-Stack. Die Pakete liegen
auf einem Share oder in einer lokal synchronisierten Paketablage. Die
Windows-Clients pruefen regelmaessig selbst, welche Pakete fuer sie freigegeben
sind, und installieren neue Versionen automatisch.

Das passt sehr gut zu kleinen Umgebungen, weil die vorhandene Infrastruktur
genutzt wird:

- ein Dateiserver oder NAS als Paketablage
- alternativ ein lokal synchronisierter Ordner aus OneDrive, pCloud, Google
  Drive for Desktop oder einer vergleichbaren Loesung
- PowerShell auf den Windows-Clients
- geplante Aufgaben fuer den regelmaessigen Lauf
- PSAppDeployToolkit als bewaehrter Installationsrahmen

Die Clients arbeiten pull-basiert. Das bedeutet: Nicht ein Server drueckt
Software auf die Systeme, sondern jeder Client schaut nach, was fuer ihn gilt.
Das reduziert Komplexitaet und macht das System robuster, besonders in
Umgebungen, in denen Geraete nicht dauerhaft online sind.

Das ist gerade fuer Vereinslaptops interessant, die nicht regelmaessig im
lokalen Netzwerk sind. Wenn die Paketablage ueber OneDrive, pCloud, Google Drive
oder eine aehnliche Sync-Loesung lokal auf dem Geraet bereitsteht, kann der
Client auch ausserhalb des Vereinsnetzes neue freigegebene Pakete erkennen und
installieren. Wichtig ist dabei, dass der Sync abgeschlossen ist, bevor die
Installation startet, und dass Paketmanifest sowie Hashpruefung genutzt werden.
So wird vermieden, dass unvollstaendig synchronisierte Installer verarbeitet
werden.

## Warum PSAppDeployToolkit?

Das Framework setzt auf PSAppDeployToolkit, kurz PSADT. PSADT ist in vielen
Windows-Umgebungen etabliert, weil es Installationen standardisiert und typische
Aufgaben rund um Softwarepakete vereinfacht.

Dazu gehoeren unter anderem:

- einheitliche Installations- und Deinstallationslogik
- saubere Protokollierung
- pruefbare Detection-Skripte
- kontrollierte Neustartbehandlung
- klare Trennung von Installer-Dateien, Skripten und Metadaten

Statt fuer jedes Paket das komplette Toolkit zu duplizieren, nutzt dieses
Framework ein zentrales Bootstrap-Konzept. Das eigentliche PSADT-Scaffold liegt
einmal zentral im Repository. Paketversionen enthalten nur noch die
paketspezifischen Dateien wie Installationsskript, Detection-Skript,
Manifestdaten und Installer-Payloads.

Das macht das Repository uebersichtlicher, reduziert doppelte Dateien und sorgt
dafuer, dass Pakete konsistenter aufgebaut sind.

## Deployment Groups und Ringe

Ein wichtiger Punkt fuer NGOs ist kontrolliertes Ausrollen. Updates sollen nicht
blind auf allen Systemen landen. Gleichzeitig soll der Prozess nicht so komplex
werden, dass niemand ihn mehr pflegt.

Das Framework unterstuetzt deshalb Deployment Groups und Rollout-Ringe.

Deployment Groups beschreiben, welche Systeme welche Art von Software erhalten.
Beispiele:

- Bueroarbeitsplaetze
- Verwaltungsrechner
- Tierpflege- oder Stationssysteme
- Kassen- oder Empfangsgeraete
- Notebooks fuer mobile Arbeit

Ringe beschreiben, wie breit eine Version ausgerollt wird:

- `dev` fuer Entwicklung und erste Tests
- `pilot` fuer wenige ausgewaehlte Clients
- `broad` fuer die allgemeine Verteilung

Damit kann eine neue Paketversion zuerst auf einem Testsystem laufen, danach auf
einigen Pilotgeraeten und erst spaeter auf allen passenden Clients. Gerade fuer
Organisationen ohne grosse IT-Abteilung ist das wertvoll, weil Fehler frueh
auffallen, bevor sie den Alltag stoeren.

## Automatische Updates ohne Kontrollverlust

Sobald eine neue Version eines Pakets im Katalog freigegeben ist, koennen die
Clients sie automatisch installieren. Dabei bleibt die Kontrolle aber beim
Betreiber des Shares.

Eine neue Version wird nicht dadurch verteilt, dass irgendwo ein Installer
heruntergeladen wurde. Sie wird verteilt, wenn Paketdateien, Manifest, Detection
und Katalog sauber gepflegt sind. Dadurch entsteht ein klarer Ablauf:

1. Paket vorbereiten.
2. Installer im `Files`-Ordner ablegen.
3. Manifest und Hashes erzeugen.
4. Paket validieren.
5. Version fuer `dev`, `pilot` oder `broad` freigeben.
6. Clients installieren die passende Version beim naechsten Lauf.

Das bringt Ordnung in einen Bereich, der in kleinen Organisationen sonst oft
nebenbei erledigt wird.

## Nutzen fuer NGOs

Der groesste Nutzen liegt nicht in technischer Raffinesse, sondern in
Verlaesslichkeit. Das Framework hilft dabei, Softwarepflege zu einem
wiederholbaren Prozess zu machen.

Konkret profitieren NGOs von:

- weniger manuellen Installationen auf einzelnen PCs
- besserer Nachvollziehbarkeit von Softwarestaenden
- kontrollierten Tests vor breitem Rollout
- geringeren Anforderungen an Serverinfrastruktur
- klaren Paketstrukturen
- wiederverwendbaren PSADT-Paketen
- zentralen Logs und Statusinformationen
- besserer Vorbereitung auf Audits, Datenschutz- und Sicherheitsanforderungen

Besonders wichtig: Das Framework ist nicht darauf ausgelegt, eine grosse
Enterprise-Plattform zu ersetzen. Es soll genau die Luecke schliessen, die in
kleinen Umgebungen haeufig existiert: mehr Struktur als Handarbeit, aber weniger
Aufwand als ein vollwertiges Enterprise-Deployment-System.

## Beispiel: Ein Tierheim mit zehn Windows-Clients

Ein typisches Szenario ist ein Tierheim mit etwa zehn Windows-Systemen:

- ein Empfangsrechner
- einige Bueroarbeitsplaetze
- ein Verwaltungsnotebook
- ein oder zwei Stationsgeraete
- vielleicht ein Rechner fuer Etiketten, Scanner oder Spezialsoftware

Alle Systeme brauchen Basispakete wie Browser, PDF-Reader, Sicherheitssoftware
oder Wartungstools. Einige Systeme brauchen zusaetzliche Anwendungen fuer
Verwaltung, Kommunikation oder Fachverfahren.

Mit dem Framework kann das Tierheim diese Systeme in Gruppen einteilen. Neue
Versionen werden zuerst auf einem Testgeraet installiert. Wenn alles passt,
wandert das Paket in den Pilot-Ring und danach in den breiten Rollout.

Der Alltag bleibt einfach: Der Share ist die zentrale Quelle, die Clients holen
sich ihre Aufgaben selbst, und die Paketstruktur bleibt sauber versionierbar.

## Warum GitHub?

Das Framework liegt als Git-Repository vor, weil Konfiguration, Skripte,
Dokumentation und Paketmetadaten versioniert werden sollten. Das ist auch fuer
kleine Organisationen sinnvoll.

GitHub bietet dabei mehrere Vorteile:

- Aenderungen sind nachvollziehbar.
- Alte Staende koennen verglichen werden.
- Dokumentation liegt direkt neben dem Code.
- Verbesserungen koennen sauber ueber Pull Requests eingebracht werden.
- Das Framework kann von anderen Organisationen adaptiert werden.

Wichtig ist: Installer-Binaries gehoeren nicht ins Git-Repository. Sie bleiben
auf dem Deployment-Share. Versioniert werden nur Skripte, Manifeste,
Konfigurationen, Tools und Dokumentation.

## Fazit

Das PSADT Deployment Framework ist ein pragmatischer Ansatz fuer kleine
Windows-Umgebungen, in denen Softwareverteilung verlaesslicher werden soll, ohne
eine grosse Serverplattform einzufuehren.

Fuer NGOs kann das besonders wertvoll sein: weniger Handarbeit, weniger
Versionschaos, mehr Transparenz und ein klarer Weg, Updates kontrolliert zu
testen und auszurollen.

Wer eine kleine Organisation betreut und Windows-Software strukturiert verteilen
moechte, findet das Projekt hier:

[https://github.com/matthiasbonn/psadt-deployment-framework](https://github.com/matthiasbonn/psadt-deployment-framework)

Bei Interesse, Fragen zur Einfuehrung oder Unterstuetzung bei der Anpassung an
die eigene Organisation kann Matthias Bonn kontaktiert werden:

[matthias.bonn@team-bonn.de](mailto:matthias.bonn@team-bonn.de)
