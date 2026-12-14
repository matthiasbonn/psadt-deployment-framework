param([string]$PackageRoot, [string]$SupportFiles)
$config = Get-Content -LiteralPath (Join-Path $SupportFiles 'word-default-font.config.json') -Raw | ConvertFrom-Json
Unregister-ScheduledTask -TaskName $config.TaskName -Confirm:$false -ErrorAction SilentlyContinue
Remove-Item -LiteralPath 'C:\ProgramData\Baseline.IT\WordDefaultFont' -Recurse -Force -ErrorAction SilentlyContinue
