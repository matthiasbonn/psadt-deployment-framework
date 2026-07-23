[CmdletBinding()]
param
(
    [Parameter(Mandatory = $true)]
    [string]$PackagePath,

    [Parameter(Mandatory = $false)]
    [string]$ManifestFile = 'package-manifest.json'
)

Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Stop'

if (-not (Test-Path -LiteralPath $PackagePath -PathType Container))
{
    throw "Package path not found: $PackagePath"
}

$resolvedPackagePath = (Resolve-Path -LiteralPath $PackagePath).Path
$manifestPath = Join-Path -Path $resolvedPackagePath -ChildPath $ManifestFile

$files = Get-ChildItem -LiteralPath $resolvedPackagePath -Recurse -File -Force |
    Where-Object { $_.FullName -ne $manifestPath } |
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
    files = @($files)
}

$manifest | ConvertTo-Json -Depth 20 | Set-Content -LiteralPath $manifestPath -Encoding UTF8
Write-Host "Wrote manifest: $manifestPath"
