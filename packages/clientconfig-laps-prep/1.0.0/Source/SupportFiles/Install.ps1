param([string]$PackageRoot, [string]$SupportFiles)
$out = 'C:\ProgramData\Baseline.IT\LAPS-Prep'
New-Item -ItemType Directory -Force -Path $out | Out-Null
$adminGroup = Get-LocalGroup -SID 'S-1-5-32-544'
$data = [ordered]@{
    ComputerName = $env:COMPUTERNAME
    GeneratedOn = Get-Date -Format s
    WindowsLapsPolicyPath = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\LAPS'
    WindowsLapsPolicyExists = Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\LAPS'
    LocalAdministrators = @(Get-LocalGroupMember -Group $adminGroup.Name -ErrorAction SilentlyContinue | Select-Object Name, ObjectClass, PrincipalSource, SID)
    AdmPwdDllPresent = Test-Path "$env:windir\System32\AdmPwd.dll"
}
$data | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath (Join-Path $out 'laps-readiness.json') -Encoding UTF8
