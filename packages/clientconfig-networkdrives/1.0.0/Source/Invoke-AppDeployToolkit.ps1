<#
.SYNOPSIS
PSAppDeployToolkit configuration package for ClientConfig-NetworkDrives.

.DESCRIPTION
Network drive mapping script and scheduled logon task.
#>

[CmdletBinding()]
param
(
    [Parameter(Mandatory = $false)]
    [ValidateSet('Install', 'Uninstall', 'Repair')]
    [System.String]$DeploymentType,

    [Parameter(Mandatory = $false)]
    [ValidateSet('Auto', 'Interactive', 'NonInteractive', 'Silent')]
    [System.String]$DeployMode,

    [Parameter(Mandatory = $false)]
    [System.Management.Automation.SwitchParameter]$SuppressRebootPassThru,

    [Parameter(Mandatory = $false)]
    [System.Management.Automation.SwitchParameter]$TerminalServerMode,

    [Parameter(Mandatory = $false)]
    [System.Management.Automation.SwitchParameter]$DisableLogging
)

$adtSession = @{
    AppVendor = 'Baseline.IT'
    AppName = 'ClientConfig-NetworkDrives'
    AppVersion = '1.0.0'
    AppArch = 'x64'
    AppLang = 'Multi'
    AppRevision = '01'
    AppSuccessExitCodes = @(0)
    AppRebootExitCodes = @(1641, 3010)
    AppProcessesToClose = @()
    AppScriptVersion = '1.0.0'
    AppScriptDate = '2026-07-22'
    AppScriptAuthor = 'Matthias Bonn'
    RequireAdmin = $true
    InstallName = ''
    InstallTitle = ''
    DeployAppScriptFriendlyName = $MyInvocation.MyCommand.Name
    DeployAppScriptParameters = $PSBoundParameters
    DeployAppScriptVersion = '4.1.8'
}

function Set-DetectionMarker
{
    param([string]$Name)

    $path = "HKLM:\SOFTWARE\Baseline.IT\$Name"
    New-Item -Path $path -Force | Out-Null
    New-ItemProperty -Path $path -Name 'Version' -Value '1.0.0' -PropertyType String -Force | Out-Null
    New-ItemProperty -Path $path -Name 'AppliedOn' -Value (Get-Date -Format s) -PropertyType String -Force | Out-Null
}

function Remove-DetectionMarker
{
    param([string]$Name)

    Remove-Item -Path "HKLM:\SOFTWARE\Baseline.IT\$Name" -Recurse -Force -ErrorAction SilentlyContinue
}

