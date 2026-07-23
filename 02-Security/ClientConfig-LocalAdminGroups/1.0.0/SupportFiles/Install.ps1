param([string]$PackageRoot, [string]$SupportFiles)
$config = Get-Content -LiteralPath (Join-Path $SupportFiles 'local-admin-groups.config.json') -Raw | ConvertFrom-Json
$adminGroup = Get-LocalGroup -SID 'S-1-5-32-544'
$members = Get-LocalGroupMember -Group $adminGroup.Name -ErrorAction Stop
New-Item -ItemType Directory -Force -Path (Split-Path -Parent $config.ReportPath) | Out-Null
$members | Select-Object Name, ObjectClass, PrincipalSource, SID | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath $config.ReportPath -Encoding UTF8
if (-not $config.AuditOnly)
{
    $allowed = @($config.AllowedMembers)
    foreach ($member in $members)
    {
        if ($allowed -notcontains $member.Name)
        {
            Remove-LocalGroupMember -Group $adminGroup.Name -Member $member.Name -ErrorAction Stop
        }
    }
}
