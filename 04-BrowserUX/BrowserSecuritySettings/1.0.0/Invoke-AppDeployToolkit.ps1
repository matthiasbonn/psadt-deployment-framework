<#
.SYNOPSIS
PSAppDeployToolkit configuration package for BrowserSecuritySettings.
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
    AppName = 'BrowserSecuritySettings'
    AppVersion = '1.0.0'
    AppArch = 'x64'
    AppLang = 'Multi'
    AppRevision = '01'
    AppSuccessExitCodes = @(0)
    AppRebootExitCodes = @(1641, 3010)
    AppProcessesToClose = @('msedge', 'chrome', 'firefox')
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

function ConvertTo-PolicyHashtable
{
    param([object]$InputObject)

    if ($null -eq $InputObject) { return $null }
    if ($InputObject -is [System.Collections.IDictionary])
    {
        $hash = @{}
        foreach ($key in $InputObject.Keys)
        {
            $hash[$key] = ConvertTo-PolicyHashtable -InputObject $InputObject[$key]
        }
        return $hash
    }
    if ($InputObject -is [System.Collections.IEnumerable] -and $InputObject -isnot [string])
    {
        return @($InputObject | ForEach-Object { ConvertTo-PolicyHashtable -InputObject $_ })
    }
    if ($InputObject.PSObject.Properties.Count -gt 0 -and $InputObject.GetType().Name -eq 'PSCustomObject')
    {
        $hash = @{}
        foreach ($property in $InputObject.PSObject.Properties)
        {
            $hash[$property.Name] = ConvertTo-PolicyHashtable -InputObject $property.Value
        }
        return $hash
    }
    return $InputObject
}

function Set-FirefoxPolicyPatch
{
    param([hashtable]$PolicyPatch)

    foreach ($firefoxRoot in @("$env:ProgramFiles\Mozilla Firefox", "${env:ProgramFiles(x86)}\Mozilla Firefox"))
    {
        if ([string]::IsNullOrWhiteSpace($firefoxRoot)) { continue }
        $distribution = Join-Path $firefoxRoot 'distribution'
        New-Item -ItemType Directory -Force -Path $distribution | Out-Null
        $policyFile = Join-Path $distribution 'policies.json'

        $current = @{ policies = @{} }
        if (Test-Path -LiteralPath $policyFile -PathType Leaf)
        {
            try
            {
                $current = ConvertTo-PolicyHashtable -InputObject (Get-Content -LiteralPath $policyFile -Raw | ConvertFrom-Json)
            }
            catch
            {
                $current = @{ policies = @{} }
            }
        }
        if (-not $current.ContainsKey('policies') -or $null -eq $current.policies)
        {
            $current.policies = @{}
        }

        foreach ($key in $PolicyPatch.policies.Keys)
        {
            $current.policies[$key] = $PolicyPatch.policies[$key]
        }

        $current | ConvertTo-Json -Depth 12 | Set-Content -LiteralPath $policyFile -Encoding UTF8
    }
}

function Install-ADTDeployment
{
    [CmdletBinding()]
    param()

    $adtSession.InstallPhase = "Pre-$($adtSession.DeploymentType)"
    Show-ADTInstallationWelcome -CloseProcesses $adtSession.AppProcessesToClose -CloseProcessesCountdown 60
    Show-ADTInstallationProgress

    $adtSession.InstallPhase = $adtSession.DeploymentType
    $edgePath = 'HKLM:\SOFTWARE\Policies\Microsoft\Edge'
    New-Item -Path $edgePath -Force | Out-Null
    New-ItemProperty -Path $edgePath -Name 'HideFirstRunExperience' -Value 1 -PropertyType DWord -Force | Out-Null
    New-ItemProperty -Path $edgePath -Name 'SmartScreenEnabled' -Value 1 -PropertyType DWord -Force | Out-Null
    New-ItemProperty -Path $edgePath -Name 'PasswordManagerEnabled' -Value 0 -PropertyType DWord -Force | Out-Null
    New-ItemProperty -Path $edgePath -Name 'AutofillAddressEnabled' -Value 0 -PropertyType DWord -Force | Out-Null
    New-ItemProperty -Path $edgePath -Name 'AutofillCreditCardEnabled' -Value 0 -PropertyType DWord -Force | Out-Null

    $chromePath = 'HKLM:\SOFTWARE\Policies\Google\Chrome'
    New-Item -Path $chromePath -Force | Out-Null
    New-ItemProperty -Path $chromePath -Name 'PasswordManagerEnabled' -Value 0 -PropertyType DWord -Force | Out-Null
    New-ItemProperty -Path $chromePath -Name 'AutofillAddressEnabled' -Value 0 -PropertyType DWord -Force | Out-Null
    New-ItemProperty -Path $chromePath -Name 'AutofillCreditCardEnabled' -Value 0 -PropertyType DWord -Force | Out-Null
    New-ItemProperty -Path $chromePath -Name 'SafeBrowsingProtectionLevel' -Value 1 -PropertyType DWord -Force | Out-Null

    $firefoxPolicies = @{
        policies = @{
            DisableTelemetry = $true
            DisableFirefoxStudies = $true
            OfferToSaveLogins = $false
            PasswordManagerEnabled = $false
            DontCheckDefaultBrowser = $true
            DisablePocket = $true
        }
    }
    Set-FirefoxPolicyPatch -PolicyPatch $firefoxPolicies

    New-Item -Path 'HKLM:\SOFTWARE\Baseline.IT\BrowserSecuritySettings' -Force | Out-Null
    New-ItemProperty -Path 'HKLM:\SOFTWARE\Baseline.IT\BrowserSecuritySettings' -Name 'Version' -Value '1.0.0' -PropertyType String -Force | Out-Null

    $adtSession.InstallPhase = "Post-$($adtSession.DeploymentType)"
}

function Uninstall-ADTDeployment
{
    [CmdletBinding()]
    param()

    $adtSession.InstallPhase = "Pre-$($adtSession.DeploymentType)"
    Show-ADTInstallationProgress

    $adtSession.InstallPhase = $adtSession.DeploymentType
    foreach ($policyPath in @('HKLM:\SOFTWARE\Policies\Microsoft\Edge', 'HKLM:\SOFTWARE\Policies\Google\Chrome'))
    {
        foreach ($name in @('HideFirstRunExperience', 'SmartScreenEnabled', 'PasswordManagerEnabled', 'AutofillAddressEnabled', 'AutofillCreditCardEnabled', 'SafeBrowsingProtectionLevel'))
        {
            Remove-ItemProperty -Path $policyPath -Name $name -ErrorAction SilentlyContinue
        }
    }
    Remove-Item -Path 'HKLM:\SOFTWARE\Baseline.IT\BrowserSecuritySettings' -Recurse -Force -ErrorAction SilentlyContinue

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
