param([string]$PackageRoot, [string]$SupportFiles)
Remove-Item -LiteralPath 'C:\ProgramData\Baseline.IT\LogCollector' -Recurse -Force -ErrorAction SilentlyContinue
