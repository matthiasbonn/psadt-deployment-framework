param([string]$PackageRoot, [string]$SupportFiles)
$config = Get-Content -LiteralPath (Join-Path $SupportFiles 'desktop-shortcuts.config.json') -Raw | ConvertFrom-Json
foreach ($shortcutConfig in $config.Shortcuts)
{
    Remove-Item -LiteralPath (Join-Path $config.ShortcutFolder "$($shortcutConfig.Name).lnk") -Force -ErrorAction SilentlyContinue
}
