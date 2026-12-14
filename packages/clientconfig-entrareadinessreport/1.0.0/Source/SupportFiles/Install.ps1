param([string]$PackageRoot, [string]$SupportFiles)
$out = 'C:\ProgramData\Baseline.IT\EntraReadiness'
New-Item -ItemType Directory -Force -Path $out | Out-Null
Start-Process -FilePath "$env:SystemRoot\System32\dsregcmd.exe" -ArgumentList '/status' -Wait -NoNewWindow -RedirectStandardOutput (Join-Path $out 'dsregcmd-status.txt')
$secureBoot = $null
try { $secureBoot = Confirm-SecureBootUEFI } catch { $secureBoot = $null }
$report = [ordered]@{
    ComputerName = $env:COMPUTERNAME
    GeneratedOn = Get-Date -Format s
    OS = Get-CimInstance Win32_OperatingSystem | Select-Object Caption, Version, BuildNumber
    TPM = Get-Tpm -ErrorAction SilentlyContinue
    SecureBoot = $secureBoot
    BitLocker = @(Get-BitLockerVolume -ErrorAction SilentlyContinue | Select-Object MountPoint, ProtectionStatus, VolumeStatus)
    MdmEnrollmentKeys = @(Get-ChildItem 'HKLM:\SOFTWARE\Microsoft\Enrollments' -ErrorAction SilentlyContinue | Select-Object PSChildName)
}
$report | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath (Join-Path $out 'entra-readiness.json') -Encoding UTF8
