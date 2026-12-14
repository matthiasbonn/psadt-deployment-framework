# Detection (SWDist): Sysinternals Suite wird nur entpackt. Das Paket schreibt dabei "swdist.version" in den Zielordner.
# Exit 0 = vorhanden und mindestens $minimumVersion, sonst 1.
$installPath = Join-Path $env:ProgramFiles 'Sysinternals Suite'
$minimumVersion = $null   # SWDIST:MINIMUMVERSION

$marker = Join-Path $installPath 'swdist.version'
if (-not (Test-Path -LiteralPath (Join-Path $installPath 'procexp64.exe'))) { exit 1 }
if ($null -eq $minimumVersion) { exit 0 }
if (-not (Test-Path -LiteralPath $marker)) { exit 1 }
$installed = (Get-Content -LiteralPath $marker -TotalCount 1).Trim()
# Versionen der Suite sind Datumsangaben (z. B. 2026.12.01): als Version vergleichbar.
if ([version]$installed -ge [version]$minimumVersion) { Write-Output "Detected Sysinternals Suite $installed."; exit 0 }
exit 1
