#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.3' }
# Detection-Regeln ohne Windows: Uninstall-Einträge werden gemockt. Schwerpunkt Deinstallation:
# uninstallDetection erkennt jede Version, Script-Regeln dürfen einen eigenen Dateinamen tragen.
BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '..\src\SWDist.Agent\SWDist.Agent.psd1') -Force
}

Describe 'UninstallEntry-Detection' {
    BeforeAll {
        Mock -ModuleName SWDist.Agent Get-SWDistUninstallEntries {
            [pscustomobject]@{ KeyName = '7-Zip'; DisplayName = '7-Zip 24.09 (x64)'; DisplayVersion = '24.09' }
            [pscustomobject]@{ KeyName = 'Code'; DisplayName = 'Microsoft Visual Studio Code'; DisplayVersion = '1.96.0' }
        }
    }
    It 'Install-Regel mit Mindestversion übersieht eine ältere Version' {
        InModuleScope SWDist.Agent { Test-SWDistDetection -Detection ([pscustomobject]@{ type = 'UninstallEntry'; displayName = '7-Zip*'; minVersion = '25.01' }) } | Should -BeFalse
    }
    It 'versionsfreie Uninstall-Regel erkennt auch die ältere Version' {
        InModuleScope SWDist.Agent { Test-SWDistDetection -Detection ([pscustomobject]@{ type = 'UninstallEntry'; displayNameRegex = '^7-Zip' }) } | Should -BeTrue
    }
    It 'displayNameRegex nutzt reguläre Ausdrücke' {
        InModuleScope SWDist.Agent {
            Test-SWDistDetection -Detection ([pscustomobject]@{ type = 'UninstallEntry'; displayNameRegex = '^(Microsoft )?Visual Studio Code' }) | Should -BeTrue
            Test-SWDistDetection -Detection ([pscustomobject]@{ type = 'UninstallEntry'; displayNameRegex = '^Notepad\+\+' }) | Should -BeFalse
        }
    }
}

Describe 'Get-SWDistDetectionResult mit uninstallDetection' {
    BeforeAll {
        $script:Cache = Join-Path ([System.IO.Path]::GetTempPath()) ('SWDistDet_' + [guid]::NewGuid().ToString('N'))
        $script:Dir = Join-Path $Cache 'share'
        New-Item -Path $Dir -ItemType Directory -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $Dir 'detect-uninstall.ps1') -Value 'exit 0'
        $script:Hash = (Get-FileHash -LiteralPath (Join-Path $Dir 'detect-uninstall.ps1') -Algorithm SHA256).Hash
        Mock -ModuleName SWDist.Agent Get-SWDistMarker { $null }
        Mock -ModuleName SWDist.Agent Test-SWDistDetection { param($Detection, $ScriptPath) [pscustomobject]@{ Type = $Detection.type; Script = $ScriptPath } }
    }
    AfterAll { Remove-Item -LiteralPath $Cache -Recurse -Force -ErrorAction SilentlyContinue }

    It 'nutzt bei Intent Uninstall die eigene Regel und deren Skript' {
        $info = [pscustomobject]@{ Id = 'terminal'; Key = '1.0-r1'; Dir = $Dir; Package = [pscustomobject]@{
            detection = [pscustomobject]@{ type = 'Registry'; key = 'HKLM:\SOFTWARE\X'; valueName = 'V' }
            uninstallDetection = [pscustomobject]@{ type = 'Script'; file = 'detect-uninstall.ps1'; sha256 = $Hash } } }
        InModuleScope SWDist.Agent -Parameters @{ Info = $info; Cache = $Cache } {
            Get-SWDistDetectionResult -Info $Info -Intent Uninstall -Paths @{ Cache = (Join-Path $Cache 'cache') } | Out-Null
            Should -Invoke Test-SWDistDetection -Times 1 -ParameterFilter { $Detection.type -eq 'Script' -and $ScriptPath -like '*detect-uninstall.ps1' }
            Get-SWDistDetectionResult -Info $Info -Intent Required -Paths @{ Cache = (Join-Path $Cache 'cache') } | Out-Null
            Should -Invoke Test-SWDistDetection -Times 1 -ParameterFilter { $Detection.type -eq 'Registry' }
        }
    }
    It 'lehnt Skriptnamen mit Pfadanteil ab' {
        $info = [pscustomobject]@{ Id = 'terminal'; Key = '1.0-r1'; Dir = $Dir; Package = [pscustomobject]@{
            detection = [pscustomobject]@{ type = 'Script'; file = '..\evil.ps1'; sha256 = $Hash } } }
        InModuleScope SWDist.Agent -Parameters @{ Info = $info; Cache = $Cache } {
            { Get-SWDistDetectionResult -Info $Info -Intent Required -Paths @{ Cache = (Join-Path $Cache 'cache') } } | Should -Throw '*ungültig*'
        }
    }
    It 'lehnt ein verändertes Skript ab (Hash)' {
        $info = [pscustomobject]@{ Id = 'terminal'; Key = '1.0-r1'; Dir = $Dir; Package = [pscustomobject]@{
            detection = [pscustomobject]@{ type = 'Script'; file = 'detect-uninstall.ps1'; sha256 = ('0' * 64) } } }
        InModuleScope SWDist.Agent -Parameters @{ Info = $info; Cache = $Cache } {
            { Get-SWDistDetectionResult -Info $Info -Intent Required -Paths @{ Cache = (Join-Path $Cache 'cache') } } | Should -Throw '*SHA-256*'
        }
    }
}
