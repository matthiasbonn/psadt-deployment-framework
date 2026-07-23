param([string]$PackageRoot, [string]$SupportFiles)
Remove-Item -LiteralPath 'C:\ProgramData\Baseline.IT\FirstRun' -Recurse -Force -ErrorAction SilentlyContinue
Remove-Item -LiteralPath "$env:Public\Desktop\Client First Run Checklist.lnk" -Force -ErrorAction SilentlyContinue
