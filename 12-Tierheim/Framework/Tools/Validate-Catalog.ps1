[CmdletBinding()]
param
(
    [Parameter(Mandatory = $false)]
    [string]$ShareRoot = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..\..')).Path,

    [Parameter(Mandatory = $false)]
    [string]$CatalogPath = (Join-Path $ShareRoot 'Framework\Config\catalog.json')
)

Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Stop'

function Read-JsonFile
{
    param([Parameter(Mandatory = $true)][string]$Path)

    if (-not (Test-Path -LiteralPath $Path -PathType Leaf))
    {
        throw "JSON file not found: $Path"
    }

    Get-Content -LiteralPath $Path -Raw | ConvertFrom-Json
}

function Get-PropertyValue
{
    param(
        [Parameter(Mandatory = $true)]$Object,
        [Parameter(Mandatory = $true)][string]$Name,
        $Default = $null
    )

    if ($null -ne $Object -and $Object.PSObject.Properties.Name -contains $Name)
    {
        return $Object.$Name
    }

    return $Default
}

function Get-EffectivePackageValue
{
    param(
        [Parameter(Mandatory = $true)]$Catalog,
        [Parameter(Mandatory = $true)]$Package,
        [Parameter(Mandatory = $true)][string]$Name,
        $Default = $null
    )

    $packageValue = Get-PropertyValue -Object $Package -Name $Name -Default $null
    if ($null -ne $packageValue)
    {
        return $packageValue
    }

    $defaultValue = Get-PropertyValue -Object $Catalog.defaults -Name $Name -Default $null
    if ($null -ne $defaultValue)
    {
        return $defaultValue
    }

    return $Default
}

function Add-Issue
{
    param(
        [Parameter(Mandatory = $true)][string]$Level,
        [Parameter(Mandatory = $true)][string]$Message
    )

    $script:Issues += [pscustomobject]@{
        Level = $Level
        Message = $Message
    }
}

$script:Issues = @()
$catalog = Read-JsonFile -Path $CatalogPath
$useBootstrapDefault = [bool](Get-PropertyValue -Object $catalog.defaults -Name 'useBootstrap' -Default $false)
$bootstrapPathDefault = [string](Get-PropertyValue -Object $catalog.defaults -Name 'bootstrapPath' -Default 'Framework\Bootstrap\PackageScaffold')

if ($useBootstrapDefault)
{
    $bootstrapPath = Join-Path -Path $ShareRoot -ChildPath $bootstrapPathDefault
    if (-not (Test-Path -LiteralPath $bootstrapPath -PathType Container))
    {
        Add-Issue -Level 'ERROR' -Message "Bootstrap scaffold path is missing: $bootstrapPath"
    }
    else
    {
        foreach ($requiredBootstrapItem in @('Invoke-AppDeployToolkit.exe', 'Assets', 'Config', 'Strings', 'PSAppDeployToolkit', 'PSAppDeployToolkit.Extensions'))
        {
            $requiredBootstrapPath = Join-Path -Path $bootstrapPath -ChildPath $requiredBootstrapItem
            if (-not (Test-Path -LiteralPath $requiredBootstrapPath))
            {
                Add-Issue -Level 'ERROR' -Message "Bootstrap scaffold is missing $requiredBootstrapItem."
            }
        }
    }
}

if (-not (Get-PropertyValue -Object $catalog -Name 'schemaVersion' -Default $null))
{
    Add-Issue -Level 'ERROR' -Message 'schemaVersion is missing.'
}

if (-not (Get-PropertyValue -Object $catalog -Name 'defaults' -Default $null))
{
    Add-Issue -Level 'ERROR' -Message 'defaults is missing.'
}

if (-not (Get-PropertyValue -Object $catalog -Name 'packages' -Default $null))
{
    Add-Issue -Level 'ERROR' -Message 'packages is missing.'
}

$ids = @{}
foreach ($package in @($catalog.packages))
{
    $id = [string](Get-PropertyValue -Object $package -Name 'id' -Default '')
    if ([string]::IsNullOrWhiteSpace($id))
    {
        Add-Issue -Level 'ERROR' -Message 'A package has no id.'
        continue
    }

    if ($ids.ContainsKey($id))
    {
        Add-Issue -Level 'ERROR' -Message "Duplicate package id: $id"
    }
    else
    {
        $ids[$id] = $true
    }

    $folder = [string](Get-PropertyValue -Object $package -Name 'folder' -Default $id)
    $rings = Get-PropertyValue -Object $package -Name 'rings' -Default $null
    if ($null -eq $rings)
    {
        Add-Issue -Level 'ERROR' -Message "$id has no rings."
        continue
    }

    foreach ($ringName in $rings.PSObject.Properties.Name)
    {
        $version = [string]$rings.$ringName
        if ([string]::IsNullOrWhiteSpace($version))
        {
            Add-Issue -Level 'ERROR' -Message "$id has an empty version for ring $ringName."
            continue
        }

        $packagePath = Join-Path -Path $ShareRoot -ChildPath (Join-Path -Path $folder -ChildPath $version)
        if (-not (Test-Path -LiteralPath $packagePath -PathType Container))
        {
            Add-Issue -Level 'ERROR' -Message "$id $version for ring $ringName points to missing path: $packagePath"
            continue
        }

        $useBootstrap = [bool](Get-EffectivePackageValue -Catalog $catalog -Package $package -Name 'useBootstrap' -Default $false)
        $copyToLocalCache = [bool](Get-EffectivePackageValue -Catalog $catalog -Package $package -Name 'copyToLocalCache' -Default $true)
        if ($useBootstrap -and -not $copyToLocalCache)
        {
            Add-Issue -Level 'ERROR' -Message "$id uses bootstrap but copyToLocalCache is disabled."
        }

        $requiredFiles = @('Invoke-AppDeployToolkit.ps1', 'detection.ps1', 'package-manifest.json')
        if (-not $useBootstrap)
        {
            $requiredFiles += 'Invoke-AppDeployToolkit.exe'
        }

        foreach ($requiredFile in $requiredFiles)
        {
            $requiredPath = Join-Path -Path $packagePath -ChildPath $requiredFile
            if (-not (Test-Path -LiteralPath $requiredPath -PathType Leaf))
            {
                Add-Issue -Level 'ERROR' -Message "$id $version is missing $requiredFile."
            }
        }
    }

    $targets = Get-PropertyValue -Object $package -Name 'targets' -Default $null
    if ($null -eq $targets)
    {
        Add-Issue -Level 'WARN' -Message "$id has no targets."
    }

    foreach ($dependencyId in @(Get-PropertyValue -Object $package -Name 'dependsOn' -Default @()))
    {
        if (-not ($catalog.packages | Where-Object { [string]$_.id -eq [string]$dependencyId }))
        {
            Add-Issue -Level 'ERROR' -Message "$id depends on unknown package $dependencyId."
        }
    }

    foreach ($superseded in @(Get-PropertyValue -Object $package -Name 'supersedes' -Default @()))
    {
        $supersededId = [string](Get-PropertyValue -Object $superseded -Name 'id' -Default '')
        if (-not [string]::IsNullOrWhiteSpace($supersededId) -and -not ($catalog.packages | Where-Object { [string]$_.id -eq $supersededId }))
        {
            Add-Issue -Level 'ERROR' -Message "$id supersedes unknown package $supersededId."
        }
    }
}

if ($script:Issues.Count -eq 0)
{
    Write-Host 'Catalog validation OK.'
    exit 0
}

$script:Issues | Format-Table -AutoSize
if (($script:Issues | Where-Object Level -eq 'ERROR').Count -gt 0)
{
    exit 1
}

exit 0
