#Requires -Version 5.1
<#
    Führt alle Pester-Tests aus (Pester 5.3+). Unter Windows PowerShell 5.1 und pwsh 7 lauffähig.
    Install-Module Pester -MinimumVersion 5.3 -Scope CurrentUser -SkipPublisherCheck
#>
Import-Module Pester -MinimumVersion 5.3
$c = New-PesterConfiguration
$c.Run.Path = $PSScriptRoot
$c.Output.Verbosity = 'Detailed'
$c.Run.Exit = $true
Invoke-Pester -Configuration $c
