# Cloud Sync Mit OneDrive pCloud Google Drive

Das Framework kann auch mit lokal synchronisierten Ordnern genutzt werden. Das
ist besonders hilfreich fuer Vereinslaptops, die nicht regelmaessig im lokalen
Netzwerk sind.

## Grundidee

Die Paketablage liegt in einem Cloud-Sync-Ordner. Jeder Laptop synchronisiert
diesen Ordner lokal. Der Agent liest dann nicht von einem Server-Share, sondern
von diesem lokalen Pfad.

Beispiele:

```text
C:\Users\Verein\OneDrive\SoftwareDeployment
C:\Users\Verein\pCloud Drive\SoftwareDeployment
G:\Meine Ablage\SoftwareDeployment
```

## Vorteile

- Laptops muessen nicht im Vereinsnetz sein
- Updates koennen unterwegs vorbereitet werden
- Clients koennen Pakete lokal lesen
- kein eigener Serverdienst notwendig
- gute Loesung fuer kleine Vereine mit mobilen Geraeten

## Wichtige Regeln

Cloud-Sync ist praktisch, braucht aber klare Regeln:

- Paket erst testen, wenn der Sync abgeschlossen ist
- keine teilweise synchronisierten Installer verwenden
- Manifest und Hashpruefung nutzen
- grosse Installer nicht mitten im Betrieb austauschen
- Paketversionen lieber neu anlegen als Dateien in einer aktiven Version zu
  ueberschreiben

## Empfohlener Ablauf

1. Neue Paketversion vorbereiten.
2. Installer in den `Files`-Ordner legen.
3. Warten, bis alle Dateien synchronisiert sind.
4. Manifest erzeugen.
5. Paket im Ring `dev` testen.
6. Danach nach `pilot` und spaeter nach `broad` freigeben.

## Wichtig Bei OneDrive Files On-Demand

Wenn OneDrive Files On-Demand genutzt wird, muessen Paketdateien lokal verfuegbar
sein. Dateien, die nur als Cloud-Platzhalter vorhanden sind, koennen bei
Installationen Probleme verursachen.

Empfehlung:

- Paketablage auf Clients als "Immer auf diesem Geraet behalten" markieren
- vor Tests pruefen, ob die Installer wirklich lokal vorhanden sind
- bei sehr grossen Paketen genuegend Speicher einplanen

## Wann Ist Cloud-Sync Nicht Ideal?

Cloud-Sync ist weniger geeignet, wenn:

- sehr viele Clients gleichzeitig installieren
- sehr grosse Pakete haeufig aktualisiert werden
- eine Organisation strenge zentrale Kontrolle braucht
- Clients keine Benutzeranmeldung fuer die Sync-Loesung haben

Dann ist ein klassischer Share oder spaeter eine professionelle
Deployment-Plattform besser.
