param([string]$PackageRoot, [string]$SupportFiles)
$config = Get-Content -LiteralPath (Join-Path $SupportFiles 'lockscreen.config.json') -Raw | ConvertFrom-Json
$source = Join-Path $SupportFiles $config.SourceFile
if (-not (Test-Path -LiteralPath $source -PathType Leaf))
{
    throw "Lock screen source not found: $source. Add $($config.SourceFile) to SupportFiles."
}
New-Item -ItemType Directory -Force -Path (Split-Path -Parent $config.TargetPath) | Out-Null
Copy-Item -LiteralPath $source -Destination $config.TargetPath -Force
if ($config.EnforceLockScreenImage)
{
    $personalizationPath = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\Personalization'
    New-Item -Path $personalizationPath -Force | Out-Null
    New-ItemProperty -Path $personalizationPath -Name 'LockScreenImage' -Value $config.TargetPath -PropertyType String -Force | Out-Null
}
if ($config.DisableConsumerSpotlight)
{
    $cloudContentPath = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\CloudContent'
    New-Item -Path $cloudContentPath -Force | Out-Null
    New-ItemProperty -Path $cloudContentPath -Name 'DisableWindowsSpotlightFeatures' -Value 1 -PropertyType DWord -Force | Out-Null
    New-ItemProperty -Path $cloudContentPath -Name 'DisableWindowsConsumerFeatures' -Value 1 -PropertyType DWord -Force | Out-Null
}
