param([string]$PackageRoot, [string]$SupportFiles)
$out = "C:\ProgramData\Baseline.IT\PolicyBackup\$(Get-Date -Format yyyyMMdd-HHmmss)"
New-Item -ItemType Directory -Force -Path $out | Out-Null
gpresult.exe /h (Join-Path $out 'gpresult.html') /f | Out-Null
auditpol.exe /get /category:* | Set-Content -LiteralPath (Join-Path $out 'auditpol.txt') -Encoding UTF8
reg.exe export HKLM\SOFTWARE\Policies (Join-Path $out 'HKLM-SOFTWARE-Policies.reg') /y | Out-Null
reg.exe export HKLM\SOFTWARE\Baseline.IT (Join-Path $out 'HKLM-SOFTWARE-BaselineIT.reg') /y | Out-Null
