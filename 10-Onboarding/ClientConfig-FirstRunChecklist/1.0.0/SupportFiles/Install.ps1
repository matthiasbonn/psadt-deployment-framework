param([string]$PackageRoot, [string]$SupportFiles)
$config = Get-Content -LiteralPath (Join-Path $SupportFiles 'first-run-checklist.config.json') -Raw | ConvertFrom-Json
New-Item -ItemType Directory -Force -Path (Split-Path -Parent $config.OutputPath) | Out-Null
$items = ($config.Items | ForEach-Object { "<li><label><input type='checkbox'> $($_)</label></li>" }) -join "`r`n"
$html = "<!doctype html><html><head><meta charset='utf-8'><title>$($config.Title)</title><style>body{font-family:Segoe UI,Arial,sans-serif;margin:40px;max-width:920px}li{margin:12px 0;font-size:16px}</style></head><body><h1>$($config.Title)</h1><ul>$items</ul></body></html>"
$html | Set-Content -LiteralPath $config.OutputPath -Encoding UTF8
if ($config.CreatePublicDesktopShortcut)
{
    $shortcut = Join-Path $env:Public 'Desktop\Client First Run Checklist.lnk'
    $shell = New-Object -ComObject WScript.Shell
    $link = $shell.CreateShortcut($shortcut)
    $link.TargetPath = $config.OutputPath
    $link.Save()
}
