param([string]$PackageRoot, [string]$SupportFiles)
Remove-Item -Path 'HKLM:\SOFTWARE\Policies\Microsoft\PassportForWork' -Recurse -Force -ErrorAction SilentlyContinue
