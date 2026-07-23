$markerPath = 'HKLM:\SOFTWARE\Baseline.IT\BrowserManagedFavorites'
$marker = Get-ItemProperty -Path $markerPath -Name 'Version' -ErrorAction SilentlyContinue
if ($marker.Version -eq '1.0.0')
{
    Write-Output 'Detected BrowserManagedFavorites 1.0.0.'
    exit 0
}
exit 1
