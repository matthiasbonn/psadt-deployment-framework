# Alltagsaufgaben: Rezepte zum Nachschlagen

Jedes Rezept steht für sich. Alle Befehle laufen auf dem **Admin-PC** in PowerShell, nachdem Sie das Admin-Fenster gestartet haben (erstes Rezept). Ersetzen Sie Namen wie `PC-BUERO1`, `firefox` oder `Alle` durch Ihre eigenen.

**Inhalt**

- [Admin-Fenster starten](#admin-fenster-starten)
- [Neuen PC aufnehmen](#neuen-pc-aufnehmen)
- [PC in einen anderen Ring oder eine andere Kategorie verschieben](#pc-in-einen-anderen-ring-oder-eine-andere-kategorie-verschieben)
- [Software auf allen PCs installieren (Pflicht)](#software-auf-allen-pcs-installieren-pflicht)
- [Software im Katalog anbieten](#software-im-katalog-anbieten)
- [Neue Version einer vorhandenen Software verteilen](#neue-version-einer-vorhandenen-software-verteilen)
- [Ein Update schneller an alle verteilen](#ein-update-schneller-an-alle-verteilen)
- [Notbremse: Update stoppen](#notbremse-update-stoppen)
- [Software von allen PCs entfernen](#software-von-allen-pcs-entfernen)
- [Ausnahmen für einzelne PCs](#ausnahmen-für-einzelne-pcs)
- [Nachsehen, wie es den PCs geht](#nachsehen-wie-es-den-pcs-geht)
- [Kategorien anpassen](#kategorien-anpassen)
- [Wartungsfenster ändern](#wartungsfenster-ändern)
- [Ringe anpassen](#ringe-anpassen)
- [PC neu aufgesetzt oder ausgemustert](#pc-neu-aufgesetzt-oder-ausgemustert)
- [Zweiten Admin-PC einrichten](#zweiten-admin-pc-einrichten)
- [Ganz neue Software aufnehmen](#ganz-neue-software-aufnehmen)
- [Die goldenen Regeln](#die-goldenen-regeln)

---

## Admin-Fenster starten

Einmal je PowerShell-Fenster:

```powershell
cd C:\SWDist
Set-ExecutionPolicy -Scope Process Bypass -Force
Import-Module .\src\SWDist.Admin\SWDist.Admin.psd1
Set-SWDistShare -Path \\FS01\SWDist$
```

## Neuen PC aufnehmen

1. Auf dem neuen PC, PowerShell **als Administrator**, Ordner `C:\SWDist` vom USB-Stick:
   ```powershell
   cd C:\SWDist
   Get-ChildItem . -Recurse | Unblock-File
   Set-ExecutionPolicy -Scope Process Bypass -Force
   .\setup\Install-SWDistAgent.ps1 -SharePath \\FS01\SWDist$ -ShareUser FS01\swdist-client -TrustedThumbprint <Thumbprint> -StartNow
   ```
   Passwort von `swdist-client` eingeben (steht im Passwortmanager).
2. Auf dem Admin-PC einordnen:
   ```powershell
   Get-SWDistPendingClient | Format-Table Hostname, Model, RegisteredAt
   Get-SWDistPendingClient | Where-Object Hostname -eq 'PC-BUERO1' | Approve-SWDistClient -Ring 2 -Category Alle, Buero
   ```

Bis Sie den PC einordnen, bekommt er schon alles, was für **alle** PCs gilt (Ring 2). Die Software Ihrer manuellen Kategorien (z. B. `Buero`) kommt erst nach dem Einordnen.

## PC in einen anderen Ring oder eine andere Kategorie verschieben

```powershell
Set-SWDistClient -Hostname PC-BUERO1 -Ring 1                          # in den Pilot-Ring
Set-SWDistClient -Hostname PC-BUERO1 -AddCategory Empfang             # zusätzliche Kategorie
Set-SWDistClient -Hostname PC-BUERO1 -RemoveCategory Tierpflege       # Kategorie entfernen
Get-SWDistClient -Hostname PC-BUERO1                                  # nachsehen
```

Die Änderung wirkt beim nächsten Lauf des PCs (spätestens nach gut 2 Stunden).

## Software auf allen PCs installieren (Pflicht)

Voraussetzung: Das Paket ist veröffentlicht. Für die mitgelieferten Pakete heißt das: Installer nach `packages\<name>\<version>\Source\Files\` legen, prüfen, veröffentlichen.

```powershell
Test-SWDistPackageReadiness -Path .\packages\libreoffice\25.8.1     # keine Ausgabe = bereit
Publish-SWDistPackage -Path .\packages\libreoffice\25.8.1
Add-SWDistAssignment -Package libreoffice -Version 25.8.1 -Category Alle -Intent Required
```

Welche Version im Repository liegt, sehen Sie mit `Get-ChildItem .\packages\libreoffice`. Ohne `-Deadline` dürfen Mitarbeitende die Installation im Hinweisfenster verschieben. Mit Deadline nur bis zu diesem Zeitpunkt:

```powershell
Add-SWDistAssignment -Package libreoffice -Version 25.8.1 -Category Alle -Intent Required -Deadline (Get-Date).AddDays(14)
```

## Software im Katalog anbieten

Gleich wie oben, nur mit `-Intent Available`. Die Software erscheint dann im „Software-Katalog“ der PCs in dieser Kategorie, und jede Person kann sie selbst installieren.

```powershell
Add-SWDistAssignment -Package gimp -Version 3.0.4 -Category Alle -Intent Available
```

Auch Katalog-Software folgt den Ringen: Auf Ring-2-PCs erscheint sie erst nach 7 Tagen.

## Neue Version einer vorhandenen Software verteilen

Das ist die häufigste Aufgabe. Sie brauchen dafür **keine** PSADT-Kenntnisse.

1. **Installer herunterladen**, immer von der Herstellerseite.
2. **Neue Paketversion anlegen.** Der Befehl liest die Version aus dem Installer, kopiert den alten Paketordner und trägt die neue Version überall ein:
   ```powershell
   Get-ChildItem .\packages\notepadplusplus          # welche Versionen gibt es schon?
   New-SWDistPackageVersion -Path .\packages\notepadplusplus\8.8.7 -InstallerPath $HOME\Downloads\npp.8.8.8.Installer.x64.exe
   ```
   Für die neun Pakete, die noch als Vorlage `1.0.0` vorliegen (Firefox ESR, Chrome, Notepad++, Bitwarden, PowerToys, VS Code, Windows Terminal, Everything, Sysinternals), nehmen Sie als `-Path` den Ordner `1.0.0`. Bei ZIP-Dateien müssen Sie die Version selbst angeben (`-Version 2026.12.01`).
3. **Prüfen und veröffentlichen:**
   ```powershell
   Test-SWDistPackageReadiness -Path .\packages\notepadplusplus\8.8.8
   Publish-SWDistPackage -Path .\packages\notepadplusplus\8.8.8
   ```
4. **Zuweisen**, genauso wie die alte Version:
   ```powershell
   Get-SWDistAssignment -Package notepadplusplus     # wie war die alte zugewiesen?
   Add-SWDistAssignment -Package notepadplusplus -Version 8.8.8 -Category Alle -Intent Required
   ```
5. **Abwarten.** Der Test-PC (Ring 0) bekommt das Update sofort, die Pilot-PCs nach 2 Tagen, alle anderen nach 7 Tagen. Bis dahin behalten sie die alte Version. Schauen Sie nach ein, zwei Tagen kurz auf den Test-PC: Startet das Programm, sieht alles normal aus?
6. **Aufräumen**, wenn alle PCs die neue Version haben (siehe [Nachsehen](#nachsehen-wie-es-den-pcs-geht)):
   ```powershell
   Remove-SWDistAssignment -Package notepadplusplus -Version 8.8.7 -Category Alle
   ```

Den neuen Ordner unter `packages\` sichern Sie mit dem Rest von `C:\SWDist`. Wenn Sie mit Git arbeiten: committen. Der Installer selbst kommt nicht ins Git.

## Ein Update schneller an alle verteilen

Bei Sicherheitslücken wollen Sie nicht 7 Tage warten. So geben Sie Ring 1 und 2 sofort frei:

```powershell
Set-SWDistAssignment -Package firefox -Version 128.6.0 -Category Alle -RingOverrides @{ 1 = (Get-Date); 2 = (Get-Date) }
```

Zusätzlich eine Deadline setzen, damit niemand verschieben kann: `-Deadline (Get-Date).AddDays(1)`. Ring 3 („Kritisch“) bekommt nur etwas, wenn Sie ihn ausdrücklich nennen: `@{ 3 = (Get-Date) }`.

## Notbremse: Update stoppen

Ein Update macht auf dem Test- oder Pilot-PC Ärger? Sofort stoppen:

```powershell
Suspend-SWDistAssignment -Package firefox -Version 128.6.0
```

Kein weiterer PC bekommt diese Version. Wer sie schon hat, behält sie. Alle anderen bleiben bei der alten Version. Ist das Problem gelöst (z. B. mit einer neuen Version), geht es weiter mit:

```powershell
Resume-SWDistAssignment -Package firefox -Version 128.6.0
```

Oder Sie lassen die kaputte Version angehalten und verteilen gleich die nächste.

## Software von allen PCs entfernen

1. Die Deinstallation zuweisen:
   ```powershell
   Add-SWDistAssignment -Package vlc -Category Alle -Intent Uninstall
   ```
   Das Entfernen läuft über die Ringe: zuerst der Test-PC, nach 2 Tagen die Pilot-PCs, nach 7 Tagen alle. Bis ein PC an der Reihe ist, gilt für ihn die bisherige Zuweisung weiter. Bei einem Notfall (z. B. ein Programm mit schwerer Sicherheitslücke) sofort überall:
   ```powershell
   Add-SWDistAssignment -Package vlc -Category Alle -Intent Uninstall -Immediate
   ```
2. Wenn alle PCs die Software entfernt haben (`Get-SWDistPackageCompliance -Package vlc`), die bisherige Pflicht- oder Katalog-Zuweisung löschen. Sonst käme die Software zurück, falls Sie die Deinstallation später einmal entfernen:
   ```powershell
   Get-SWDistAssignment -Package vlc                                # was gibt es?
   Remove-SWDistAssignment -Package vlc -Category Alle -Intent Required
   ```
   Achtung: Eine Pflicht-Zuweisung zu löschen, **deinstalliert allein nichts**. Die Software bleibt dann auf den PCs, wird aber nicht mehr aktualisiert. Zum Entfernen braucht es immer Schritt 1.

Deinstalliert wird wie installiert nur im Wartungsfenster.

## Ausnahmen für einzelne PCs

```powershell
Set-SWDistClient -Hostname PC-KASSE -Block vlc                 # dieses Paket kommt auf diesen PC nie
Set-SWDistClient -Hostname PC-KASSE -Unblock vlc               # Sperre aufheben
Set-SWDistClient -Hostname PC-TIERARZT -Pin @{ firefox = '128.5.0' }   # genau diese Version, keine Updates
Set-SWDistClient -Hostname PC-TIERARZT -RemovePin firefox      # wieder normal
Set-SWDistClient -Hostname PC-BUERO1 -AutomaticReboot Off      # dieser PC startet nie automatisch neu
```

Ein Pin eignet sich, wenn eine Fachanwendung (z. B. Tierarzt- oder Spendensoftware) nur mit einer bestimmten Version zusammenarbeitet.

## Nachsehen, wie es den PCs geht

```powershell
# Übersicht aller PCs
Get-SWDistClientStatus | Format-Table Hostname, Ring, LastRun, Result, Installed, Failed, Pending, PendingReboot

# PCs, die sich seit 7 Tagen nicht gemeldet haben (ausgeschaltet? kaputt? Netzwerk?)
Get-SWDistStaleClients -Days 7 | Format-Table Hostname, LastRun

# Wie weit ist ein bestimmtes Paket je Ring?
Get-SWDistPackageCompliance -Package firefox

# Bericht als Webseite, z. B. für den Vorstand
New-SWDistStatusReport -Path $HOME\Desktop\SWDist-Bericht.html
```

So lesen Sie die Spalten:

| Spalte | Bedeutung |
| --- | --- |
| `LastRun` | Wann der PC zuletzt nachgesehen hat. Älter als 1 bis 2 Tage: PC war aus oder hat ein Problem |
| `Installed` | Anzahl Pakete, die korrekt installiert sind |
| `Failed` | Anzahl Pakete mit Fehler. **Alles über 0 ansehen**, siehe [Wenn etwas nicht klappt](04-Wenn-etwas-nicht-klappt.md) |
| `Pending` | Anzahl Pakete, die noch kommen (wartet auf Ring, Wartungsfenster oder Verschieben) |
| `PendingReboot` | Der PC wartet auf einen Neustart |

## Kategorien anpassen

Die Vorlage bringt Beispiel-Kategorien mit (`Admin`, `Buchhaltung`, `Marketing`, `Kiosk` …). Passen Sie sie einmal an Ihren Verein an. Alle Befehle sichern die alte Fassung in `Admin\History` und unterschreiben automatisch.

```powershell
# Was gibt es, und wo wird es verwendet?
Get-SWDistCategory | Format-Table Id, Description, Clients, Assignments

# Neue Kategorie, PCs ordnen Sie von Hand zu (Approve-/Set-SWDistClient)
Add-SWDistCategory -Id Tierpflege
Add-SWDistCategory -Id Empfang

# Umbenennen: Zuweisungen und PCs werden automatisch mit umgestellt
Set-SWDistCategory -Id Buchhaltung -NewId Buero

# Nicht benötigte Kategorie löschen
Remove-SWDistCategory -Id Marketing
```

Die Namen schreiben Sie ohne Leerzeichen und Umlaute (`Buero` statt `Büro`). `Remove-SWDistCategory` weigert sich, solange noch eine Zuweisung oder ein PC die Kategorie verwendet, und sagt Ihnen, welche. Die Kategorie `Alle` immer behalten: Neue PCs bekommen sie automatisch, bis Sie sie einordnen.

**Automatische Kategorien.** Statt PCs von Hand zuzuordnen, kann eine Regel entscheiden:

| Beispiel | Bedeutung |
| --- | --- |
| `Add-SWDistCategory -Id Kiosk -Type Hostname -Value 'KIOSK-*'` | alle PCs, deren Name mit `KIOSK-` beginnt (mehrere Muster: `-Value 'KIOSK-*', 'INFO-*'`) |
| `Add-SWDistCategory -Id Notebooks -Type Chassis -Value Laptop` | alle Notebooks |
| `Add-SWDistCategory -Id Lenovo -Type Hardware -Property Manufacturer -Value 'LENOVO*'` | nach Hersteller oder Modell |
| `Add-SWDistCategory -Id Win10 -Type OS -MaxBuild 19045` | alle PCs mit Windows 10 |
| `Add-SWDistCategory -Id Werkstatt -Type Tag -Value Werkstatt` | PCs, die bei der Einrichtung `-Tags @{ Werkstatt = '1' }` bekommen haben |

Ob die Regel greift, zeigt `Get-SWDistTargetPreview -Hostname <PC>` unter `Identity.Categories`. Eine Regel ändern Sie mit `Set-SWDistCategory -Id Kiosk -Type Hostname -Value 'KIOSK-*', 'INFO-*'`.

## Wartungsfenster ändern

```powershell
Get-SWDistMaintenanceWindow                                            # Liste mit Nummern
Add-SWDistMaintenanceWindow -Days Werktage -Start 07:00 -End 08:00     # neues Fenster
Add-SWDistMaintenanceWindow -Days Dienstag, Freitag -Start 16:00 -End 17:00
Remove-SWDistMaintenanceWindow -Number 2                               # Fenster 2 aus der Liste entfernen
Get-SWDistMaintenanceWindow -At '2026-12-16 07:30'                     # liegt dieser Zeitpunkt in einem Fenster?
```

- **Tage:** `Montag` bis `Sonntag`, `Werktage`, `Wochenende` oder `Täglich`, mehrere mit Komma getrennt.
- **Uhrzeiten** immer zweistellig: `07:00`, nicht `7:00`. Den ganzen Tag schreiben Sie als `00:00` bis `23:59`.
- **Über Mitternacht:** Ende vor Start, z. B. `-Start 22:00 -End 06:00`. Der Tag gilt dann für den Abend.
- Das letzte Fenster lässt sich nicht versehentlich löschen. Ohne Fenster würde Pflicht-Software jederzeit installiert, auch mitten in der Arbeit.

Tipp: Wählen Sie Zeiten, in denen die PCs eingeschaltet sind, aber niemand intensiv arbeitet. In einem Tierheim ist das oft die Mittagspause. Ein ausgeschalteter PC installiert nichts.

## Ringe anpassen

Die Vorlage gibt neue Versionen an Ring 1 nach 2 Tagen und an Ring 2 nach 7 Tagen. Wer schneller oder langsamer verteilen will:

```powershell
Get-SWDistRing | Format-Table Id, Name, Description, Default, Clients
Set-SWDistRing -Id 2 -DelayDays 3                  # alle normalen PCs schon nach 3 Tagen
Set-SWDistRing -Id 1 -Name 'Vorstand'              # nur umbenennen
Set-SWDistRing -Id 3 -ManualOnly                   # nur nach ausdrücklicher Freigabe
Set-SWDistRing -Id 1 -Default                      # neue PCs landen ab jetzt in Ring 1
```

Eine neue Verzögerung gilt sofort, auch für Updates, die gerade verteilt werden.

## PC neu aufgesetzt oder ausgemustert

- **Windows neu installiert:** Den PC wie einen neuen PC aufnehmen. Er bekommt eine neue Kennung und taucht unter `Get-SWDistPendingClient` wieder auf. Der alte Eintrag stört nicht.
- **PC wird verschenkt oder entsorgt:** Auf dem PC als Administrator:
  ```powershell
  .\setup\Uninstall-SWDistAgent.ps1
  ```
  Das entfernt nur SWDist, keine installierten Programme. Für die Weitergabe Windows ohnehin zurücksetzen („Diesen PC zurücksetzen“ → „Alles entfernen“). Auf dem Freigabe-Ordner bleibt der PC als „nicht mehr gemeldet“ in `Get-SWDistStaleClients` sichtbar. Wer es ordentlich mag, löscht seine Statusdatei `\\FS01\SWDist$\Inbox\status\<ClientId>.json`.

## Zweiten Admin-PC einrichten

Zum Beispiel, wenn sich zwei Ehrenamtliche die Arbeit teilen. Auf dem zweiten Admin-PC:

1. `C:\SWDist` kopieren, `net use` wie in [Ersteinrichtung, Schritt 2](02-Ersteinrichtung.md#schritt-2-admin-pc-verbinden-10-min).
2. Zertifikat vom USB-Stick importieren:
   ```powershell
   Import-PfxCertificate -FilePath E:\swdist-signing.pfx -CertStoreLocation Cert:\CurrentUser\My -Password (Read-Host -AsSecureString 'PFX-Kennwort')
   ```
3. Fertig. Die Admin-Befehle finden das Zertifikat selbst. Ohne Zertifikat verweigern sie das Schreiben, damit niemand versehentlich unsigniert veröffentlicht.

## Ganz neue Software aufnehmen

Für Programme, die noch nicht unter `packages\` liegen, braucht es ein neues PSADT-Paket. Das ist der einzige Teil, für den PSADT-Kenntnisse nötig sind. Drei Wege, vom einfachsten zum aufwendigsten:

1. **Fragen, ob es ein ähnliches Paket gibt.** Viele Programme installieren sich gleich (MSI-Datei ohne Besonderheiten). Ein vorhandenes Paket wie `packages\7zip` als Vorlage zu kopieren und Namen, Installer und Erkennung anzupassen, ist oft in einer Stunde erledigt.
2. **Mit Unterstützung bauen:** Anleitung und Beispiel in [examples/packages/README.md](../../examples/packages/README.md). Dafür brauchen Sie auf dem Admin-PC zusätzlich das PowerShell-Modul `PSAppDeployToolkit` (`Install-Module PSAppDeployToolkit -Scope CurrentUser`).
3. **Hilfe holen:** Die PSADT-Community ist groß und hilfsbereit ([psappdeploytoolkit.com](https://psappdeploytoolkit.com), Discord). Viele IT-Firmen unterstützen gemeinnützige Vereine auch ehrenamtlich oder vergünstigt.

Neue Pakete immer erst im Ring 0 testen, dann einen Tag warten.

## Die goldenen Regeln

1. **Nie direkt an alle.** Neue Software und neue Versionen landen zuerst auf dem Test-PC. Die Ringe machen das automatisch, solange Sie sie nicht überspringen.
2. **Installer nur von der Herstellerseite.** Nie von Download-Portalen, die eigene Installer verpacken.
3. **Das Zertifikat ist der Generalschlüssel.** USB-Stick im Tresor, Kennwort im Passwortmanager, nie auf den Freigabe-Ordner.
4. **Dateien im `Repository\` nie im Explorer ändern oder löschen.** Für alles gibt es einen Befehl, der sichert und unterschreibt. Veröffentlichte Pakete nie überschreiben.
5. **Einmal pro Woche kurz nachsehen:** `Get-SWDistClientStatus`. Fünf Minuten reichen.
6. **Aufschreiben, was Sie geändert haben.** Eine Zeile im Betriebsblatt genügt („12.01.: Firefox 128.6 verteilt, Ring 3 manuell freigegeben“).
