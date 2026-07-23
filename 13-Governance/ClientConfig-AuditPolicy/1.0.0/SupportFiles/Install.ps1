param([string]$PackageRoot, [string]$SupportFiles)
$config = Get-Content -LiteralPath (Join-Path $SupportFiles 'audit-policy.config.json') -Raw | ConvertFrom-Json
foreach ($item in $config.Subcategories)
{
    $success = if ($item.Success) { 'enable' } else { 'disable' }
    $failure = if ($item.Failure) { 'enable' } else { 'disable' }
    auditpol.exe /set /subcategory:"$($item.Name)" /success:$success /failure:$failure | Out-Null
}
New-Item -ItemType Directory -Force -Path 'C:\ProgramData\Baseline.IT\AuditPolicy' | Out-Null
auditpol.exe /get /category:* | Set-Content -LiteralPath 'C:\ProgramData\Baseline.IT\AuditPolicy\auditpol-current.txt' -Encoding UTF8
