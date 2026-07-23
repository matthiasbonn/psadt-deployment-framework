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

$toolPath = Join-Path -Path $PSScriptRoot -ChildPath '..\..\..\Framework\Tools\New-PackageManifest.ps1'
if (-not (Test-Path -LiteralPath $toolPath -PathType Leaf))
{
    throw "Repository-level manifest tool not found: $toolPath"
}

& $toolPath -PackagePath $PackagePath -ManifestFile $ManifestFile -IncludeBootstrapContent:$IncludeBootstrapContent
