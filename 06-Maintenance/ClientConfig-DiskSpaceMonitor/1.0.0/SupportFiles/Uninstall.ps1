param([string]$PackageRoot, [string]$SupportFiles)
$config = Get-Content -LiteralPath (Join-Path $SupportFiles 'diskspace-monitor.config.json') -Raw | ConvertFrom-Json
Unregister-ScheduledTask -TaskName $config.TaskName -Confirm:$false -ErrorAction SilentlyContinue
Remove-Item -LiteralPath 'C:\ProgramData\Baseline.IT\DiskSpace' -Recurse -Force -ErrorAction SilentlyContinue
