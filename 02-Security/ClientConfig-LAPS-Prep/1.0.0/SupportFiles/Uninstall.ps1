param([string]$PackageRoot, [string]$SupportFiles)
Remove-Item -LiteralPath 'C:\ProgramData\Baseline.IT\LAPS-Prep' -Recurse -Force -ErrorAction SilentlyContinue
