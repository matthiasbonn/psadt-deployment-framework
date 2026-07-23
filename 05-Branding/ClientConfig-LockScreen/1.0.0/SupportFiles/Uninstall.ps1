param([string]$PackageRoot, [string]$SupportFiles)
Remove-ItemProperty -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\Personalization' -Name 'LockScreenImage' -ErrorAction SilentlyContinue
