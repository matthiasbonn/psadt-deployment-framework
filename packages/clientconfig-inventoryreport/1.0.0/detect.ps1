$marker = Get-ItemProperty -Path 'HKLM:\SOFTWARE\Baseline.IT\ClientConfig-InventoryReport' -Name 'Version' -ErrorAction SilentlyContinue
if ($marker.Version -eq '1.0.0')
{
    Write-Output 'Detected ClientConfig-InventoryReport 1.0.0.'
    exit 0
}
exit 1
