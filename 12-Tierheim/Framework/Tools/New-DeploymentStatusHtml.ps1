[CmdletBinding()]
param
(
    [Parameter(Mandatory = $false)]
    [string]$StatePath = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..\State')).Path,

    [Parameter(Mandatory = $false)]
    [string]$OutputPath = (Join-Path (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..\Reports')).Path 'deployment-status.html')
)

Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Stop'

function New-Directory
{
    param([Parameter(Mandatory = $true)][string]$Path)

    if (-not (Test-Path -LiteralPath $Path -PathType Container))
    {
        New-Item -ItemType Directory -Path $Path -Force | Out-Null
    }
}

function Encode-Html
{
    param($Value)

    [System.Net.WebUtility]::HtmlEncode([string]$Value)
}

if (-not (Test-Path -LiteralPath $StatePath -PathType Container))
{
    throw "State path not found: $StatePath"
}

New-Directory -Path (Split-Path -Parent $OutputPath)

$stateFiles = @(Get-ChildItem -LiteralPath $StatePath -Filter '*.json' -File)
$states = foreach ($file in $stateFiles)
{
    Get-Content -LiteralPath $file.FullName -Raw | ConvertFrom-Json
}

$clientRows = foreach ($state in $states)
{
    $failed = @($state.packages | Where-Object { $_.status -match '^failed' }).Count
    $deferred = @($state.packages | Where-Object { $_.status -match '^deferred' }).Count
    $ok = @($state.packages | Where-Object { $_.status -match '^installed' -or $_.status -eq 'detected' }).Count
    $pendingReboot = if ($state.PSObject.Properties.Name -contains 'pendingReboot') { $state.pendingReboot } else { $false }
    $inventory = if ($state.PSObject.Properties.Name -contains 'inventory') { $state.inventory } else { [pscustomobject]@{} }

    "<tr><td>$(Encode-Html $state.clientId)</td><td>$(Encode-Html $state.ring)</td><td>$(Encode-Html $state.lastRun)</td><td>$ok</td><td>$deferred</td><td>$failed</td><td>$pendingReboot</td><td>$(Encode-Html $inventory.osCaption)</td><td>$(Encode-Html $inventory.model)</td><td>$(Encode-Html $inventory.systemDriveFreeMb)</td></tr>"
}

$packageRows = foreach ($state in $states)
{
    foreach ($package in @($state.packages))
    {
        $statusClass = if ($package.status -match '^failed') { 'bad' } elseif ($package.status -match '^deferred') { 'warn' } else { 'ok' }
        "<tr><td>$(Encode-Html $state.clientId)</td><td>$(Encode-Html $package.id)</td><td>$(Encode-Html $package.version)</td><td class=""$statusClass"">$(Encode-Html $package.status)</td><td>$(Encode-Html $package.exitCode)</td><td>$(Encode-Html $package.attempts)</td><td>$(Encode-Html $package.cooldownUntil)</td></tr>"
    }
}

$generatedAt = Get-Date -Format 'yyyy-MM-dd HH:mm:ss'
$html = @"
<!doctype html>
<html lang="de">
<head>
  <meta charset="utf-8">
  <title>Tierheim Deployment Status</title>
  <style>
    body { font-family: Segoe UI, Arial, sans-serif; margin: 24px; color: #1f2933; background: #f7f8fa; }
    h1, h2 { margin: 0 0 12px 0; }
    h2 { margin-top: 28px; }
    table { border-collapse: collapse; width: 100%; background: #fff; }
    th, td { border: 1px solid #d8dee6; padding: 7px 9px; text-align: left; font-size: 13px; }
    th { background: #edf1f5; }
    .ok { color: #176b3a; font-weight: 600; }
    .warn { color: #8a5a00; font-weight: 600; }
    .bad { color: #a32121; font-weight: 600; }
    .meta { color: #5b6470; margin-bottom: 18px; }
  </style>
</head>
<body>
  <h1>Tierheim Deployment Status</h1>
  <div class="meta">Erzeugt am $generatedAt aus $(Encode-Html $StatePath)</div>
  <h2>Clients</h2>
  <table>
    <thead><tr><th>Client</th><th>Ring</th><th>Letzter Lauf</th><th>OK</th><th>Deferred</th><th>Failed</th><th>Pending Reboot</th><th>OS</th><th>Model</th><th>Free MB</th></tr></thead>
    <tbody>
      $($clientRows -join "`n")
    </tbody>
  </table>
  <h2>Pakete</h2>
  <table>
    <thead><tr><th>Client</th><th>Paket</th><th>Version</th><th>Status</th><th>Exit Code</th><th>Attempts</th><th>Cooldown Until</th></tr></thead>
    <tbody>
      $($packageRows -join "`n")
    </tbody>
  </table>
</body>
</html>
"@

$html | Set-Content -LiteralPath $OutputPath -Encoding UTF8
Write-Host "Wrote HTML report: $OutputPath"
