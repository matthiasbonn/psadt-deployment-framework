$markerPath = 'HKLM:\SOFTWARE\Baseline.IT\ClientConfig-NetworkDrives'
$marker = Get-ItemProperty -Path $markerPath -Name 'Version' -ErrorAction SilentlyContinue
if ($marker.Version -eq '1.0.0')
{
    Write-Output 'Detected ClientConfig-NetworkDrives 1.0.0.'
    exit 0
}
exit 1
