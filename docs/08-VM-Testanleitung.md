# Testanleitung: SWDist in einer Windows-VM

Ziel: In einer Stunde prüfen, ob der Agent auf echtem Windows funktioniert. Zuerst automatisch mit Pester (Unit-, Plattform- und Ende-zu-Ende-Test mit echtem PSADT), danach von Hand gegen einen echten SMB-Share nach dem [Testplan](03-PoC-Testplan.md).

## 1. VM vorbereiten

| | Empfehlung |
| --- | --- |
| VM | Windows 11 24H2/25H2 (Hyper-V „Schnellerstellung“ oder Evaluierungs-ISO), 4 GB RAM, 60 GB Platte |
| Checkpoint | Direkt nach der Einrichtung einen Checkpoint „sauber“ anlegen: Jeder Testlauf beginnt dort |
| Konto | Lokaler Administrator. Für Self-Service-Tests zusätzlich ein Standardbenutzer |
| Repo | `git clone https://github.com/matthiasbonn/psadt-deployment-framework C:\SWDist`. Alternativ das Release-ZIP entpacken und `Get-ChildItem C:\SWDist -Recurse \| Unblock-File` ausführen |

Pester 5 installieren (Windows bringt nur Pester 3.4 mit):

```powershell
# PowerShell 5.1 als Administrator
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
Install-PackageProvider NuGet -MinimumVersion 2.8.5.201 -Force
Install-Module Pester -MinimumVersion 5.5.0 -Force -SkipPublisherCheck
Set-ExecutionPolicy -Scope Process Bypass -Force
```

## 2. Automatische Tests

```powershell
cd C:\SWDist
# Alles außer Ende-zu-Ende (verändert nichts an der Maschine außer HKCU-Testschlüsseln)
.\tests\Invoke-SWDistTests.ps1

# Mit Ende-zu-Ende: echter Agent-Lauf, PSADT 4.1.8, Signierung Enforce. Schreibt HKLM:\SOFTWARE\SWDist(E2E) und räumt danach auf.
.\tests\Invoke-SWDistTests.ps1 -E2E -ResultPath C:\SWDist\testResults-ps51.xml

# Dasselbe mit PowerShell 7, falls installiert
pwsh -File .\tests\Invoke-SWDistTests.ps1 -E2E -ResultPath C:\SWDist\testResults-pwsh.xml
```

Erwartung: 0 Fehler. Übersprungen werden nur Tests, die etwas anderes brauchen (z. B. E2E ohne `-E2E`).

| Testdatei | Prüft |
| --- | --- |
| `tests\Windows\Platform.Windows.Tests.ps1` | Fakten per CIM, Detection (Registry, Datei, Skript über Windows PowerShell 5.1), DPAPI-Anmeldedatei, Paket-Cache mit echtem PSADT-4.1.8-Bootstrap, PSADT-Aufruf mit Exit-Code und `SWDIST_NODEFER` |
| `tests\Windows\EndToEnd.Windows.Tests.ps1` | Share als lokaler Ordner, Signierung Enforce, Bootstrap + Testpaket veröffentlichen, Agent installiert per PSADT, zweiter Lauf idempotent, Deinstallation, manipulierte Zuweisung wird ignoriert |

Bei Fehlern helfen: das Agent-Log (`%TEMP%\SWDistE2EClient_*\Logs\SWDistAgent.log`), das PSADT-Log (`C:\Windows\Logs\Software\SWDist_*`). Mit `$env:SWDIST_E2E_KEEP = '1'` bleiben Share und Client-Ordner nach dem Test erhalten.

## 3. Von Hand gegen einen echten Share

Das Ende-zu-Ende-Skript nutzt einen lokalen Ordner als Share. Die SMB-Teile prüft man mit einem zweiten Rechner, etwa einer zweiten VM als Fileserver:

```powershell
# Fileserver-VM (als Admin)
.\setup\Initialize-SWDistFileServer.ps1 -Path C:\SWDistShare -ShareName 'SWDist$' -Harden

# Admin (auf dem Fileserver oder einem Admin-PC)
Import-Module .\src\SWDist.Admin\SWDist.Admin.psd1
Set-SWDistShare -Path \\FS01\SWDist$
$cert = New-SWDistSigningCertificate -PfxPath C:\Tresor\swdist-test.pfx
Enable-SWDistSigning -Thumbprint $cert.Thumbprint
Publish-SWDistBootstrap -Path .\bootstrap\psadt-4.1.8 -Id psadt-4.1.8
Publish-SWDistPackage -Path .\tests\fixtures\E2E\swdist-e2e\1.0
Add-SWDistAssignment -Package swdist-e2e -Version 1.0 -Category Alle -Intent Required

# Client-VM (als Admin)
.\setup\Install-SWDistAgent.ps1 -SharePath \\FS01\SWDist$ -ShareUser FS01\swdist-client -TrustedThumbprint $cert.Thumbprint -StartNow
# Admin: Get-SWDistPendingClient | Approve-SWDistClient -Ring 0 -Category Alle
# Client: Start-ScheduledTask -TaskPath '\SWDist\' -TaskName 'SWDist Agent'
```

Danach die Gruppen A, E und G des [Testplans](03-PoC-Testplan.md) durchgehen. Zum Schluss den Checkpoint „sauber“ wiederherstellen.

## 4. CI

GitHub Actions führt bei jedem Push dasselbe aus (`.github/workflows/ci.yml`):

- PSScriptAnalyzer mit Ziel PS 5.1 und 7.
- Alle Tests unter Windows PowerShell 5.1 und unter PowerShell 7 auf `windows-latest`, jeweils inklusive Ende-zu-Ende.
- Die Logik-Tests unter Linux.

Die VM-Tests bleiben trotzdem nötig. Die CI läuft nicht als SYSTEM, hat keinen echten SMB-Share und kein Notebook mit Akku.
