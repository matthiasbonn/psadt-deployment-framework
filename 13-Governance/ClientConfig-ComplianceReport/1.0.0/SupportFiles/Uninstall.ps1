param([string]$PackageRoot, [string]$SupportFiles)
Remove-Item -LiteralPath 'C:\ProgramData\Baseline.IT\ComplianceReport' -Recurse -Force -ErrorAction SilentlyContinue
