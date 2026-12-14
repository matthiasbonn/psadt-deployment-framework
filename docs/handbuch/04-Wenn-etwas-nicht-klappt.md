# Wenn etwas nicht klappt

Erst einmal durchatmen: SWDist ist so gebaut, dass ein Fehler selten mehr als ein Programm auf einem PC betrifft. Ein kaputter Eintrag auf dem Freigabe-Ordner legt keinen PC lahm. Die PCs arbeiten dann mit dem letzten guten Stand weiter.

## Wo stehen die Informationen?

| Was | Wo | Womit öffnen |
| --- | --- | --- |
| **Agent-Log** (was der PC geprüft und getan hat) | auf dem PC: `C:\ProgramData\SWDist\Logs\SWDistAgent.log` | **CMTrace** (färbt Fehler rot, Teil des „Configuration Manager Support Center“) oder Editor |
| **Installations-Log** (was bei einer Installation genau passiert ist) | auf dem PC: `C:\Windows\Logs\Software\` | Editor oder CMTrace |
| **Kopie der Logs** nach Fehlern | auf dem Freigabe-Ordner: `Inbox\logs\` | Editor |
| **Status aller PCs** | Admin-PC: `Get-SWDistClientStatus` | PowerShell |

Im Agent-Log steht in jeder Zeile eine Komponente, die sagt, worum es geht: `Share` (Verbindung), `Signing` (Unterschrift), `Plan` (was ansteht), `Action` und `PSADT` (Installation), `Detection` (Prüfung danach), `Reboot` (Neustart).

**Trockenlauf:** Auf dem PC als Administrator zeigt dieser Befehl, was der Agent jetzt tun würde, ohne etwas zu installieren:

```powershell
powershell -ExecutionPolicy Bypass -File C:\ProgramData\SWDist\Agent\Start-SWDistAgent.ps1 -PlanOnly
```

**Vorschau vom Admin-PC:** `Get-SWDistTargetPreview -Hostname PC-BUERO1` zeigt Ring, Kategorien und Software, die dieser PC bekommen soll, mit Begründung.

## Ein PC bekommt die Software nicht

Gehen Sie diese Liste von oben nach unten durch. Meist ist es einer der ersten drei Punkte.

1. **Ist der PC schon an der Reihe?** Ring 2 bekommt neue Software erst 7 Tage nach dem Zuweisen, Ring 3 nur nach ausdrücklicher Freigabe. → `Get-SWDistTargetPreview -Hostname <PC>`
2. **Ist gerade Wartungsfenster?** Pflicht-Software kommt nur im Fenster. Im Agent-Log steht `Übersprungen: <paket> - OutsideMaintenanceWindow`.
3. **Ist der PC in der richtigen Kategorie?** → `Get-SWDistClient -Hostname <PC>`. Neue PCs, die Sie noch nicht eingeordnet haben, haben nur `Alle`.
4. **Hat der PC überhaupt nachgesehen?** `LastRun` in `Get-SWDistClientStatus`. Der Agent läuft beim Start, bei der Anmeldung und alle 2 Stunden. Sofort anstoßen (als Administrator am PC): `Start-ScheduledTask -TaskPath '\SWDist\' -TaskName 'SWDist Agent'`
5. **Ist die Zuweisung angehalten (Notbremse)?** → `Get-SWDistAssignment -Package <paket>`: Steht dort `halted: True`, mit `Resume-SWDistAssignment` fortsetzen.
6. **Gibt es eine Sperre für diesen PC?** → `Get-SWDistClient -Hostname <PC>`: Steht das Paket bei `blockedPackages` oder als `Excluded`-Zuweisung in einer seiner Kategorien?
7. **Wartet der PC auf einen Neustart oder läuft auf Akku?** Manche Pakete verlangen Netzstrom oder keinen ausstehenden Neustart. Dann verschiebt der Agent die Installation und versucht es später ohne Fehlerzählung. Im Log: `Preflight nicht erfüllt`.

## Eine Installation schlägt fehl (`Failed` > 0)

