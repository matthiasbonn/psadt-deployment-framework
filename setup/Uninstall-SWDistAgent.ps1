#Requires -Version 5.1
#Requires -RunAsAdministrator
<#
.SYNOPSIS
    Entfernt den SWDist-Agenten (Task, Dateien, Anmeldedaten, Cache). Installierte Software bleibt unberührt.
.PARAMETER KeepIdentity
    ClientId und Tags in HKLM:\SOFTWARE\SWDist behalten (z. B. für eine Neuinstallation mit gleicher Identität).
#>
[CmdletBinding(SupportsShouldProcess)]
param([switch]$KeepIdentity)

$root = Join-Path $env:ProgramData 'SWDist'
if ($PSCmdlet.ShouldProcess('SWDist Agent', 'Entfernen')) {
    Unregister-ScheduledTask -TaskPath '\SWDist\' -TaskName 'SWDist Agent' -Confirm:$false -ErrorAction SilentlyContinue
    Remove-Item -Path (Join-Path $env:ProgramData 'Microsoft\Windows\Start Menu\Programs\Software-Katalog.lnk') -Force -ErrorAction SilentlyContinue
    Remove-Item -Path $root -Recurse -Force -ErrorAction SilentlyContinue
    if ($KeepIdentity) {
        Remove-Item -Path 'HKLM:\SOFTWARE\SWDist\Packages' -Recurse -Force -ErrorAction SilentlyContinue
    } else {
        Remove-Item -Path 'HKLM:\SOFTWARE\SWDist' -Recurse -Force -ErrorAction SilentlyContinue
    }
    Write-Host 'SWDist-Agent entfernt. Installierte Software wurde nicht verändert.'
}
