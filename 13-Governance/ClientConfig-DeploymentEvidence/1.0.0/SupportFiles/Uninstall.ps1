param([string]$PackageRoot, [string]$SupportFiles)
Remove-Item -LiteralPath 'C:\ProgramData\Baseline.IT\DeploymentEvidence' -Recurse -Force -ErrorAction SilentlyContinue
