param([string]$PackageRoot, [string]$SupportFiles)
$config = Get-Content -LiteralPath (Join-Path $SupportFiles 'usb-storage-policy.config.json') -Raw | ConvertFrom-Json
$reportPath = 'C:\ProgramData\Baseline.IT\USBStoragePolicy'
New-Item -ItemType Directory -Force -Path $reportPath | Out-Null
Get-PnpDevice -Class USB -ErrorAction SilentlyContinue | Select-Object Status, Class, FriendlyName, InstanceId | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath (Join-Path $reportPath 'usb-devices.json') -Encoding UTF8
if ($config.Mode -eq 'Block' -or $config.DenyUsbStorage)
{
    New-Item -Path 'HKLM:\SYSTEM\CurrentControlSet\Services\USBSTOR' -Force | Out-Null
    New-ItemProperty -Path 'HKLM:\SYSTEM\CurrentControlSet\Services\USBSTOR' -Name 'Start' -Value 4 -PropertyType DWord -Force | Out-Null
}
if ($config.StorageDevicePoliciesWriteProtect)
{
    New-Item -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\StorageDevicePolicies' -Force | Out-Null
    New-ItemProperty -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\StorageDevicePolicies' -Name 'WriteProtect' -Value 1 -PropertyType DWord -Force | Out-Null
}
