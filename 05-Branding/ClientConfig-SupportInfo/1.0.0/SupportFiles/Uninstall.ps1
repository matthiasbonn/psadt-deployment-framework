param([string]$PackageRoot, [string]$SupportFiles)
Remove-Item -Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\OEMInformation' -Recurse -Force -ErrorAction SilentlyContinue
Remove-Item -LiteralPath "$env:Public\Desktop\Support.lnk" -Force -ErrorAction SilentlyContinue
