# Detection (SWDist): Windows Terminal ist ein provisioniertes MSIX-Paket, kein Uninstall-Eintrag.
# Exit 0 = für alle Benutzer bereitgestellt (mindestens $minimumVersion), sonst 1. Läuft als SYSTEM/Admin.
$packageName = 'Microsoft.WindowsTerminal'
$minimumVersion = $null   # SWDIST:MINIMUMVERSION

$prov = @(Get-AppxProvisionedPackage -Online -ErrorAction SilentlyContinue | Where-Object { $_.DisplayName -eq $packageName })
foreach ($p in $prov) {
    if ($null -eq $minimumVersion -or [version]$p.Version -ge [version]$minimumVersion) {
        Write-Output "Detected $($p.PackageName)."
        exit 0
    }
}
exit 1
