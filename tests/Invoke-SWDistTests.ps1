#Requires -Version 5.1
<#
.SYNOPSIS
    Führt die Pester-Tests aus (Pester 5.3+). Unter Windows PowerShell 5.1 und pwsh 7 lauffähig.
.DESCRIPTION
    tests\*.Tests.ps1            Logik, Admin-Ablauf, Agent-Lauf mit gemockten Windows-Teilen (überall lauffähig)
    tests\Windows\*.Tests.ps1    Windows-Teile ohne Mocks (Tag Windows); unter Linux übersprungen
    tests\Windows\EndToEnd...    kompletter Agent-Lauf mit echtem PSADT (Tag E2E): nur mit -E2E (setzt SWDIST_E2E=1), als Admin, in VM/CI
.EXAMPLE
    .\tests\Invoke-SWDistTests.ps1
.EXAMPLE
    .\tests\Invoke-SWDistTests.ps1 -E2E -ResultPath .\testResults.xml      # in einer Test-VM, als Administrator
.NOTES
    Install-Module Pester -MinimumVersion 5.3 -Scope CurrentUser -SkipPublisherCheck -Force
#>
[CmdletBinding()]
param(
    [switch]$E2E,
    [string[]]$Tag,
    [string[]]$ExcludeTag,
    [string]$ResultPath,
    [ValidateSet('None', 'Normal', 'Detailed', 'Diagnostic')][string]$Verbosity = 'Detailed'
)
Import-Module Pester -MinimumVersion 5.3
if ($E2E) { $env:SWDIST_E2E = '1' }
$c = New-PesterConfiguration
$c.Run.Path = $PSScriptRoot
$c.Run.Exit = $true
$c.Output.Verbosity = $Verbosity
if ($Tag) { $c.Filter.Tag = $Tag }
if ($ExcludeTag) { $c.Filter.ExcludeTag = $ExcludeTag }
if ($ResultPath) {
    $c.TestResult.Enabled = $true
    $c.TestResult.OutputFormat = 'NUnitXml'
    $c.TestResult.OutputPath = $ResultPath
}
Write-Host ("PowerShell {0} ({1}), Pester {2}, E2E={3}" -f $PSVersionTable.PSVersion, $PSVersionTable.PSEdition, (Get-Module Pester).Version, [bool]($env:SWDIST_E2E -eq '1'))
Invoke-Pester -Configuration $c
