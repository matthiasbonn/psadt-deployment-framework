param([string]$PackageRoot, [string]$SupportFiles)
$config = Get-Content -LiteralPath (Join-Path $SupportFiles 'asset-tag.config.json') -Raw | ConvertFrom-Json
New-Item -Path $config.RegistryPath -Force | Out-Null
foreach ($name in @('AssetTag','Site','Role','Owner'))
{
    New-ItemProperty -Path $config.RegistryPath -Name $name -Value $config.$name -PropertyType String -Force | Out-Null
}
New-ItemProperty -Path $config.RegistryPath -Name 'UpdatedOn' -Value (Get-Date -Format s) -PropertyType String -Force | Out-Null
