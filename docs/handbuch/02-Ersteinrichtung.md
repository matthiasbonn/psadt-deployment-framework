# Ersteinrichtung Schritt für Schritt

Am Ende dieser Anleitung haben Sie: einen Freigabe-Ordner, einen Admin-PC, der Software freigeben kann, und einen Test-PC, der sich 7-Zip selbst installiert hat. Planen Sie 2 bis 3 Stunden ein. Sie können nach jedem Schritt Pause machen.

Haken Sie ab, was erledigt ist. Tragen Sie alle Namen, Passwörter und den Thumbprint gleich in Ihr [Betriebsblatt](05-Betriebsblatt.md) und den Passwortmanager ein. Wer das später übernimmt, wird es Ihnen danken.

## Schritt 0: Vorbereiten (15 Min.)

- [ ] **Namen festlegen.** In dieser Anleitung heißt der Rechner mit dem Freigabe-Ordner `FS01`, der Freigabe-Ordner `SWDist$`. Wenn Ihr Rechner anders heißt (Name steht unter Einstellungen → System → Info), ersetzen Sie `FS01` überall durch diesen Namen.
- [ ] **Feste IP-Adresse oder DHCP-Reservierung** für `FS01` im Router einrichten. Sonst finden die PCs den Ordner nach einem Router-Neustart eventuell nicht mehr.
- [ ] **SWDist herunterladen:** Auf [GitHub](https://github.com/matthiasbonn/psadt-deployment-framework) auf „Code“ → „Download ZIP“ klicken. Die ZIP-Datei nach `C:\SWDist` entpacken, sodass es `C:\SWDist\setup`, `C:\SWDist\src` usw. gibt.
- [ ] **Downloadsperre entfernen.** Windows markiert heruntergeladene Dateien und blockiert sie dann. Einmal in PowerShell ausführen:
  ```powershell
  Get-ChildItem C:\SWDist -Recurse | Unblock-File
  ```
- [ ] Den Ordner `C:\SWDist` auch auf `FS01` und auf einen USB-Stick kopieren. Sie brauchen ihn auf dem Server, dem Admin-PC und jedem neuen PC.

## Schritt 1: Freigabe-Ordner einrichten (20 Min.)

**Wo:** auf `FS01`, in PowerShell **als Administrator**.

```powershell
cd C:\SWDist
Set-ExecutionPolicy -Scope Process Bypass -Force
.\setup\Initialize-SWDistFileServer.ps1 -Path D:\SWDist -ShareName 'SWDist$' -Harden
```

- `-Path D:\SWDist` ist der Ordner auf der Festplatte des Servers. Gibt es kein Laufwerk `D:`, nehmen Sie `C:\SWDistShare`.
- Das Skript fragt nach **zwei neuen Passwörtern**: für `swdist-client` (das Konto, mit dem die PCs lesen) und für `swdist-admin` (Ihr Pflegekonto). Erzeugen Sie beide im Passwortmanager (lang, zufällig, mindestens 20 Zeichen) und speichern Sie sie dort.
- `-Harden` schaltet veraltete, unsichere Netzwerkprotokolle auf diesem Rechner ab (SMB1, NTLMv1). **Achtung:** Sehr alte Geräte, die auf diesen Rechner zugreifen (z. B. ein Scanner, der in einen Ordner auf `FS01` scannt, oder Windows XP), funktionieren danach eventuell nicht mehr. Im Zweifel `-Harden` weglassen und später nachholen.

**So prüfen Sie den Erfolg:** Am Ende steht „Share \\FS01\SWDist$ angelegt“ und eine Liste „Nächste Schritte“. Im Explorer gibt es jetzt `D:\SWDist` mit den Ordnern `Admin`, `Inbox` und `Repository`.

Empfohlen, aber optional: Damit sich niemand mit den beiden Konten direkt am Server anmelden kann, `secpol.msc` öffnen → Lokale Richtlinien → Zuweisen von Benutzerrechten → „Lokal anmelden verweigern“ und „Anmelden über Remotedesktopdienste verweigern“ → beide Konten hinzufügen.

## Schritt 2: Admin-PC verbinden (10 Min.)

**Wo:** auf Ihrem Admin-PC, normale PowerShell (kein Administrator nötig).

```powershell
# Einmalig: Zugangsdaten für den Freigabe-Ordner speichern. Fragt nach dem Passwort von swdist-admin.
net use \\FS01\SWDist$ /user:FS01\swdist-admin /persistent:yes *

cd C:\SWDist
Set-ExecutionPolicy -Scope Process Bypass -Force
Import-Module .\src\SWDist.Admin\SWDist.Admin.psd1
Set-SWDistShare -Path \\FS01\SWDist$
```

**So prüfen Sie den Erfolg:** `Set-SWDistShare` gibt nichts aus. Bei „Unter … liegt kein SWDist-Repository“ stimmt der Pfad nicht, oder die Anmeldung hat nicht geklappt (siehe [Wenn etwas nicht klappt](04-Wenn-etwas-nicht-klappt.md#zugriff-verweigert-auf-den-freigabe-ordner)).

Die letzten drei Zeilen (`cd`, `Import-Module`, `Set-SWDistShare`) brauchen Sie in **jedem neuen PowerShell-Fenster**, bevor Sie Admin-Befehle nutzen. Tipp: Legen Sie sie in eine Datei `C:\SWDist\admin-start.ps1` und starten Sie diese mit `. C:\SWDist\admin-start.ps1` (Punkt und Leerzeichen am Anfang beachten).

## Schritt 3: Signaturzertifikat anlegen (15 Min.)

**Wo:** auf dem Admin-PC, im selben Fenster. USB-Stick einstecken (hier Laufwerk `E:`).

```powershell
$cert = New-SWDistSigningCertificate -PfxPath E:\swdist-signing.pfx
$cert.Thumbprint
```

1. Der Befehl fragt nach einem **Kennwort für die Sicherungsdatei**. Neues Passwort im Passwortmanager erzeugen und dort speichern.
2. Er gibt den **Thumbprint** aus, eine 40-stellige Zeichenkette wie `3F2A9C…`. Kopieren Sie ihn ins Betriebsblatt und in den Passwortmanager. Sie brauchen ihn für jeden neuen PC.
3. Den USB-Stick abziehen und sicher verwahren (Tresor, Schrank des Vorstands). Die Datei gehört **nicht** auf den Freigabe-Ordner und nicht in eine Cloud.

Jetzt die Signierung einschalten. Ab hier unterschreibt jeder Admin-Befehl automatisch:

```powershell
Enable-SWDistSigning -Thumbprint $cert.Thumbprint
Test-SWDistRepositorySignature | Where-Object { -not $_.Valid }
```

**So prüfen Sie den Erfolg:** Die zweite Zeile gibt **nichts** aus. Steht dort etwas, ist eine Datei nicht gültig unterschrieben.

## Schritt 4: PSADT bereitstellen (5 Min.)

Die gemeinsamen PSADT-Dateien kommen einmal auf den Freigabe-Ordner. Alle Pakete nutzen sie.

```powershell
Publish-SWDistBootstrap -Path .\bootstrap\psadt-4.1.8 -Id psadt-4.1.8
```

Das ist nur einmal je PSADT-Version nötig.

## Schritt 5: Erstes Paket vorbereiten: 7-Zip (15 Min.)

7-Zip eignet sich gut zum Üben: klein, harmlos, schnell wieder entfernt.

1. Den Installer **7-Zip 25.01, 64-bit x64, .msi** von der offiziellen Seite [7-zip.org](https://www.7-zip.org/download.html) herunterladen. Die Datei heißt `7z2501-x64.msi`.
2. Die Datei nach `C:\SWDist\packages\7zip\25.01\Source\Files\` kopieren.
3. Prüfen, ob das Paket vollständig ist:
   ```powershell
   Test-SWDistPackageReadiness -Path .\packages\7zip\25.01
   ```
   **Keine Ausgabe = bereit.** Sonst steht dort, was fehlt.
4. Veröffentlichen, also auf den Freigabe-Ordner kopieren, prüfen und unterschreiben:
   ```powershell
   Publish-SWDistPackage -Path .\packages\7zip\25.01
   ```

Das Paket liegt jetzt bereit, aber noch kein PC bekommt es. Dafür braucht es eine Zuweisung (Schritt 7).

> Wenn auf der Download-Seite inzwischen eine neuere 7-Zip-Version steht: Nehmen Sie trotzdem erst einmal 25.01 (ältere Versionen gibt es auf der offiziellen Release-Seite [github.com/ip7z/7zip/releases](https://github.com/ip7z/7zip/releases)). Wie Sie aus einer neueren Version ein Paket machen, steht in [Alltagsaufgaben](03-Alltagsaufgaben.md#neue-version-einer-vorhandenen-software-verteilen).

## Schritt 6: Test-PC anschließen (15 Min.)

**Wo:** auf dem Test-PC (am besten eine virtuelle Maschine oder ein PC, auf dem nichts Wichtiges läuft), PowerShell **als Administrator**. Den Ordner `C:\SWDist` per USB-Stick dorthin kopieren und die Downloadsperre entfernen (Schritt 0).

```powershell
cd C:\SWDist
Set-ExecutionPolicy -Scope Process Bypass -Force
.\setup\Install-SWDistAgent.ps1 -SharePath \\FS01\SWDist$ -ShareUser FS01\swdist-client -Ring 0 -TrustedThumbprint <Thumbprint> -StartNow
```

- `<Thumbprint>` durch Ihren Thumbprint aus Schritt 3 ersetzen.
- `-Ring 0` macht diesen PC zum Test-PC: Er bekommt neue Software sofort.
- Das Skript fragt nach dem Passwort von **`swdist-client`** (nicht `swdist-admin`).
- `-StartNow` startet sofort den ersten Lauf. Dabei meldet sich der PC beim Freigabe-Ordner an.

**So prüfen Sie den Erfolg:** Im Startmenü gibt es jetzt „Software-Katalog“. Nach etwa einer Minute steht im Log `C:\ProgramData\SWDist\Logs\SWDistAgent.log` ein Lauf ohne Fehler.

## Schritt 7: PC einordnen und 7-Zip zuweisen (10 Min.)

**Wo:** zurück auf dem Admin-PC.

```powershell
# Welche PCs haben sich neu angemeldet?
Get-SWDistPendingClient

# Den Test-PC in Ring 0 und Kategorie "Alle" aufnehmen
Get-SWDistPendingClient | Approve-SWDistClient -Ring 0 -Category Alle

# 7-Zip für alle PCs als Pflicht zuweisen
Add-SWDistAssignment -Package 7zip -Version 25.01 -Category Alle -Intent Required

# Vorschau: Was bekommt der Test-PC? (Namen anpassen)
Get-SWDistTargetPreview -Hostname PC-TEST01
```

Weil der Test-PC in Ring 0 ist, bekommt er 7-Zip sofort. Ring 1 folgt nach 2 Tagen, Ring 2 nach 7 Tagen.

Zurück am Test-PC: Den nächsten Lauf sofort anstoßen, statt 2 Stunden zu warten (PowerShell als Administrator):

```powershell
Start-ScheduledTask -TaskPath '\SWDist\' -TaskName 'SWDist Agent'
```

> **Wartungsfenster beachten:** Pflicht-Software installiert der Agent nur im Wartungsfenster (Vorlage: werktags 12 bis 13 und 18 bis 24 Uhr, Wochenende ganztags). Testen Sie zu einer anderen Uhrzeit, passiert erst einmal nichts. Im Log steht dann `Übersprungen: 7zip - OutsideMaintenanceWindow`. Zum Ausprobieren einfach im Fenster testen, oder 7-Zip stattdessen mit `-Intent Available` zuweisen und über den Software-Katalog installieren.

**So prüfen Sie den Erfolg:** 7-Zip ist auf dem Test-PC installiert. Auf dem Admin-PC zeigt

```powershell
Get-SWDistClientStatus | Format-Table Hostname, Ring, LastRun, Result, Installed, Failed, Pending
```

den Test-PC mit `Installed` = 1 und `Failed` = 0.

**Geschafft!** Das System läuft. Alles Weitere sind Wiederholungen dieser Schritte.

## Schritt 8: Kategorien und Wartungsfenster für Ihren Verein (15 Min.)

Bevor weitere PCs dazukommen, legen Sie fest, in welche Gruppen Sie sie einteilen. Überlegen Sie: Welche Bereiche brauchen unterschiedliche Software? In einem Tierheim etwa Büro, Tierpflege und Empfang.

```powershell
Get-SWDistCategory | Format-Table Id, Description, Clients, Assignments    # Vorlage ansehen

Set-SWDistCategory -Id Buchhaltung -NewId Buero      # Vorlage umbenennen
Add-SWDistCategory -Id Tierpflege                    # neue Gruppe
Add-SWDistCategory -Id Empfang
Remove-SWDistCategory -Id Marketing                  # nicht benötigt
Remove-SWDistCategory -Id Admin
```

Namen ohne Leerzeichen und Umlaute schreiben. Weitere Möglichkeiten, etwa automatische Gruppen nach PC-Name, stehen unter [Kategorien anpassen](03-Alltagsaufgaben.md#kategorien-anpassen).

Prüfen Sie auch die Wartungsfenster: Sind die PCs werktags von 12 bis 13 Uhr und abends an? Sonst passende Zeiten eintragen:

```powershell
Get-SWDistMaintenanceWindow
Add-SWDistMaintenanceWindow -Days Werktage -Start 09:00 -End 09:30
Remove-SWDistMaintenanceWindow -Number 2
```

## Schritt 9: Weitere PCs anschließen

Für jeden weiteren PC Schritt 6 wiederholen, aber **ohne** `-Ring 0`. Dann landet er im Ring 2 („Breit“), dem richtigen Ring für normale Arbeitsplätze. Danach auf dem Admin-PC einordnen, z. B.:

```powershell
Get-SWDistPendingClient | Format-Table Hostname, ClientId
Get-SWDistPendingClient | Where-Object Hostname -eq 'PC-BUERO1' | Approve-SWDistClient -Ring 2 -Category Alle, Buero
```

Fangen Sie mit **zwei oder drei PCs** an und beobachten Sie eine Woche lang, bevor Sie alle anschließen.

## Schritt 10: Aufräumen und dokumentieren

- [ ] [Betriebsblatt](05-Betriebsblatt.md) vollständig ausgefüllt und für die Nachfolge abgelegt
- [ ] PFX-Sicherung auf dem USB-Stick im Tresor, Passwörter im Passwortmanager
- [ ] [Anleitung für Mitarbeitende](06-Anleitung-Mitarbeitende.md) ausgedruckt oder per E-Mail verteilt
- [ ] 7-Zip wieder entfernen, falls Sie es nicht brauchen: [Software entfernen](03-Alltagsaufgaben.md#software-von-allen-pcs-entfernen)
