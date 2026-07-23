param([string]$PackageRoot, [string]$SupportFiles)
Remove-Item -LiteralPath 'C:\ProgramData\Baseline.IT\EntraReadiness' -Recurse -Force -ErrorAction SilentlyContinue
