#Requires -Version 5.1
<#
    Einstiegspunkt für den geplanten Task (läuft als SYSTEM):
    powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File C:\ProgramData\SWDist\Agent\Start-SWDistAgent.ps1
#>
[CmdletBinding()]
param([switch]$PlanOnly)
$ErrorActionPreference = 'Stop'
try {
    Import-Module (Join-Path $PSScriptRoot 'SWDist.Agent\SWDist.Agent.psd1') -Force
    $result = Invoke-SWDistAgent -PlanOnly:$PlanOnly
    if ($PlanOnly) {
        $result.Identity | Format-List ClientId, Hostname, Registered, Ring, Categories, Reasons
        $result.Desired  | Format-Table Id, Intent, Version, Revision, Deadline, Reason -AutoSize
        $result.Actions  | Format-Table Id, Action, Kind, Version, Trigger, NoDefer, Blocked, Reason -AutoSize
    }
    exit 0
} catch {
    Write-Error $_
    exit 1
}
