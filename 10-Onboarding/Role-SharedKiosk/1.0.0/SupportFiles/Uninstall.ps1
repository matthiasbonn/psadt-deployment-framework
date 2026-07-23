param([string]$PackageRoot, [string]$SupportFiles)
Remove-Item -LiteralPath 'C:\ProgramData\Baseline.IT\Role-SharedKiosk-role-definition.json' -Force -ErrorAction SilentlyContinue
