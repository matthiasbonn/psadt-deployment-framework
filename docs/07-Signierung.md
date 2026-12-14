# Signierung von Paketen und Config

**Warum:** Ohne Signierung führt jeder, der in `Repository\` auf dem Share schreiben kann, Code als SYSTEM auf allen Clients aus. Das betrifft einen kompromittierten Admin-PC, ein falsch gesetztes NTFS-Recht und einen Angreifer auf dem Fileserver. Mit Signierung braucht er zusätzlich den Privatschlüssel des Signaturzertifikats, und der liegt nicht auf dem Share.

## Was signiert wird

| Datei | Warum das reicht |
| --- | --- |
| `Repository\Config\*.json` (framework, rings, categories, assignments, clients) | Wer was bekommt |
| `Repository\Packages\<id>\<version>-r<n>\package.json` | Enthält die SHA-256 von `package.zip`, `detect.ps1` und dem Bootstrap. Damit ist alles geschützt, was der Agent ausführt |
| `Repository\Catalog\catalog.json` | Anzeige im Self-Service |

Neben jeder Datei liegt `<Datei>.sig` (JSON). Signiert wird ein Text aus `SWDIST-SIG-V1`, relativem Pfad, SHA-256 der Datei und Zeitstempel (RSA, SHA-256, PKCS#1 v1.5). Daraus folgt:

- Eine Signatur lässt sich nicht auf eine andere Datei übertragen, weil der Pfad mit signiert ist.
- **Rollback-Schutz:** Der Agent merkt sich je Config-Datei den Zeitstempel des zuletzt akzeptierten Stands. Ein älterer, ebenfalls gültig signierter Stand wird abgelehnt, etwa ein zurückkopiertes `assignments.json` aus `Admin\History`.
- Vertrauen kommt nur aus der lokalen `agent.json` des Clients (`signing.trustedThumbprints`). Diese Datei dürfen nur SYSTEM und Admins schreiben. Das Zertifikat in der `.sig` dient nur der Prüfung. Der Agent berechnet den Thumbprint selbst aus den Zertifikatsbytes, ein gefälschter Thumbprint in der `.sig` hilft also nicht.

## Modi auf dem Client (`agent.json` → `signing.mode`)

| Modus | Verhalten |
| --- | --- |
| `Off` | Wie bis 0.4.0. Im Log steht bei jedem Lauf eine Warnung |
| `Audit` | Prüft und protokolliert Fehler (`Component Signing`), verwendet die Dateien aber trotzdem. Zum Einführen |
| `Enforce` | Config mit fehlender oder falscher Signatur: der Agent arbeitet mit dem letzten gültigen Stand aus dem Cache. Paket mit fehlender oder falscher Signatur: wird nicht installiert, Status Failed. Unbekannter Moduswert: zählt als Enforce |

## Einrichten (einmalig, Admin-PC unter Windows)

```powershell
Import-Module .\src\SWDist.Admin\SWDist.Admin.psd1
Set-SWDistShare -Path \\FS01\SWDist$

# 1. Zertifikat erzeugen (RSA 3072, 5 Jahre, CurrentUser\My) und PFX offline sichern
$cert = New-SWDistSigningCertificate -PfxPath E:\Tresor\swdist-signing.pfx
$cert.Thumbprint

# 2. Signierung für den Share einschalten: schreibt Admin\signing.json (Pflicht + Thumbprints) und signiert alles
Enable-SWDistSigning -Thumbprint $cert.Thumbprint
Test-SWDistRepositorySignature | Where-Object { -not $_.Valid }     # sollte leer sein

# 3. Clients: zuerst Audit, nach einem sauberen Tag Enforce
.\setup\Install-SWDistAgent.ps1 -SharePath \\FS01\SWDist$ -ShareUser FS01\swdist-client -TrustedThumbprint <Thumbprint> -SigningMode Audit
.\setup\Install-SWDistAgent.ps1 -SharePath \\FS01\SWDist$ -ShareUser FS01\swdist-client -TrustedThumbprint <Thumbprint>   # Standard: Enforce
```

Danach signieren alle Admin-Befehle automatisch: `Publish-SWDistPackage`, `Add-/Set-/Remove-SWDistAssignment`, `Approve-/Set-SWDistClient` und alle anderen, die Config oder Katalog schreiben. Auf einem anderen Admin-PC genügt es, das Zertifikat aus der PFX in `CurrentUser\My` zu importieren. Das Modul findet es über `Admin\signing.json` selbst. Ist dort `required: true` eingetragen und kein Zertifikat greifbar, schreibt kein Admin-Befehl mehr. So kann niemand versehentlich unsigniert veröffentlichen.

## Zertifikatswechsel ohne Neuinstallation

1. Neues Zertifikat erzeugen.
2. Beide Thumbprints auf den Clients eintragen: `Install-SWDistAgent.ps1 … -TrustedThumbprint <alt>,<neu>`, oder bei einer neuen Installation gleich beide.
3. `Set-SWDistSigningCertificate -Thumbprint <neu>`, `Enable-SWDistSigning -Thumbprint <alt>,<neu>`. Damit wird alles mit dem neuen Zertifikat neu signiert.
4. Später den alten Thumbprint auf den Clients entfernen.

## Was Signierung nicht abdeckt

- **Lesbarkeit:** Pakete und Config bleiben für `swdist-client` lesbar. Signierung schützt die Integrität, nicht die Vertraulichkeit.
- **Agent-Code auf dem Client:** `C:\ProgramData\SWDist\Agent` schützen die NTFS-Rechte (nur SYSTEM und Admins schreiben). Ein Selbst-Update des Agenten gibt es nicht.
- **Inbox:** Status und Logs der Clients sind nicht signiert. Sie dienen nur der Anzeige.
- **Verlust des Privatschlüssels:** Ohne PFX-Sicherung muss jeder Client einen neuen Thumbprint bekommen. Die PFX gehört offline in einen Tresor und nicht auf den Share.
