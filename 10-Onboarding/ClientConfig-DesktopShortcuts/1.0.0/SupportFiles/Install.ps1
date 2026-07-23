param([string]$PackageRoot, [string]$SupportFiles)
$config = Get-Content -LiteralPath (Join-Path $SupportFiles 'desktop-shortcuts.config.json') -Raw | ConvertFrom-Json
New-Item -ItemType Directory -Force -Path $config.ShortcutFolder | Out-Null
$shell = New-Object -ComObject WScript.Shell
foreach ($shortcutConfig in $config.Shortcuts)
{
    $shortcutPath = Join-Path $config.ShortcutFolder "$($shortcutConfig.Name).lnk"
    $shortcut = $shell.CreateShortcut($shortcutPath)
    $shortcut.TargetPath = $shortcutConfig.Target
    $shortcut.Save()
}
