[CmdletBinding()]
param
(
    [Parameter(Mandatory = $true)]
    [string]$ShareRoot,

    [Parameter(Mandatory = $false)]
    [string]$Ring = 'pilot',

    [Parameter(Mandatory = $false)]
    [string[]]$DeploymentGroups = @('tierheim-standard'),

    [Parameter(Mandatory = $false)]
    [string[]]$Features = @(),

    [Parameter(Mandatory = $false)]
    [string[]]$BlockedPackages = @(),

    [Parameter(Mandatory = $false)]
    [string]$LocalRoot = "$env:ProgramData\TierheimDeployment",

    [Parameter(Mandatory = $false)]
    [string]$TaskName = 'Tierheim PSADT Deployment Agent'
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

$agentSource = Join-Path -Path $ShareRoot -ChildPath 'Framework\Agent\Invoke-TierheimDeploymentAgent.ps1'
if (-not (Test-Path -LiteralPath $agentSource -PathType Leaf))
{
    throw "Agent source not found: $agentSource"
}

New-Directory -Path $LocalRoot
New-Directory -Path (Join-Path $LocalRoot 'Logs')
New-Directory -Path (Join-Path $LocalRoot 'Cache')
New-Directory -Path (Join-Path $LocalRoot 'State')

$agentTarget = Join-Path -Path $LocalRoot -ChildPath 'Invoke-TierheimDeploymentAgent.ps1'
Copy-Item -LiteralPath $agentSource -Destination $agentTarget -Force

$clientConfig = [ordered]@{
    clientId = $env:COMPUTERNAME
    ring = $Ring
    deploymentGroups = $DeploymentGroups
    features = $Features
    maintenanceWindows = @(
        [ordered]@{
            days = @('Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday')
            start = '20:00'
            end = '06:00'
        },
        [ordered]@{
            days = @('Saturday', 'Sunday')
            start = '00:00'
            end = '23:59'
        }
    )
    blockedPackages = $BlockedPackages
    packagePins = [ordered]@{}
    rebootPolicy = [ordered]@{
        allowAutomaticReboot = $false
        onlyInMaintenanceWindow = $true
        delaySeconds = 300
    }
    shareRoot = $ShareRoot
    localRoot = $LocalRoot
    writeShareState = $true
}

$clientConfigPath = Join-Path -Path $LocalRoot -ChildPath 'client.json'
$clientConfig | ConvertTo-Json -Depth 10 | Set-Content -LiteralPath $clientConfigPath -Encoding UTF8

$actionArguments = @(
    '-NoProfile',
    '-ExecutionPolicy',
    'Bypass',
    '-File',
    "`"$agentTarget`"",
    '-ShareRoot',
    "`"$ShareRoot`"",
    '-ClientConfigPath',
    "`"$clientConfigPath`""
) -join ' '

$action = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument $actionArguments
$trigger = New-ScheduledTaskTrigger -Once -At (Get-Date).Date.AddMinutes(10) -RepetitionInterval (New-TimeSpan -Hours 4)
$principal = New-ScheduledTaskPrincipal -UserId 'SYSTEM' -RunLevel Highest
$settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -StartWhenAvailable

Register-ScheduledTask -TaskName $TaskName -Action $action -Trigger $trigger -Principal $principal -Settings $settings -Force | Out-Null

Write-Host "Installed $TaskName."
Write-Host "Client config: $clientConfigPath"
Write-Host "Agent script:  $agentTarget"
