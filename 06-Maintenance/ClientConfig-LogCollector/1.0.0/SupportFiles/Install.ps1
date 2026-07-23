param([string]$PackageRoot, [string]$SupportFiles)
$base = 'C:\ProgramData\Baseline.IT\LogCollector'
New-Item -ItemType Directory -Force -Path $base | Out-Null
$script = Join-Path $base 'Collect-ClientLogs.ps1'
$lines = @(
    '$stamp = Get-Date -Format yyyyMMdd-HHmmss',
    '$root = "C:\ProgramData\Baseline.IT\LogCollector\Bundle-$stamp"',
    'New-Item -ItemType Directory -Force -Path $root | Out-Null',
    'wevtutil epl System (Join-Path $root "System.evtx")',
    'wevtutil epl Application (Join-Path $root "Application.evtx")',
    'wevtutil epl Security (Join-Path $root "Security.evtx")',
    'Copy-Item -Path "$env:ProgramData\PSAppDeployToolkit\Logs\*" -Destination $root -Recurse -Force -ErrorAction SilentlyContinue',
    'Get-BitLockerVolume -ErrorAction SilentlyContinue | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath (Join-Path $root "bitlocker.json") -Encoding UTF8',
    'Get-MpComputerStatus -ErrorAction SilentlyContinue | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath (Join-Path $root "defender.json") -Encoding UTF8',
    'Compress-Archive -Path "$root\*" -DestinationPath "$root.zip" -Force',
    'Write-Output "$root.zip"'
)
$lines | Set-Content -LiteralPath $script -Encoding UTF8
