$marker = Get-ItemProperty -Path 'HKLM:\SOFTWARE\Baseline.IT\Role-PhotoWorkstation' -Name 'Version' -ErrorAction SilentlyContinue
if ($marker.Version -eq '1.0.0')
{
    Write-Output 'Detected Role-PhotoWorkstation 1.0.0.'
    exit 0
}
exit 1
