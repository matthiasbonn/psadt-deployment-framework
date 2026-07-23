param([string]$PackageRoot, [string]$SupportFiles)
Copy-Item -LiteralPath (Join-Path $SupportFiles 'role-definition.json') -Destination 'C:\ProgramData\Baseline.IT\Role-OfficeClient-role-definition.json' -Force
