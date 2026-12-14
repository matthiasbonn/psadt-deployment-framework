# Paketbestand

Jedes Paket liegt unter `packages/<id>/<version>/` und ist direkt ein SWDist-Staging-Ordner:

```
packages/<id>/<version>/
├── package.json                    # Metadaten, Detection, Abhängigkeiten, Katalog, Herkunft (origin)
├── detect.ps1                      # Detection-Skript (Typ Script, Hash beim Veröffentlichen)
└── Source/
    ├── Invoke-AppDeployToolkit.ps1 # PSADT-v4-Skript des Pakets
    ├── Files/                      # Installer: NICHT im Git (siehe .gitignore), nur lokal/auf dem Share
    └── SupportFiles/               # Hilfsskripte und Configs: im Git
```

Das PSADT-Toolkit selbst liegt nicht im Paket, sondern einmal zentral in `bootstrap/psadt-<version>/` (`"bootstrap": { "id": "psadt-4.1.8" }` in `package.json`).

## Herkunft

70 Pakete (PSADT-Bootstrap 4.1.8 seit 0.5.0), am 14.12.2026 mit `ConvertFrom-SWDistTierheimRepository` aus dem Tierheim-Framework übernommen (alter Stand: Tag `tierheim-final`). Der alte Pfad steht in `origin.path`.

| Alter Bereich | Pakete |
| --- | --- |
| 00-Baseline | 10 |
| 01-Office | 1 |
| 02-Security | 10 |
| 03-Backup | 2 |
| 04-BrowserUX | 7 |
| 05-Branding | 3 |
| 06-Maintenance | 7 |
| 07-Repair | 1 |
| 08-Inventory | 2 |
| 10-Onboarding | 11 |
| 11-Offboarding | 1 |
| 12-Tierheim | 9 |
| 13-Governance | 6 |

## Vor dem Veröffentlichen prüfen

- **Installer:** `Source/Files` ist im Git leer. Die Installer gehören lokal in genau diesen Ordner (Git ignoriert sie) oder direkt in `Admin\Staging` auf dem Share.
- **„Current“-Vorlagen (9 Pakete, Ordner `1.0.0`):** bitwardendesktop, everything, microsoftpowertoys, notepadplusplus, sysinternalssuite, visualstudiocode, windowsterminal, googlechromeenterprise, mozillafirefoxesr. Diese Ordner sind Vorlagen: `Publish-SWDistPackage` verweigert sie, weil SWDist mit „Current“ keine Updates erkennt. Eine feste Version entsteht aus dem heruntergeladenen Installer, siehe unten. Ihre `detect.ps1` prüfen seit 0.5.0 die Mindestversion. Windows Terminal (MSIX) erkennt der Agent jetzt über `Get-AppxProvisionedPackage`. Sysinternals schreibt eine Versionsdatei, weil es keinen Uninstall-Eintrag hat.
- **Deinstallation (`uninstallDetection`, seit 0.5.1):** Jedes Paket hat eine eigene, versionsfreie Erkennung für Uninstall-Zuweisungen. Apps: Uninstall-Eintrag per `displayNameRegex` (dieselbe Regex wie in `detect.ps1`). Config- und Rollen-Pakete: Marker-Schlüssel unter `HKLM:\SOFTWARE\Baseline.IT\…` existiert. Sysinternals: `procexp64.exe` vorhanden. Windows Terminal: `detect-uninstall.ps1`. 00-onboarding: `Enabled = 1`, weil die Deinstallation den Schlüssel stehen lässt und nur `Enabled = 0` setzt. Bei neuen Paketen mit Script-Detection immer eine `uninstallDetection` mitgeben, sonst warnt `Publish-SWDistPackage`.
- **00-onboarding Detection korrigiert (0.5.1):** `detect.ps1` las `AgentVersion`, das Paket schreibt aber `Version`. Die Installation wäre nie erkannt worden.
- **7-Zip:** von 1.0.0 auf 25.01 umbenannt, weil Skript und Detection 25.01 erwarten (`origin.note`).
- **Rollen (`role-*`, 6 Pakete):** besser als SWDist-Kategorie mit eigenen Zuweisungen abbilden statt als Paket mit Abhängigkeiten.
- **00-onboarding:** hatte keine `package.json.txt`; Metadaten von Hand prüfen.

## Neue Version (auch für die „Current“-Vorlagen)

```powershell
Import-Module .\src\SWDist.Admin\SWDist.Admin.psd1
# Installer herunterladen, dann: Version wird aus dem Installer gelesen (MSI, EXE, MSIX; ZIP braucht -Version)
New-SWDistPackageVersion -Path .\packages\notepadplusplus\1.0.0 -InstallerPath $HOME\Downloads\npp.8.8.8.Installer.x64.exe
New-SWDistPackageVersion -Path .\packages\7zip\25.01 -InstallerPath $HOME\Downloads\7z2600-x64.msi
New-SWDistPackageVersion -Path .\packages\sysinternalssuite\1.0.0 -InstallerPath $HOME\Downloads\SysinternalsSuite.zip -Version 2026.12.01

Test-SWDistPackageReadiness -Path .\packages\notepadplusplus\8.8.8    # leer = bereit
Set-SWDistShare -Path \\FS01\SWDist$
Publish-SWDistPackage -Path .\packages\notepadplusplus\8.8.8          # prüft, packt Source\, schreibt Hash, signiert
```

`New-SWDistPackageVersion` kopiert den Ordner ohne Installer und setzt `version` in `package.json`, `AppVersion` im PSADT-Skript und die Mindestversion in `detect.ps1`. Den Installer legt es unter dem Namen ab, den das Skript erwartet (`origin.installerFile`). SHA-256 und Originalname des Installers landen in `origin`. Danach die neue Version in der VM testen und den Ordner committen. Der Installer selbst kommt nicht ins Git.

Veröffentlichte Versionen sind unveränderlich: Änderungen immer als neue Version oder neue `revision`.
