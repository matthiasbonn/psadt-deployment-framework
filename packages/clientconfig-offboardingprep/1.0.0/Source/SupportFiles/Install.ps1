param([string]$PackageRoot, [string]$SupportFiles)
$out = 'C:\ProgramData\Baseline.IT\OffboardingPrep'
New-Item -ItemType Directory -Force -Path $out | Out-Null
@(
    'Offboarding checklist',
    '- Confirm user data backup',
    '- Confirm pCloud sign-out or reassignment',
    '- Export BitLocker recovery status',
    '- Remove or archive local profiles only after approval',
    '- Revoke app/device access in Entra/MDM when available'
) | Set-Content -LiteralPath (Join-Path $out 'OffboardingChecklist.txt') -Encoding UTF8
Get-BitLockerVolume -ErrorAction SilentlyContinue | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath (Join-Path $out 'bitlocker-status.json') -Encoding UTF8
Get-CimInstance Win32_UserProfile | Select-Object LocalPath, SID, Loaded, LastUseTime | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath (Join-Path $out 'local-profiles.json') -Encoding UTF8
