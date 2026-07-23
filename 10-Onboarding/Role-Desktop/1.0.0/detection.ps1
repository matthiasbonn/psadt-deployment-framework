$marker = Get-ItemProperty -Path 'HKLM:\SOFTWARE\Baseline.IT\Role-Desktop' -Name 'Version' -ErrorAction SilentlyContinue
if ($marker.Version -eq '1.0.0')
{
    Write-Output 'Detected Role-Desktop 1.0.0.'
    exit 0
}
exit 1
