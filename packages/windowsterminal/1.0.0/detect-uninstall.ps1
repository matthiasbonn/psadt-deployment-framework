# Uninstall-Detection (SWDist): Windows Terminal gilt als vorhanden, solange irgendeine Version
# für alle Benutzer bereitgestellt ist. Exit 0 = vorhanden, sonst 1. Läuft als SYSTEM/Admin.
$packageName = 'Microsoft.WindowsTerminal'

$prov = @(Get-AppxProvisionedPackage -Online -ErrorAction SilentlyContinue | Where-Object { $_.DisplayName -eq $packageName })
if ($prov.Count -gt 0) {
    Write-Output "Detected $($prov[0].PackageName)."
    exit 0
}
exit 1
