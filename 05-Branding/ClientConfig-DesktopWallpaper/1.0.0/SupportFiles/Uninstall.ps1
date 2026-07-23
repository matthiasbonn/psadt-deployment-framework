param([string]$PackageRoot, [string]$SupportFiles)
$policyPath = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System'
Remove-ItemProperty -Path $policyPath -Name 'Wallpaper' -ErrorAction SilentlyContinue
Remove-ItemProperty -Path $policyPath -Name 'WallpaperStyle' -ErrorAction SilentlyContinue
