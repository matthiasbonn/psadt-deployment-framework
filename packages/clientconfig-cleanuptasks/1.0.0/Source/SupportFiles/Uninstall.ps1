param([string]$PackageRoot, [string]$SupportFiles)
$config = Get-Content -LiteralPath (Join-Path $SupportFiles 'cleanup.config.json') -Raw | ConvertFrom-Json
Unregister-ScheduledTask -TaskName $config.TaskName -Confirm:$false -ErrorAction SilentlyContinue
Remove-Item -LiteralPath 'C:\ProgramData\Baseline.IT\Cleanup' -Recurse -Force -ErrorAction SilentlyContinue
