<#
.SYNOPSIS
PSAppDeployToolkit configuration package for ClientConfig-Printers.

.DESCRIPTION
Printer deployment package for TCP/IP printers.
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
    AppName = 'ClientConfig-Printers'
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
    DeployAppScriptVersion = '4.1.7'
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
    $config = Get-Content -LiteralPath (Join-Path $adtSession.DirSupportFiles 'printers.config.json') -Raw | ConvertFrom-Json
    foreach ($printer in $config.Printers)
    {
        if (-not (Get-PrinterPort -Name $printer.PortName -ErrorAction SilentlyContinue))
        {
            Add-PrinterPort -Name $printer.PortName -PrinterHostAddress $printer.PrinterHostAddress
        }
        if (-not (Get-Printer -Name $printer.Name -ErrorAction SilentlyContinue))
        {
            Add-Printer -Name $printer.Name -DriverName $printer.DriverName -PortName $printer.PortName
        }
        if ($printer.SetAsDefault)
        {
            $wsh = New-Object -ComObject WScript.Network
            $wsh.SetDefaultPrinter($printer.Name)
        }
    }

    Set-DetectionMarker -Name 'ClientConfig-Printers'
    $adtSession.InstallPhase = "Post-$($adtSession.DeploymentType)"
}

function Uninstall-ADTDeployment
{
    [CmdletBinding()]
    param()

    $adtSession.InstallPhase = "Pre-$($adtSession.DeploymentType)"
    Show-ADTInstallationProgress

    $adtSession.InstallPhase = $adtSession.DeploymentType
    $configPath = Join-Path $adtSession.DirSupportFiles 'printers.config.json'
    if (Test-Path -LiteralPath $configPath)
    {
        $config = Get-Content -LiteralPath $configPath -Raw | ConvertFrom-Json
        foreach ($printer in $config.Printers)
        {
            Remove-Printer -Name $printer.Name -ErrorAction SilentlyContinue
        }
    }

    Remove-DetectionMarker -Name 'ClientConfig-Printers'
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
        Import-Module -FullyQualifiedName @{ ModuleName = "$PSScriptRoot\PSAppDeployToolkit\PSAppDeployToolkit.psd1"; Guid = '8c3c366b-8606-4576-9f2d-4051144f7ca2'; ModuleVersion = '4.1.7' } -Force
    }
    else
    {
        Import-Module -FullyQualifiedName @{ ModuleName = 'PSAppDeployToolkit'; Guid = '8c3c366b-8606-4576-9f2d-4051144f7ca2'; ModuleVersion = '4.1.7' } -Force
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
