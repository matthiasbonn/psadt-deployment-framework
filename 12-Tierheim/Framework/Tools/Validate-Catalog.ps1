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

$toolPath = Join-Path -Path $PSScriptRoot -ChildPath '..\..\..\Framework\Tools\Validate-Catalog.ps1'
if (-not (Test-Path -LiteralPath $toolPath -PathType Leaf))
{
    throw "Repository-level catalog validator not found: $toolPath"
}

& $toolPath -ShareRoot $ShareRoot -CatalogPath $CatalogPath
