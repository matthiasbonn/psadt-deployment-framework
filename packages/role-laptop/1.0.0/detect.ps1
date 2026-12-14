$marker = Get-ItemProperty -Path 'HKLM:\SOFTWARE\Baseline.IT\Role-Laptop' -Name 'Version' -ErrorAction SilentlyContinue
if ($marker.Version -eq '1.0.0')
{
    Write-Output 'Detected Role-Laptop 1.0.0.'
    exit 0
}
exit 1
