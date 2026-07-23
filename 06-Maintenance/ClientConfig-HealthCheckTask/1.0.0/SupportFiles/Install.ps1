param([string]$PackageRoot, [string]$SupportFiles)
$config = Get-Content -LiteralPath (Join-Path $SupportFiles 'healthcheck.config.json') -Raw | ConvertFrom-Json
$basePath = Split-Path -Parent $config.OutputPath
New-Item -ItemType Directory -Force -Path $basePath | Out-Null
$scriptPath = Join-Path $basePath 'Invoke-HealthCheck.ps1'
$lines = @(
    '$secureBoot = $null',
    'try { $secureBoot = Confirm-SecureBootUEFI } catch { $secureBoot = $null }',
    '$report = [ordered]@{',
    '  ComputerName = $env:COMPUTERNAME',
    '  GeneratedOn = Get-Date -Format s',
    '  Disk = @(Get-CimInstance Win32_LogicalDisk -Filter "DriveType=3" | Select-Object DeviceID, Size, FreeSpace)',
    '  Services = @(Get-Service WinDefend, wuauserv, BITS -ErrorAction SilentlyContinue | Select-Object Name, Status)',
    '  Firewall = @(Get-NetFirewallProfile | Select-Object Name, Enabled)',
    '  BitLocker = @(Get-BitLockerVolume -ErrorAction SilentlyContinue | Select-Object MountPoint, ProtectionStatus, VolumeStatus)',
    '  SecureBoot = $secureBoot',
    '}',
    '$report | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath "' + $config.OutputPath + '" -Encoding UTF8'
)
$lines | Set-Content -LiteralPath $scriptPath -Encoding UTF8
$trigger = New-ScheduledTaskTrigger -Daily -At ([datetime]::Parse($config.DailyAt))
$action = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument "-NoProfile -ExecutionPolicy Bypass -File `"$scriptPath`""
Register-ScheduledTask -TaskName $config.TaskName -Action $action -Trigger $trigger -Description 'Baseline.IT local health check.' -Force | Out-Null
