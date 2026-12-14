# Betriebsblatt SWDist (Vorlage zum Ausfüllen)

Ehrenamt wechselt. Dieses Blatt sorgt dafür, dass die nächste Person nicht bei null anfängt. Kopieren Sie es (z. B. als `Betriebsblatt-SWDist.md` oder ausgedruckt in den IT-Ordner) und füllen Sie es aus.

> **Keine Passwörter auf dieses Blatt.** Hier steht nur, **wo** sie liegen. Passwörter gehören in den Passwortmanager des Vereins.

## Verantwortliche

| | Name | Erreichbar über | seit |
| --- | --- | --- | --- |
| Hauptverantwortlich | | | |
| Vertretung | | | |
| Ansprechperson im Vorstand | | | |
| Externe Hilfe (falls vorhanden) | | | |

## Infrastruktur

| | Wert |
| --- | --- |
| Rechner mit Freigabe-Ordner (Name, Standort) | `FS01`, |
| IP-Adresse (fest oder DHCP-Reservierung im Router) | |
| Pfad auf der Festplatte | `D:\SWDist` |
| Freigabe-Ordner | `\\FS01\SWDist$` |
| Admin-PC(s) | |
| Test-PC (Ring 0) | |
| Ablage der SWDist-Dateien (`C:\SWDist`) inkl. Sicherung | |
| SWDist-Version | 0.5.1 |
| Datensicherung des Freigabe-Ordners (wie, wohin, wie oft) | |

## Zugänge (nur Fundorte!)

| Was | Wo gespeichert |
| --- | --- |
| Passwort `swdist-client` | Passwortmanager, Eintrag: |
| Passwort `swdist-admin` | Passwortmanager, Eintrag: |
| Kennwort der PFX-Sicherung | Passwortmanager, Eintrag: |
| PFX-Sicherung (`swdist-signing.pfx`) | USB-Stick, aufbewahrt bei/in: |
| Thumbprint des Signaturzertifikats | (darf hier stehen, er ist nicht geheim) |
| Zertifikat gültig bis | (5 Jahre ab Erstellung) |

## Ringe in unserem Verein

| Ring | PCs |
| --- | --- |
| 0 Test | |
| 1 Pilot | |
| 2 Breit | alle übrigen |
| 3 Kritisch | |

## Kategorien in unserem Verein

| Kategorie | Wer/was gehört dazu |
| --- | --- |
| Alle | jeder PC |
| | |
| | |

## Wartungsfenster

| Tage | Uhrzeit | Warum so |
| --- | --- | --- |
| | | |

## Regelmäßige Aufgaben

| Wie oft | Aufgabe | Befehl / Ort |
| --- | --- | --- |
| wöchentlich | Status ansehen, Fehler klären | `Get-SWDistClientStatus` |
| monatlich | Neue Versionen der wichtigsten Programme prüfen (Browser, PDF, Office, Passwortmanager) | Herstellerseiten |
| monatlich | PCs, die sich nicht melden | `Get-SWDistStaleClients` |
| jährlich | Test, ob die PFX-Sicherung noch lesbar ist | USB-Stick, `Import-PfxCertificate` auf einem Test-PC |
| vor Ablauf | Zertifikat erneuern | [Signierung, Zertifikatswechsel](../07-Signierung.md#zertifikatswechsel-ohne-neuinstallation) |

## Änderungsprotokoll

Eine Zeile je Änderung reicht. So kann jede Vertretung nachvollziehen, was zuletzt passiert ist.

| Datum | Wer | Was |
| --- | --- | --- |
| | | Ersteinrichtung SWDist |
| | | |
| | | |
