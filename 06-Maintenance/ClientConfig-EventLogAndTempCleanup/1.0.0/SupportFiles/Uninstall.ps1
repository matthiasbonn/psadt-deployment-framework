param([string]$PackageRoot, [string]$SupportFiles)

$configPath = Join-Path $SupportFiles 'eventlog-tempcleanup.config.json'
if (Test-Path -LiteralPath $configPath)
{
    $config = Get-Content -LiteralPath $configPath -Raw | ConvertFrom-Json
    Unregister-ScheduledTask -TaskName $config.TempCleanup.TaskName -Confirm:$false -ErrorAction SilentlyContinue
}

Write-Output 'Event log sizes are intentionally retained. Temp cleanup scheduled task has been removed.'
