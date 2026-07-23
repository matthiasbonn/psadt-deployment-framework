[CmdletBinding()]
param()

Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Stop'

$pidFile = Join-Path -Path (Join-Path $PSScriptRoot 'Runtime') -ChildPath 'adminweb.pids.json'
if (Test-Path -LiteralPath $pidFile -PathType Leaf)
{
    $pids = Get-Content -Raw -LiteralPath $pidFile | ConvertFrom-Json
    foreach ($processId in @($pids.apiPid, $pids.caddyPid))
    {
        if ($null -ne $processId)
        {
            Stop-Process -Id ([int]$processId) -Force -ErrorAction SilentlyContinue
        }
    }

    Remove-Item -LiteralPath $pidFile -Force
}
else
{
    Get-CimInstance Win32_Process -Filter "Name = 'powershell.exe'" |
        Where-Object { $_.CommandLine -match 'AdminApi\.ps1' } |
        ForEach-Object { Stop-Process -Id $_.ProcessId -Force }
}

Write-Host 'Stopped AdminWeb processes.'
