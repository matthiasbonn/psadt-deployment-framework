param([string]$PackageRoot, [string]$SupportFiles)
Copy-Item -LiteralPath (Join-Path $SupportFiles 'role-definition.json') -Destination 'C:\ProgramData\Baseline.IT\Role-SharedKiosk-role-definition.json' -Force
