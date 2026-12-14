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

Das PSADT-Toolkit selbst liegt nicht im Paket, sondern einmal zentral in `bootstrap/psadt-<version>/` (`"bootstrap": { "id": "psadt-4.1.7" }` in `package.json`).

## Herkunft

70 Pakete, am 14.12.2026 mit `ConvertFrom-SWDistTierheimRepository` aus dem Tierheim-Framework übernommen (alter Stand: Tag `tierheim-final`). Der alte Pfad steht in `origin.path`.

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
- **„Current“-Versionen (9 Pakete):** bitwardendesktop, everything, microsoftpowertoys, notepadplusplus, sysinternalssuite, visualstudiocode, windowsterminal, googlechromeenterprise, mozillafirefoxesr. Hier vor dem ersten Rollout eine feste Installer-Version eintragen (Ordnername, `version`, `detect.ps1`), sonst erkennt SWDist keine Updates.
- **7-Zip:** von 1.0.0 auf 25.01 umbenannt, weil Skript und Detection 25.01 erwarten (`origin.note`).
- **Rollen (`role-*`, 6 Pakete):** besser als SWDist-Kategorie mit eigenen Zuweisungen abbilden statt als Paket mit Abhängigkeiten.
- **00-onboarding:** hatte keine `package.json.txt`; Metadaten von Hand prüfen.

## Neues Paket oder neue Version

```powershell
Import-Module .\src\SWDist.Admin\SWDist.Admin.psd1
# neue Version: Ordner kopieren, Version in package.json und detect.ps1 anpassen, Installer nach Source\Files
Copy-Item .\packages\7zip\25.01 .\packages\7zip\26.00 -Recurse
Set-SWDistShare -Path \\FS01\SWDist$
Publish-SWDistPackage -Path .\packages\7zip\26.00   # prüft package.json, packt Source\, schreibt Hash
```

Veröffentlichte Versionen sind unveränderlich: Änderungen immer als neue Version oder neue `revision`.
