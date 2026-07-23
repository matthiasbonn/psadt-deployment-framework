param([string]$PackageRoot, [string]$SupportFiles)
New-ItemProperty -Path 'HKLM:\SYSTEM\CurrentControlSet\Services\USBSTOR' -Name 'Start' -Value 3 -PropertyType DWord -Force -ErrorAction SilentlyContinue | Out-Null
Remove-ItemProperty -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\StorageDevicePolicies' -Name 'WriteProtect' -ErrorAction SilentlyContinue
