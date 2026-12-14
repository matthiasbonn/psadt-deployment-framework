$marker = Get-ItemProperty -Path 'HKLM:\SOFTWARE\Baseline.IT\Role-AdminClient' -Name 'Version' -ErrorAction SilentlyContinue
if ($marker.Version -eq '1.0.0')
{
    Write-Output 'Detected Role-AdminClient 1.0.0.'
    exit 0
}
exit 1
