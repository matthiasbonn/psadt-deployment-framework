# Begriffe Einfach Erklaert

## Paket

Ein Paket beschreibt eine Softwareinstallation. Es enthaelt Skripte, Metadaten
und den Installer im Ordner `Files`.

## PSADT

PSADT steht fuer PSAppDeployToolkit. Es ist ein bewaehrter Rahmen, um
Windows-Software mit PowerShell sauber zu installieren.

## Agent

Der Agent laeuft auf dem Client. Er prueft, welche Pakete installiert werden
sollen, und startet die Installation.

## Client

Ein Client ist ein Windows-Rechner, zum Beispiel ein Vereinslaptop oder ein
Buero-PC.

## ShareRoot

Der `ShareRoot` ist der Pfad zur Paketablage aus Sicht des Clients.

Beispiele:

```text
\\SERVER\SoftwareDeployment\12-Tierheim
C:\Users\Verein\OneDrive\SoftwareDeployment\12-Tierheim
```

## Ring

Ein Ring steuert, welche Version ein Client bekommt.

```text
dev    Test
pilot  kleiner Praxistest
broad  regulaerer Rollout
```

## Deployment Group

Eine Deployment Group beschreibt, zu welcher Gruppe ein Client gehoert.

Beispiel:

```text
tierheim-standard
tierheim-office
```

## Detection

Detection bedeutet Erkennung. Ein Detection-Skript prueft, ob eine Software
bereits korrekt installiert ist.

## Manifest

Ein Manifest beschreibt die Dateien eines Pakets. Es enthaelt unter anderem
Hashwerte, damit der Client erkennt, ob Dateien unveraendert sind.

## Hash

Ein Hash ist ein Pruefwert fuer eine Datei. Wenn sich eine Datei aendert, aendert
sich auch der Hash.

## Rollback

Rollback bedeutet Rueckkehr auf eine bekannte funktionierende Version.