function Install-ADTDeployment
{
    [CmdletBinding()]
    param()

    $adtSession.InstallPhase = "Pre-$($adtSession.DeploymentType)"
    Show-ADTInstallationProgress

    $adtSession.InstallPhase = $adtSession.DeploymentType
    $basePath = 'C:\ProgramData\Baseline.IT\NetworkDrives'
    New-Item -ItemType Directory -Force -Path $basePath | Out-Null
    Copy-Item -LiteralPath (Join-Path $adtSession.DirSupportFiles 'network-drives.config.json') -Destination (Join-Path $basePath 'network-drives.config.json') -Force
    $scriptPath = Join-Path $basePath 'Map-NetworkDrives.ps1'
    $mapperLines = @(
        '$config = Get-Content -LiteralPath "$PSScriptRoot\network-drives.config.json" -Raw | ConvertFrom-Json',
        'foreach ($drive in $config.Drives)',
        '{',
        '    $name = $drive.Letter.TrimEnd('':'')',
        '    if (Get-PSDrive -Name $name -ErrorAction SilentlyContinue)',
        '    {',
        '        Remove-PSDrive -Name $name -Force -ErrorAction SilentlyContinue',
        '    }',
        '    New-PSDrive -Name $name -PSProvider FileSystem -Root $drive.Path -Persist -ErrorAction SilentlyContinue | Out-Null',
        '}'
    )
    $mapperLines | Set-Content -LiteralPath $scriptPath -Encoding UTF8
    $action = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument "-NoProfile -ExecutionPolicy Bypass -File `"$scriptPath`""
    $trigger = New-ScheduledTaskTrigger -AtLogOn
    Register-ScheduledTask -TaskName 'Baseline.IT Map Network Drives' -Action $action -Trigger $trigger -Description 'Maps configured network drives at user logon.' -Force | Out-Null

    Set-DetectionMarker -Name 'ClientConfig-NetworkDrives'
    $adtSession.InstallPhase = "Post-$($adtSession.DeploymentType)"
}

function Uninstall-ADTDeployment
{
    [CmdletBinding()]
    param()

    $adtSession.InstallPhase = "Pre-$($adtSession.DeploymentType)"
    Show-ADTInstallationProgress

    $adtSession.InstallPhase = $adtSession.DeploymentType
    Unregister-ScheduledTask -TaskName 'Baseline.IT Map Network Drives' -Confirm:$false -ErrorAction SilentlyContinue
    Remove-Item -LiteralPath 'C:\ProgramData\Baseline.IT\NetworkDrives' -Recurse -Force -ErrorAction SilentlyContinue

    Remove-DetectionMarker -Name 'ClientConfig-NetworkDrives'
    $adtSession.InstallPhase = "Post-$($adtSession.DeploymentType)"
}

function Repair-ADTDeployment
{
    [CmdletBinding()]
    param()

    Install-ADTDeployment
}

$ErrorActionPreference = [System.Management.Automation.ActionPreference]::Stop
$ProgressPreference = [System.Management.Automation.ActionPreference]::SilentlyContinue
Set-StrictMode -Version 1

try
{
    if (Test-Path -LiteralPath "$PSScriptRoot\PSAppDeployToolkit\PSAppDeployToolkit.psd1" -PathType Leaf)
    {
        Get-ChildItem -LiteralPath "$PSScriptRoot\PSAppDeployToolkit" -Recurse -File | Unblock-File -ErrorAction Ignore
        Import-Module -FullyQualifiedName @{ ModuleName = "$PSScriptRoot\PSAppDeployToolkit\PSAppDeployToolkit.psd1"; Guid = '8c3c366b-8606-4576-9f2d-4051144f7ca2'; ModuleVersion = '4.1.8' } -Force
    }
    else
    {
        Import-Module -FullyQualifiedName @{ ModuleName = 'PSAppDeployToolkit'; Guid = '8c3c366b-8606-4576-9f2d-4051144f7ca2'; ModuleVersion = '4.1.8' } -Force
    }
    $iadtParams = Get-ADTBoundParametersAndDefaultValues -Invocation $MyInvocation
    $adtSession = Remove-ADTHashtableNullOrEmptyValues -Hashtable $adtSession
    $adtSession = Open-ADTSession @adtSession @iadtParams -PassThru
}
catch
{
    $Host.UI.WriteErrorLine((Out-String -InputObject $_ -Width ([System.Int32]::MaxValue)))
    exit 60008
}

try
{
    Get-ChildItem -LiteralPath $PSScriptRoot -Directory | & {
        process
        {
            if ($_.Name -match 'PSAppDeployToolkit\..+$')
            {
                Get-ChildItem -LiteralPath $_.FullName -Recurse -File | Unblock-File -ErrorAction Ignore
                Import-Module -Name $_.FullName -Force
            }
        }
    }
    & "$($adtSession.DeploymentType)-ADTDeployment"
    Close-ADTSession
}
catch
{
    $mainErrorMessage = "An unhandled error within [$($MyInvocation.MyCommand.Name)] has occurred.`n$(Resolve-ADTErrorRecord -ErrorRecord $_)"
    Write-ADTLogEntry -Message $mainErrorMessage -Severity 3
    Close-ADTSession -ExitCode 60001
}
