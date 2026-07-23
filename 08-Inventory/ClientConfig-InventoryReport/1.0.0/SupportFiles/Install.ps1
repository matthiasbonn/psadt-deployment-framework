param([string]$PackageRoot, [string]$SupportFiles)
$out = 'C:\ProgramData\Baseline.IT\Inventory'
New-Item -ItemType Directory -Force -Path $out | Out-Null
$report = [ordered]@{
    ComputerName = $env:COMPUTERNAME
    GeneratedOn = Get-Date -Format s
    ComputerSystem = Get-CimInstance Win32_ComputerSystem | Select-Object Manufacturer, Model, Domain, TotalPhysicalMemory
    BIOS = Get-CimInstance Win32_BIOS | Select-Object SerialNumber, SMBIOSBIOSVersion, ReleaseDate
    OS = Get-CimInstance Win32_OperatingSystem | Select-Object Caption, Version, BuildNumber, InstallDate
    TPM = Get-Tpm -ErrorAction SilentlyContinue
    BitLocker = @(Get-BitLockerVolume -ErrorAction SilentlyContinue | Select-Object MountPoint, ProtectionStatus, VolumeStatus)
    Software = @(Get-ItemProperty HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*, HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\* -ErrorAction SilentlyContinue | Where-Object DisplayName | Select-Object DisplayName, DisplayVersion, Publisher)
}
$report | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath (Join-Path $out 'inventory-report.json') -Encoding UTF8
$report.Software | Export-Csv -NoTypeInformation -Encoding UTF8 -LiteralPath (Join-Path $out 'software-inventory.csv')
