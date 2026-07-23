$markerPath = 'HKLM:\SOFTWARE\Baseline.IT\ClientConfig-BitLocker-EntraPrep'
$marker = Get-ItemProperty -Path $markerPath -Name 'Version' -ErrorAction SilentlyContinue
if ($marker.Version -eq '1.0.0')
{
    Write-Output 'Detected ClientConfig-BitLocker-EntraPrep 1.0.0.'
    exit 0
}
exit 1
