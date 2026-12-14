param([string]$PackageRoot, [string]$SupportFiles)
$config = Get-Content -LiteralPath (Join-Path $SupportFiles 'support-info.config.json') -Raw | ConvertFrom-Json
$oemPath = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\OEMInformation'
New-Item -Path $oemPath -Force | Out-Null
foreach ($name in @('Manufacturer','Model','SupportHours','SupportPhone','SupportUrl'))
{
    New-ItemProperty -Path $oemPath -Name $name -Value $config.$name -PropertyType String -Force | Out-Null
}
if ($config.CreateDesktopShortcut)
{
    $shell = New-Object -ComObject WScript.Shell
    $shortcut = $shell.CreateShortcut((Join-Path $env:Public 'Desktop\Support.lnk'))
    $shortcut.TargetPath = $config.SupportUrl
    $shortcut.Save()
}
