$marker = Get-ItemProperty -Path 'HKLM:\SOFTWARE\Baseline.IT\ClientConfig-DiskSpaceMonitor' -Name 'Version' -ErrorAction SilentlyContinue
if ($marker.Version -eq '1.0.0')
{
    Write-Output 'Detected ClientConfig-DiskSpaceMonitor 1.0.0.'
    exit 0
}
exit 1
