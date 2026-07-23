param([string]$PackageRoot, [string]$SupportFiles)
Remove-Item -LiteralPath 'C:\ProgramData\Baseline.IT\OffboardingPrep' -Recurse -Force -ErrorAction SilentlyContinue
