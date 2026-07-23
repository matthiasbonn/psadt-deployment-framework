param([string]$PackageRoot, [string]$SupportFiles)
Remove-Item -LiteralPath 'C:\ProgramData\Baseline.IT\RepairToolkit' -Recurse -Force -ErrorAction SilentlyContinue
