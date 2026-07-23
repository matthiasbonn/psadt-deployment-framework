param([string]$PackageRoot, [string]$SupportFiles)
$config = Get-Content -LiteralPath (Join-Path $SupportFiles 'asset-tag.config.json') -Raw | ConvertFrom-Json
Remove-Item -Path $config.RegistryPath -Recurse -Force -ErrorAction SilentlyContinue
