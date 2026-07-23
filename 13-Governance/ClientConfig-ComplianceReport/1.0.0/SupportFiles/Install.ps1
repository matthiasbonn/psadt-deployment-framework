param([string]$PackageRoot, [string]$SupportFiles)
$out = 'C:\ProgramData\Baseline.IT\ComplianceReport'
New-Item -ItemType Directory -Force -Path $out | Out-Null
$secureBoot = $null
try { $secureBoot = Confirm-SecureBootUEFI } catch { $secureBoot = $null }
$report = [ordered]@{
    ComputerName = $env:COMPUTERNAME
    GeneratedOn = Get-Date -Format s
    OS = Get-CimInstance Win32_OperatingSystem | Select-Object Caption, Version, BuildNumber, InstallDate, LastBootUpTime
    TPM = Get-Tpm -ErrorAction SilentlyContinue
    SecureBoot = $secureBoot
    BitLocker = @(Get-BitLockerVolume -ErrorAction SilentlyContinue | Select-Object MountPoint, VolumeStatus, ProtectionStatus, EncryptionPercentage)
    Defender = Get-MpComputerStatus -ErrorAction SilentlyContinue
    Firewall = @(Get-NetFirewallProfile | Select-Object Name, Enabled, DefaultInboundAction, DefaultOutboundAction)
    Hotfixes = @(Get-HotFix | Sort-Object InstalledOn -Descending | Select-Object -First 20)
}
$report | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath (Join-Path $out 'compliance-report.json') -Encoding UTF8
