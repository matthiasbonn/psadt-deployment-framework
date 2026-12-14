# Migration: Tierheim-Framework → SWDist

Entscheidung vom 14.12.2026: SWDist ist der Kern, das Tierheim-Framework liefert Paketbestand und Betriebsideen.

**Stand 0.4.0:** Die Konvertierung ist erledigt. Alle 70 Pakete liegen fertig unter `packages/<id>/<version>/`, der PSADT-Bootstrap unter `bootstrap/psadt-4.1.8/`, der alte Katalog unter `migration/tierheim/`. Der alte Tierheim-Stand ist nur noch über den Git-Tag `tierheim-final` erreichbar. Schritt 2 unten ist damit nur noch für Nachzügler nötig (z. B. ein Paket, das jemand noch im alten Layout hat).

## Was übernommen wird

| Tierheim | SWDist | Wie |
| --- | --- | --- |
| Paketordner `<Bereich>\<Paket>\<Version>` | `Admin\Staging\<id>\<version>` → `Repository\Packages` | `ConvertFrom-SWDistTierheimPackage` / `-Repository` |
| `detection.ps1` | `detect.ps1`, Detection-Typ `Script` (Hash beim Veröffentlichen) | automatisch |
| (fehlt im Tierheim) | `uninstallDetection` ohne Versionsprüfung | von Hand je Paket, für die 70 Pakete im Repo erledigt (siehe `packages/README.md`) |
| `package.json.txt` | `package.json` (Name, Version, Beschreibung, Abhängigkeiten, Herkunft unter `origin`) | automatisch |
| `Framework\Bootstrap\PackageScaffold` | `Repository\Bootstrap\<id>` (ZIP + Hash) | `Publish-SWDistBootstrap` |
| `catalog.json`: Deployment Groups | Register-Kategorien | `Import-SWDistTierheimCatalog` |
| `catalog.json`: Ring-Versionen dev/pilot/broad | Required-Zuweisungen mit `ringOverrides` für Ring 0/1/2, ohne `publishedAt` | `Import-SWDistTierheimCatalog` |
| `enabled: false`, `blockedVersions` | `halted: true` | `Import-SWDistTierheimCatalog` |
| `client.json`: ring, deploymentGroups, packagePins, blockedPackages, features | Ring, Kategorien, `pins`, `blockedPackages`, Tags | `Get-SWDistTierheimClientMapping`, dann `Approve-`/`Set-SWDistClient` |
| Preflight `requireACPower`, `requireNoPendingReboot` | `requirements` in `package.json` (vorübergehend = später erneut, kein Fehlversuch) | von Hand je Paket |
| HTML-Statusreport | `New-SWDistStatusReport` | |

Nicht übernommen: `requireIdleSeconds` (der Agent läuft als SYSTEM in Sitzung 0, dort misst `GetLastInputInfo` nicht die Benutzersitzung, der Wert ist dort nicht aussagekräftig), AdminWeb (später). Der automatische Neustart (`rebootPolicy`) ist seit 0.4.0 als `framework.json` → `reboot` umgesetzt.

## Ablauf

```powershell
Import-Module .\src\SWDist.Admin\SWDist.Admin.psd1
Set-SWDistShare -Path \\FS01\SWDist$
$repo = 'D:\Git\psadt-deployment-framework'      # Klon, Installer in packages\<id>\<version>\Source\Files

# 1. Bootstrap einmalig veröffentlichen (PSADT-Version im Namen, unveränderlich)
Publish-SWDistBootstrap -Path "$repo\bootstrap\psadt-4.1.8" -Id psadt-4.1.8

# 2. Nur für Nachzügler im alten Layout: erst trocken, dann echt konvertieren; Warnungen lesen
#    ConvertFrom-SWDistTierheimPackage -Path <alter Paketordner> -Bootstrap psadt-4.1.8 -WhatIf

# 3. Jedes Paket in einer VM testen, dann veröffentlichen
Publish-SWDistPackage -Path "$repo\packages\gimp\3.2.4"
#    alle auf einmal (nur die mit Installer bzw. ohne Files-Bedarf):
#    Get-ChildItem "$repo\packages\*\*\package.json" | ForEach-Object { Publish-SWDistPackage -Path $_.DirectoryName }

# 4. Katalog übernehmen (nur bereits veröffentlichte Pakete)
Import-SWDistTierheimCatalog -CatalogPath "$repo\migration\tierheim\catalog.json" -WhatIf
Import-SWDistTierheimCatalog -CatalogPath "$repo\migration\tierheim\catalog.json"

# 5. Clients: SWDist-Agent installieren, dann mit den alten Werten freigeben
$m = Get-SWDistTierheimClientMapping -Path \\PC-001\c$\ProgramData\TierheimDeployment\client.json
Get-SWDistPendingClient | Where-Object Hostname -eq $m.Hostname | Approve-SWDistClient -Ring $m.Ring -Category (@('Alle') + $m.Categories)
Get-SWDistTargetPreview -Hostname $m.Hostname
```

Danach den Tierheim-Task auf dem Client entfernen, damit nicht zwei Agenten dieselbe Software verwalten.

## Worauf achten

- **Feste Versionen statt „Current“:** 9 Pakete im Bestand (u. a. Chrome, Firefox ESR, Notepad++, VS Code) haben `SoftwareVersion: Current`. SWDist kann dann nur die Paketversion (1.0.0) vergleichen und erkennt keine Updates. Vor der Übernahme feste Installer-Versionen eintragen.
- **Widersprüche zuerst bereinigen:** Beispiel 7-Zip: `package.json.txt` nannte 23.01 und `7z2301-x64.msi`, in `Files` lag `7z2501-x64.msi`, `detection.ps1` erwartet 25.01. Im Repo ist das bereits korrigiert (`packages/7zip/25.01`, Hinweis in `origin.note`).
- **DeployMode:** Tierheim-Pakete laufen immer `Silent`. Der Konverter übernimmt das. Wer Verschieben und Deadline nutzen will, stellt `install.deployMode` auf `Auto` und ergänzt die `SWDIST_NODEFER`-Konvention im Paket.
- **Konfigurationspakete und Rollen** (`ClientConfig-*`, `Role-*`) erscheinen nicht im Self-Service-Katalog. Rollen besser als SWDist-Kategorie mit eigenen Zuweisungen abbilden statt als Paket mit Abhängigkeiten.
- **Ringe:** Die übernommenen Zuweisungen bilden das Tierheim-Modell ab (Version je Ring, manuell). Für neue Versionen kann direkt die SWDist-Zeitstaffel genutzt werden (`Add-SWDistAssignment` mit `publishedAt`).
