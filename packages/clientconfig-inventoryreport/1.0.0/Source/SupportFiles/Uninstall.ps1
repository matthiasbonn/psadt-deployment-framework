param([string]$PackageRoot, [string]$SupportFiles)
Remove-Item -LiteralPath 'C:\ProgramData\Baseline.IT\Inventory' -Recurse -Force -ErrorAction SilentlyContinue
