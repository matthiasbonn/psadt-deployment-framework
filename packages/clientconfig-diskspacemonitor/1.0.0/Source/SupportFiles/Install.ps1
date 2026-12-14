param([string]$PackageRoot, [string]$SupportFiles)
$config = Get-Content -LiteralPath (Join-Path $SupportFiles 'diskspace-monitor.config.json') -Raw | ConvertFrom-Json
$base = Split-Path -Parent $config.OutputPath
New-Item -ItemType Directory -Force -Path $base | Out-Null
Copy-Item -LiteralPath (Join-Path $SupportFiles 'diskspace-monitor.config.json') -Destination (Join-Path $base 'diskspace-monitor.config.json') -Force
$scriptPath = Join-Path $base 'Invoke-DiskSpaceMonitor.ps1'
$lines = @(
    '$config = Get-Content -LiteralPath "$PSScriptRoot\diskspace-monitor.config.json" -Raw | ConvertFrom-Json',
    '$volumes = Get-CimInstance Win32_LogicalDisk -Filter "DriveType=3" | ForEach-Object { $freePercent = if ($_.Size -gt 0) { [math]::Round(($_.FreeSpace / $_.Size) * 100, 2) } else { 0 }; [pscustomobject]@{ DeviceID = $_.DeviceID; SizeGB = [math]::Round($_.Size / 1GB, 2); FreeGB = [math]::Round($_.FreeSpace / 1GB, 2); FreePercent = $freePercent; State = if ($freePercent -le $config.CriticalFreePercent) { "Critical" } elseif ($freePercent -le $config.WarningFreePercent) { "Warning" } else { "OK" } } }',
    '$volumes | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath $config.OutputPath -Encoding UTF8'
)
$lines | Set-Content -LiteralPath $scriptPath -Encoding UTF8
$trigger = New-ScheduledTaskTrigger -Daily -At ([datetime]::Parse($config.DailyAt))
$action = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument "-NoProfile -ExecutionPolicy Bypass -File `"$scriptPath`""
Register-ScheduledTask -TaskName $config.TaskName -Action $action -Trigger $trigger -Description 'Baseline.IT disk space monitor.' -Force | Out-Null
