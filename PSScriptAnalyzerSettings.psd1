@{
    # PSScriptAnalyzer-Regeln für SWDist (lokal und in der CI).
    # Ziel: Windows PowerShell 5.1 (Agent als SYSTEM) und PowerShell 7 (Admin, Tests).
    Severity     = @('Error', 'Warning')
    ExcludeRules = @(
        # Admin-Cmdlets schreiben bewusst Text für den Admin, der Agent loggt über Write-SWDistLog.
        'PSAvoidUsingWriteHost',
        # Fachliche Mehrzahl-Namen (z. B. Get-SWDistFacts, Get-SWDistTags) sind gewollt.
        'PSUseSingularNouns',
        # Interne Helfer ohne ShouldProcess (reine Dateischreiber), öffentliche Cmdlets haben es.
        'PSUseShouldProcessForStateChangingFunctions',
        # BOM wird über .editorconfig/Tests geprüft (Test 'Dateikodierung').
        'PSUseBOMForUnicodeEncodedFile',
        # Fachliche Verben wie Sort-/Merge-/Approve- in privaten Funktionen.
        'PSUseApprovedVerbs',
        # Fehlalarme bei Parametern, die nur in inneren Skriptblöcken (Closures) oder Mocks genutzt werden.
        'PSReviewUnusedParameter'
    )
    Rules        = @{
        PSUseCompatibleSyntax = @{
            Enable         = $true
            TargetVersions = @('5.1', '7.4')
        }
        PSUseCompatibleCommands = @{
            Enable         = $true
            # Windows PowerShell 5.1 auf Windows 10/Server 2019 (mitgeliefertes Profil von PSScriptAnalyzer)
            TargetProfiles = @('win-48_x64_10.0.17763.0_5.1.17763.316_x64_4.0.30319.42000_framework')
            # Pester 5 (Profil kennt nur Pester 3) und dynamische Provider-Parameter (Set-ItemProperty -Type)
            IgnoreCommands = @('Should', 'InModuleScope', 'Describe', 'Context', 'It', 'Invoke-Pester', 'New-PesterConfiguration', 'Set-ItemProperty', 'Mock', 'Should-Invoke', 'BeforeDiscovery')
        }
    }
}
