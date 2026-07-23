param([string]$PackageRoot, [string]$SupportFiles)
$config = Get-Content -LiteralPath (Join-Path $SupportFiles 'desktop-wallpaper.config.json') -Raw | ConvertFrom-Json
$source = Join-Path $SupportFiles $config.SourceFile
if (-not (Test-Path -LiteralPath $source -PathType Leaf))
{
    throw "Wallpaper source not found: $source. Add $($config.SourceFile) to SupportFiles."
}
New-Item -ItemType Directory -Force -Path (Split-Path -Parent $config.TargetPath) | Out-Null
Copy-Item -LiteralPath $source -Destination $config.TargetPath -Force
if ($config.EnforcePolicy)
{
    $policyPath = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System'
    New-Item -Path $policyPath -Force | Out-Null
    New-ItemProperty -Path $policyPath -Name 'Wallpaper' -Value $config.TargetPath -PropertyType String -Force | Out-Null
    New-ItemProperty -Path $policyPath -Name 'WallpaperStyle' -Value $config.WallpaperStyle -PropertyType String -Force | Out-Null
}
if ($config.RefreshExplorer)
{
    rundll32.exe user32.dll,UpdatePerUserSystemParameters | Out-Null
}
