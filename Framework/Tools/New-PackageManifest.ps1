[CmdletBinding()]
param
(
    [Parameter(Mandatory = $true)]
    [string]$PackagePath,

    [Parameter(Mandatory = $false)]
    [string]$ManifestFile = 'package-manifest.json',

    [Parameter(Mandatory = $false)]
    [switch]$IncludeBootstrapContent
)

Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Stop'

if (-not (Test-Path -LiteralPath $PackagePath -PathType Container))
{
    throw "Package path not found: $PackagePath"
}

$resolvedPackagePath = (Resolve-Path -LiteralPath $PackagePath).Path
$manifestPath = Join-Path -Path $resolvedPackagePath -ChildPath $ManifestFile
$bootstrapRelativeRoots = @(
    'Assets',
    'Config',
    'Strings',
    'PSAppDeployToolkit',
    'PSAppDeployToolkit.Extensions'
)

$files = Get-ChildItem -LiteralPath $resolvedPackagePath -Recurse -File -Force |
    Where-Object {
        if ($_.FullName -eq $manifestPath)
        {
            return $false
        }

        if ($IncludeBootstrapContent)
        {
            return $true
        }

        $relativePath = $_.FullName.Substring($resolvedPackagePath.Length).TrimStart('\', '/')
        if ($relativePath -eq 'Invoke-AppDeployToolkit.exe')
        {
            return $false
        }

        foreach ($root in $bootstrapRelativeRoots)
        {
            if ($relativePath -eq $root -or $relativePath.StartsWith("$root\", [System.StringComparison]::OrdinalIgnoreCase) -or $relativePath.StartsWith("$root/", [System.StringComparison]::OrdinalIgnoreCase))
            {
                return $false
            }
        }

        return $true
    } |
    Sort-Object FullName |
    ForEach-Object {
        $relativePath = $_.FullName.Substring($resolvedPackagePath.Length).TrimStart('\', '/')
        [ordered]@{
            path = ($relativePath -replace '\\', '/')
            length = $_.Length
            sha256 = (Get-FileHash -LiteralPath $_.FullName -Algorithm SHA256).Hash.ToLowerInvariant()
        }
    }

$folder = Split-Path -Leaf (Split-Path -Parent $resolvedPackagePath)
$version = Split-Path -Leaf $resolvedPackagePath

$manifest = [ordered]@{
    schemaVersion = 1
    packageId = $folder
    version = $version
    generatedAt = (Get-Date).ToString('o')
    excludesBootstrapContent = (-not [bool]$IncludeBootstrapContent)
    files = @($files)
}

$manifest | ConvertTo-Json -Depth 20 | Set-Content -LiteralPath $manifestPath -Encoding UTF8
Write-Host "Wrote manifest: $manifestPath"
