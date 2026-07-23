[CmdletBinding()]
param
(
    [Parameter(Mandatory = $false)]
    [string]$RepositoryRoot = ''
)

Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Stop'

if ([string]::IsNullOrWhiteSpace($RepositoryRoot))
{
    if (-not [string]::IsNullOrWhiteSpace($PSScriptRoot))
    {
        $RepositoryRoot = Join-Path -Path $PSScriptRoot -ChildPath '..\..'
    }
    else
    {
        $RepositoryRoot = (Get-Location).Path
    }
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

function Get-RelativePath
{
    param(
        [Parameter(Mandatory = $true)][string]$BasePath,
        [Parameter(Mandatory = $true)][string]$Path
    )

    $resolvedBase = (Resolve-Path -LiteralPath $BasePath).Path.TrimEnd('\', '/')
    $resolvedPath = (Resolve-Path -LiteralPath $Path).Path
    $resolvedPath.Substring($resolvedBase.Length).TrimStart('\', '/')
}

function Test-ManifestHasBootstrapContent
{
    param([Parameter(Mandatory = $true)][string]$ManifestPath)

    $manifest = Get-Content -LiteralPath $ManifestPath -Raw | ConvertFrom-Json
    foreach ($file in @($manifest.files))
    {
        $relativePath = [string]$file.path
        if ($relativePath -match '^(Assets|Config|Strings|PSAppDeployToolkit|PSAppDeployToolkit\.Extensions)(/|$)|^Invoke-AppDeployToolkit\.exe$')
        {
            return $true
        }
    }

    return $false
}

$script:Issues = @()
$resolvedRepositoryRoot = (Resolve-Path -LiteralPath $RepositoryRoot).Path
$bootstrapRoot = Join-Path -Path $resolvedRepositoryRoot -ChildPath 'Framework\Bootstrap\PackageScaffold'

if (-not (Test-Path -LiteralPath $bootstrapRoot -PathType Container))
{
    Add-Issue -Level 'ERROR' -Message "Central bootstrap scaffold is missing: $bootstrapRoot"
}
else
{
    foreach ($requiredBootstrapItem in @('bootstrap.json', 'Invoke-AppDeployToolkit.exe', 'Assets', 'Config', 'Strings', 'PSAppDeployToolkit', 'PSAppDeployToolkit.Extensions'))
    {
        if (-not (Test-Path -LiteralPath (Join-Path -Path $bootstrapRoot -ChildPath $requiredBootstrapItem)))
        {
            Add-Issue -Level 'ERROR' -Message "Central bootstrap scaffold is missing $requiredBootstrapItem."
        }
    }
}

$packageScriptFiles = Get-ChildItem -LiteralPath $resolvedRepositoryRoot -Recurse -Filter 'Invoke-AppDeployToolkit.ps1' -File -Force |
    Where-Object { $_.FullName -notmatch '\\PSAppDeployToolkit\\' -and $_.FullName -notmatch '\\Framework\\' }

$packageVersionDirs = @($packageScriptFiles | ForEach-Object { $_.Directory.FullName } | Sort-Object -Unique)
foreach ($packagePath in $packageVersionDirs)
{
    $relativePackagePath = Get-RelativePath -BasePath $resolvedRepositoryRoot -Path $packagePath

    foreach ($requiredPackageFile in @('Invoke-AppDeployToolkit.ps1', 'detection.ps1', 'package-manifest.json'))
    {
        $requiredPath = Join-Path -Path $packagePath -ChildPath $requiredPackageFile
        if (-not (Test-Path -LiteralPath $requiredPath -PathType Leaf))
        {
            Add-Issue -Level 'ERROR' -Message "$relativePackagePath is missing $requiredPackageFile."
        }
    }

    foreach ($bootstrapItem in @('Assets', 'Config', 'Strings', 'PSAppDeployToolkit', 'PSAppDeployToolkit.Extensions', 'Invoke-AppDeployToolkit.exe'))
    {
        if (Test-Path -LiteralPath (Join-Path -Path $packagePath -ChildPath $bootstrapItem))
        {
            Add-Issue -Level 'ERROR' -Message "$relativePackagePath contains per-package bootstrap item $bootstrapItem."
        }
    }

    $manifestPath = Join-Path -Path $packagePath -ChildPath 'package-manifest.json'
    if ((Test-Path -LiteralPath $manifestPath -PathType Leaf) -and (Test-ManifestHasBootstrapContent -ManifestPath $manifestPath))
    {
        Add-Issue -Level 'ERROR' -Message "$relativePackagePath manifest contains bootstrap content."
    }
}

$trackedInstallerFiles = @(
    & git -C $resolvedRepositoryRoot ls-files -- `
        '*.exe' '*.msi' '*.msp' '*.msu' '*.appx' '*.appxbundle' '*.msix' '*.msixbundle' '*.cab' '*.iso' '*.zip' '*.7z' '*.rar'
) | Where-Object {
    $_ -match '(^|/)Files/' -or $_ -match '^.+/Invoke-AppDeployToolkit\.exe$'
} | Where-Object {
    $_ -notmatch '^Framework/Bootstrap/PackageScaffold/'
} | Where-Object {
    Test-Path -LiteralPath (Join-Path -Path $resolvedRepositoryRoot -ChildPath $_)
}

foreach ($trackedInstallerFile in $trackedInstallerFiles)
{
    Add-Issue -Level 'ERROR' -Message "Installer/runtime binary is tracked outside the central bootstrap scaffold: $trackedInstallerFile"
}

if ($script:Issues.Count -eq 0)
{
    Write-Host "Package repository validation OK. Packages checked: $($packageVersionDirs.Count)."
    exit 0
}

$script:Issues | Format-Table -AutoSize
if (($script:Issues | Where-Object Level -eq 'ERROR').Count -gt 0)
{
    exit 1
}

exit 0
