param([string]$PackageRoot, [string]$SupportFiles)
$config = Get-Content -LiteralPath (Join-Path $SupportFiles 'cleanup.config.json') -Raw | ConvertFrom-Json
$base = 'C:\ProgramData\Baseline.IT\Cleanup'
New-Item -ItemType Directory -Force -Path $base | Out-Null
Copy-Item -LiteralPath (Join-Path $SupportFiles 'cleanup.config.json') -Destination (Join-Path $base 'cleanup.config.json') -Force
$scriptPath = Join-Path $base 'Invoke-Cleanup.ps1'
$lines = @(
    '$config = Get-Content -LiteralPath "$PSScriptRoot\cleanup.config.json" -Raw | ConvertFrom-Json',
    '$cutoffTemp = (Get-Date).AddDays(-[int]$config.MaxTempAgeDays)',
    '$cutoffLogs = (Get-Date).AddDays(-[int]$config.MaxLogAgeDays)',
    'Get-ChildItem $env:TEMP -Recurse -Force -ErrorAction SilentlyContinue | Where-Object { -not $_.PSIsContainer -and $_.LastWriteTime -lt $cutoffTemp } | Remove-Item -Force -ErrorAction SilentlyContinue',
    'Get-ChildItem "C:\Windows\Temp" -Recurse -Force -ErrorAction SilentlyContinue | Where-Object { -not $_.PSIsContainer -and $_.LastWriteTime -lt $cutoffTemp } | Remove-Item -Force -ErrorAction SilentlyContinue',
    'Get-ChildItem "C:\ProgramData\Baseline.IT" -Recurse -File -Include *.log,*.txt,*.json -ErrorAction SilentlyContinue | Where-Object { $_.LastWriteTime -lt $cutoffLogs } | Remove-Item -Force -ErrorAction SilentlyContinue'
)
$lines | Set-Content -LiteralPath $scriptPath -Encoding UTF8
$trigger = New-ScheduledTaskTrigger -Daily -At ([datetime]::Parse($config.DailyAt))
$action = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument "-NoProfile -ExecutionPolicy Bypass -File `"$scriptPath`""
Register-ScheduledTask -TaskName $config.TaskName -Action $action -Trigger $trigger -Description 'Baseline.IT cleanup task.' -Force | Out-Null
