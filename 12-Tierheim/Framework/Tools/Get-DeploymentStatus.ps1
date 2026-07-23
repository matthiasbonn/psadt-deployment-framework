[CmdletBinding()]
param
(
    [Parameter(Mandatory = $false)]
    [string]$StatePath = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..\State')).Path,

    [Parameter(Mandatory = $false)]
    [switch]$ShowPackages
)

Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Stop'

if (-not (Test-Path -LiteralPath $StatePath -PathType Container))
{
    throw "State path not found: $StatePath"
}

$stateFiles = @(Get-ChildItem -LiteralPath $StatePath -Filter '*.json' -File)
if ($stateFiles.Count -eq 0)
{
    Write-Host "No state files found in $StatePath."
    return
}

$states = foreach ($file in $stateFiles)
{
    Get-Content -LiteralPath $file.FullName -Raw | ConvertFrom-Json
}

if ($ShowPackages)
{
    $rows = foreach ($state in $states)
    {
        foreach ($package in @($state.packages))
        {
            [pscustomobject]@{
                Client = $state.clientId
                Ring = $state.ring
                Package = $package.id
                Version = $package.version
                Status = $package.status
                ExitCode = $package.exitCode
                LastRun = $state.lastRun
            }
        }
    }

    $rows | Sort-Object Client, Package | Format-Table -AutoSize
}
else
{
    $rows = foreach ($state in $states)
    {
        $failed = @($state.packages | Where-Object { $_.status -match '^failed' }).Count
        $deferred = @($state.packages | Where-Object { $_.status -match '^deferred' }).Count
        $installed = @($state.packages | Where-Object { $_.status -match '^installed' -or $_.status -eq 'detected' }).Count
        $pendingReboot = if ($state.PSObject.Properties.Name -contains 'pendingReboot') { $state.pendingReboot } else { $false }
        $inventory = if ($state.PSObject.Properties.Name -contains 'inventory') { $state.inventory } else { [pscustomobject]@{} }
        [pscustomobject]@{
            Client = $state.clientId
            Ring = $state.ring
            LastRun = $state.lastRun
            InsideWindow = $state.insideMaintenanceWindow
            PendingReboot = $pendingReboot
            FreeMb = $inventory.systemDriveFreeMb
            OK = $installed
            Deferred = $deferred
            Failed = $failed
        }
    }

    $rows | Sort-Object Client | Format-Table -AutoSize
}