1. Im Agent-Log die rote Zeile mit dem Paketnamen suchen. Dort steht ein **Exit-Code**:

   | Exit-Code | Bedeutung | Was tun |
   | --- | --- | --- |
   | `1602` | Benutzer hat abgebrochen | nichts, der Agent versucht es später erneut |
   | `1618` | Eine andere Installation lief gerade (z. B. Windows Update) | nichts, der Agent versucht es später erneut |
   | `60000` und höher | Fehler im PSADT-Skript des Pakets | Installations-Log unter `C:\Windows\Logs\Software\` lesen |
   | andere | Fehler des Herstellers-Installers | Installations-Log lesen, Fehlercode im Internet suchen |

2. **`DetectionMismatch`** heißt: Die Installation meldete Erfolg, aber die Prüfung danach findet das Programm nicht. Meist passt die Version des Installers nicht zur Version des Pakets (falscher Installer in `Source\Files`). Mit `Get-SWDistInstallerVersion -Path <Installer>` die Version des Installers prüfen.
3. Der Agent versucht es nach **2, 8 und 24 Stunden** erneut, insgesamt höchstens **5-mal** je Paketversion. Danach steht im Log `MaxAttemptsReached`, und er lässt das Paket auf diesem PC in Ruhe. Eine neue Version oder Revision des Pakets startet die Zählung neu.
4. Tritt der Fehler auf **mehreren** PCs auf: Notbremse ziehen (`Suspend-SWDistAssignment`), bevor weitere PCs ihn bekommen.

## Der PC meldet sich gar nicht

| Anzeichen | Ursache | Lösung |
| --- | --- | --- |
| Log hat `SMB-Verbindung zu \\FS01\SWDist$ fehlgeschlagen`, dahinter z. B. „Netzwerkpfad nicht gefunden“ | PC erreicht `FS01` nicht | Ist `FS01` an? Hat er noch dieselbe IP? Am PC `Test-NetConnection FS01 -Port 445` ausführen: `TcpTestSucceeded` muss `True` sein |
| dieselbe Zeile, dahinter „Kennwort falsch“ oder „Zugriff verweigert“ | Passwort von `swdist-client` geändert oder Konto gesperrt | Auf dem PC `Install-SWDistAgent.ps1` mit denselben Angaben erneut ausführen und das aktuelle Passwort eingeben. Die PC-Kennung bleibt erhalten |
| Log-Datei fehlt ganz | Agent läuft nicht | Aufgabenplanung öffnen → `\SWDist\SWDist Agent`: Ist die Aufgabe aktiviert? Was steht unter „Ergebnis der letzten Ausführung“? |
| Virenschutz meldet etwas | Manche Sicherheitsprodukte blockieren PowerShell-Skripte, die als SYSTEM laufen | Ausnahme für `C:\ProgramData\SWDist\` einrichten, oder den Hersteller des Virenschutzes fragen |

## Zugriff verweigert auf den Freigabe-Ordner

Auf dem **Admin-PC**:

- Gespeicherte Anmeldung prüfen: `net use`. Steht `\\FS01\SWDist$` nicht in der Liste oder ist „Nicht verfügbar“, erneut verbinden: `net use \\FS01\SWDist$ /user:FS01\swdist-admin /persistent:yes *`
- Fehlermeldung **„Mehrfache Verbindungen zu einem Server … mit verschiedenen Benutzernamen“**: Windows erlaubt je Server nur ein Konto. Alle Verbindungen trennen (`net use * /delete`) und neu verbinden.
- Ein NAS statt eines Windows-Rechners: Viele NAS-Geräte können die feinen Rechte für den `Inbox`-Ordner nicht abbilden. Dann lieber einen Windows-PC als `FS01` nehmen.

## Signaturfehler

| Meldung | Bedeutung | Lösung |
| --- | --- | --- |
| Admin-Befehl: „Kein Signaturzertifikat“ | Auf diesem Admin-PC fehlt das Zertifikat | PFX importieren, siehe [Zweiten Admin-PC einrichten](03-Alltagsaufgaben.md#zweiten-admin-pc-einrichten) |
| Agent-Log `Component Signing`: Config ungültig | Jemand hat eine Datei auf dem Freigabe-Ordner von Hand geändert, statt die Admin-Befehle zu nutzen | Wenn **Sie** das waren und die Änderung stimmt: `Update-SWDistSignature`. Wenn **nicht**: Nichts unterschreiben, erst klären, wer die Datei geändert hat. Das kann ein Angriff sein |
| Paket „Signatur fehlt oder falsch“, Status Failed | wie oben, nur für ein Paket | Paket mit neuer Revision neu veröffentlichen |

`Test-SWDistRepositorySignature | Where-Object { -not $_.Valid }` zeigt alle Dateien mit Problemen.

## Mitarbeitende melden ein Problem

| „…“ | Ursache | Lösung |
| --- | --- | --- |
| „Der Software-Katalog ist leer“ | Für diesen PC ist noch nichts mit `Available` freigegeben, oder der Ring ist noch nicht dran | `Get-SWDistTargetPreview -Hostname <PC>` |
| „Ich kann das Programm im Katalog nicht deinstallieren“ | Deinstallieren geht nur bei Programmen, die über den Katalog installiert wurden. Pflicht-Software bleibt | so gewollt |
| „Kurz blitzt ein schwarzes Fenster auf“ | Beim Start des Katalogs, bekannter Schönheitsfehler | ignorieren |
| „Der PC hat einfach neu gestartet“ | Eine Installation brauchte einen Neustart. Der PC startet im Wartungsfenster mit 5 Minuten Vorwarnung neu | Für diesen PC abschalten: `Set-SWDistClient -Hostname <PC> -AutomaticReboot Off`, oder das Wartungsfenster anpassen |
| „Ständig kommen Hinweise, ich soll Programme schließen“ | Eine Pflicht-Installation wartet, Person klickt immer „Später“ | einmal „Jetzt installieren“ klicken lassen, oder in der Mittagspause erledigen lassen |

## Wenn gar nichts mehr hilft

- **Einen PC zurücksetzen:** `.\setup\Uninstall-SWDistAgent.ps1 -KeepIdentity` und danach `Install-SWDistAgent.ps1` erneut ausführen. Programme bleiben installiert, die PC-Kennung auch.
- **SWDist ganz abschalten:** Auf den PCs `Uninstall-SWDistAgent.ps1`. Alle installierten Programme bleiben, sie werden nur nicht mehr zentral gepflegt.
- **Hilfe holen:** Agent-Log und Installations-Log (Dateien von oben) sichern und mit einer Beschreibung, was Sie wann getan haben, an die Person weitergeben, die Ihnen hilft. Ohne Logs ist Fernhilfe Rätselraten.
