# Beispielpaket 7-Zip 24.09

`7zip/24.09/package.json` zeigt alle Felder, die der Agent auswertet. So wird daraus ein veröffentlichtes Paket:

```powershell
Import-Module .\src\SWDist.Admin\SWDist.Admin.psd1
Set-SWDistShare -Path \\FS01\SWDist$

# 1. Staging anlegen (ruft New-ADTTemplate auf, setzt LogPath in Config\config.psd1)
New-SWDistPackage -Id 7zip -Version 24.09 -Name '7-Zip' -Publisher 'Igor Pavlov' -CatalogCategory Werkzeuge

# 2. Beispiel-package.json übernehmen, MSI nach Source\Files\ kopieren,
#    Install-/Uninstall-Teil anpassen (Vorlage: packages\7zip\25.01\Source\Invoke-AppDeployToolkit.ps1)
Copy-Item .\examples\packages\7zip\24.09\package.json \\FS01\SWDist$\Admin\Staging\7zip\24.09\ -Force

# 3. In einer Test-VM direkt prüfen
#    \\FS01\SWDist$\Admin\Staging\7zip\24.09\Source\Invoke-AppDeployToolkit.exe -DeployMode Silent

# 4. Veröffentlichen und zuweisen
Publish-SWDistPackage -Path \\FS01\SWDist$\Admin\Staging\7zip\24.09
Add-SWDistAssignment -Package 7zip -Version 24.09 -Category Alle -Intent Required -Deadline (Get-Date).AddDays(14)
```

Den ProductCode vor dem Einsatz am konkreten MSI prüfen (z. B. `Get-ADTMsiTableProperty -Path .\7z2409-x64.msi -Table Property`).
`uninstallDetection` ist versionsunabhängig und wird verwendet, wenn eine Uninstall-Zuweisung ohne Version das Paket entfernt.
