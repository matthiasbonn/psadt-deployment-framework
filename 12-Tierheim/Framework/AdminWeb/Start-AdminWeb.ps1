[CmdletBinding()]
param
(
    [Parameter(Mandatory = $false)]
    [string]$ShareRoot = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..\..')).Path,

    [Parameter(Mandatory = $false)]
    [string]$CaddyPath = 'caddy.exe',

    [Parameter(Mandatory = $false)]
    [int]$ApiPort = 8787,

    [Parameter(Mandatory = $false)]
    [int]$WebPort = 8085
)

Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Stop'

$apiScript = Join-Path -Path $PSScriptRoot -ChildPath 'api\AdminApi.ps1'
$caddyFile = Join-Path -Path $PSScriptRoot -ChildPath 'Caddyfile'
$runtimePath = Join-Path -Path $PSScriptRoot -ChildPath 'Runtime'
$runtimeCaddyFile = Join-Path -Path $runtimePath -ChildPath 'Caddyfile.generated'
$pidFile = Join-Path -Path $runtimePath -ChildPath 'adminweb.pids.json'

if (-not (Test-Path -LiteralPath $apiScript -PathType Leaf))
{
    throw "Admin API script not found: $apiScript"
}

if (-not (Test-Path -LiteralPath $caddyFile -PathType Leaf))
{
    throw "Caddyfile not found: $caddyFile"
}

if (-not (Test-Path -LiteralPath $runtimePath -PathType Container))
{
    New-Item -ItemType Directory -Path $runtimePath -Force | Out-Null
}

(Get-Content -Raw -LiteralPath $caddyFile).
    Replace('127.0.0.1:8085', "127.0.0.1:$WebPort").
    Replace('127.0.0.1:8787', "127.0.0.1:$ApiPort") |
    Set-Content -LiteralPath $runtimeCaddyFile -Encoding UTF8

$apiArgs = @(
    '-NoProfile',
    '-ExecutionPolicy',
    'Bypass',
    '-File',
    "`"$apiScript`"",
    '-ShareRoot',
    "`"$ShareRoot`"",
    '-Port',
    $ApiPort
) -join ' '

$caddyArgs = @(
    'run',
    '--config',
    "`"$runtimeCaddyFile`"",
    '--adapter',
    'caddyfile'
) -join ' '

$apiProcess = Start-Process -FilePath 'powershell.exe' -ArgumentList $apiArgs -WorkingDirectory $PSScriptRoot -WindowStyle Hidden -PassThru
$caddyProcess = Start-Process -FilePath $CaddyPath -ArgumentList $caddyArgs -WorkingDirectory $PSScriptRoot -WindowStyle Hidden -PassThru

[ordered]@{
    apiPid = $apiProcess.Id
    caddyPid = $caddyProcess.Id
    apiPort = $ApiPort
    webPort = $WebPort
    startedAt = (Get-Date).ToString('o')
} | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $pidFile -Encoding UTF8

Write-Host "Admin API: http://127.0.0.1:$ApiPort"
Write-Host "Admin UI:  http://127.0.0.1:$WebPort"
Write-Host "ShareRoot: $ShareRoot"
