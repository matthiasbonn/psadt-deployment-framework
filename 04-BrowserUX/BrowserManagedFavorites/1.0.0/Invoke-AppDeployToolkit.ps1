<#
.SYNOPSIS
PSAppDeployToolkit configuration package for BrowserManagedFavorites.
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
    AppName = 'BrowserManagedFavorites'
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
    $config = Get-Content -LiteralPath (Join-Path $adtSession.DirSupportFiles 'browser-favorites.json') -Raw | ConvertFrom-Json
    $managedFavorites = @(
        [ordered]@{ toplevel_name = $config.FavoritesBarName }
    )
    foreach ($favorite in $config.Favorites)
    {
        $managedFavorites += [ordered]@{ name = $favorite.name; url = $favorite.url }
    }
    $managedFavoritesJson = $managedFavorites | ConvertTo-Json -Depth 8 -Compress

    foreach ($policyPath in @('HKLM:\SOFTWARE\Policies\Microsoft\Edge', 'HKLM:\SOFTWARE\Policies\Google\Chrome'))
    {
        New-Item -Path $policyPath -Force | Out-Null
        New-ItemProperty -Path $policyPath -Name 'ManagedFavorites' -Value $managedFavoritesJson -PropertyType String -Force | Out-Null
        New-ItemProperty -Path $policyPath -Name 'FavoritesBarEnabled' -Value 1 -PropertyType DWord -Force | Out-Null
    }

    $firefoxPolicies = @{
        policies = @{
            Bookmarks = @(
                foreach ($favorite in $config.Favorites)
                {
                    @{ Title = $favorite.name; URL = $favorite.url; Placement = 'toolbar' }
                }
            )
        }
    }
    Set-FirefoxPolicyPatch -PolicyPatch $firefoxPolicies

    New-Item -Path 'HKLM:\SOFTWARE\Baseline.IT\BrowserManagedFavorites' -Force | Out-Null
    New-ItemProperty -Path 'HKLM:\SOFTWARE\Baseline.IT\BrowserManagedFavorites' -Name 'Version' -Value '1.0.0' -PropertyType String -Force | Out-Null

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
        Remove-ItemProperty -Path $policyPath -Name 'ManagedFavorites' -ErrorAction SilentlyContinue
        Remove-ItemProperty -Path $policyPath -Name 'FavoritesBarEnabled' -ErrorAction SilentlyContinue
    }
    Remove-Item -Path 'HKLM:\SOFTWARE\Baseline.IT\BrowserManagedFavorites' -Recurse -Force -ErrorAction SilentlyContinue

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
