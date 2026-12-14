#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.3' }
BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '..\src\SWDist.Agent\SWDist.Agent.psd1') -Force

    function New-Desired($Id, $Intent, $Version = '1.0', $Revision = 1, $Deadline = $null) {
        [pscustomobject]@{ Id = $Id; Intent = $Intent; Version = $Version; Revision = $Revision; Deadline = $Deadline; Reason = 'Test' }
    }
    function New-Det([bool]$Installed, $MarkerVersion = $null, $MarkerSource = $null, $MarkerRevision = 1) {
        [pscustomobject]@{ Installed = $Installed; MarkerVersion = $MarkerVersion; MarkerRevision = $MarkerRevision; MarkerSource = $MarkerSource }
    }
    # Mittwoch 12:30 = im Fenster, Mittwoch 15:00 = außerhalb
    $script:InWindow  = [datetime]'2026-12-16T12:30'
    $script:OutWindow = [datetime]'2026-12-16T15:00'
    $script:Windows = @([pscustomobject]@{ days = @('Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday'); start = '12:00'; end = '13:00' })
}

Describe 'Get-SWDistActionPlan' {
    It 'installiert fehlende Pflichtsoftware im Wartungsfenster' {
        $p = Get-SWDistActionPlan -Desired @(New-Desired '7zip' 'Required') -Detection @{ '7zip' = (New-Det $false) } -Now $InWindow -MaintenanceWindows $Windows
        $p.Actions.Count | Should -Be 1
        $p.Actions[0].Action | Should -Be 'Install'
        $p.Actions[0].Kind | Should -Be 'Install'
        $p.Actions[0].NoDefer | Should -BeFalse
    }
    It 'tut nichts, wenn installiert (idempotent)' {
        $p = Get-SWDistActionPlan -Desired @(New-Desired '7zip' 'Required') -Detection @{ '7zip' = (New-Det $true) } -Now $InWindow -MaintenanceWindows $Windows
        $p.Actions.Count | Should -Be 0
    }
    It 'wartet außerhalb des Wartungsfensters' {
        $p = Get-SWDistActionPlan -Desired @(New-Desired '7zip' 'Required') -Detection @{ '7zip' = (New-Det $false) } -Now $OutWindow -MaintenanceWindows $Windows
        $p.Actions.Count | Should -Be 0
        $p.Skipped[0].Reason | Should -Be 'OutsideMaintenanceWindow'
    }
    It 'installiert nach Ablauf der Deadline auch außerhalb des Fensters und ohne Verschieben' {
        $d = New-Desired '7zip' 'Required' -Deadline ([datetime]'2026-12-15T18:00')
        $p = Get-SWDistActionPlan -Desired @($d) -Detection @{ '7zip' = (New-Det $false) } -Now $OutWindow -MaintenanceWindows $Windows
        $p.Actions[0].NoDefer | Should -BeTrue
    }
    It 'erkennt Updates über den Marker' {
        $p = Get-SWDistActionPlan -Desired @(New-Desired '7zip' 'Required' '24.09') -Detection @{ '7zip' = (New-Det $false '24.08' 'Assignment') } -Now $InWindow
        $p.Actions[0].Kind | Should -Be 'Update'
    }
    It 'installiert Available-Software nicht von selbst' {
        $p = Get-SWDistActionPlan -Desired @(New-Desired 'gimp' 'Available') -Detection @{ 'gimp' = (New-Det $false) } -Now $InWindow
        $p.Actions.Count | Should -Be 0
    }
    It 'aktualisiert bereits installierte Available-Software' {
        $p = Get-SWDistActionPlan -Desired @(New-Desired 'gimp' 'Available' '3.0.4') -Detection @{ 'gimp' = (New-Det $false '3.0.2' 'SelfService') } -Now $InWindow
        $p.Actions[0].Kind | Should -Be 'Update'
    }
    It 'deinstalliert bei Uninstall nur, wenn vorhanden' {
        (Get-SWDistActionPlan -Desired @(New-Desired 'winrar' 'Uninstall' $null 0) -Detection @{ 'winrar' = (New-Det $true) } -Now $InWindow).Actions[0].Action | Should -Be 'Uninstall'
        (Get-SWDistActionPlan -Desired @(New-Desired 'winrar' 'Uninstall' $null 0) -Detection @{ 'winrar' = (New-Det $false) } -Now $InWindow).Actions.Count | Should -Be 0
    }
    It 'respektiert Wiederholungsabstand und Maximalversuche' {
        $state = @{ packages = @{ '7zip' = @{ key = '24.09-r1'; status = 'Failed'; attempts = 2; nextAttempt = '2026-12-16T20:00:00' } } }
        $p = Get-SWDistActionPlan -Desired @(New-Desired '7zip' 'Required' '24.09') -Detection @{ '7zip' = (New-Det $false) } -State $state -Now $InWindow
        $p.Skipped[0].Reason | Should -Be 'RetryPending'

        $state.packages['7zip'].attempts = 5
        $state.packages['7zip'].nextAttempt = $null
        $p = Get-SWDistActionPlan -Desired @(New-Desired '7zip' 'Required' '24.09') -Detection @{ '7zip' = (New-Det $false) } -State $state -Now $InWindow
        $p.Skipped[0].Reason | Should -Be 'MaxAttemptsReached'
    }
    It 'setzt Fehlversuche bei neuer Paketrevision zurück' {
        $state = @{ packages = @{ '7zip' = @{ key = '24.09-r1'; status = 'Failed'; attempts = 5 } } }
        $p = Get-SWDistActionPlan -Desired @(New-Desired '7zip' 'Required' '24.09' 2) -Detection @{ '7zip' = (New-Det $false) } -State $state -Now $InWindow
        $p.Actions.Count | Should -Be 1
    }
}

Describe 'Update-SWDistPackageState' {
    It 'zählt Fehlversuche hoch und staffelt den nächsten Versuch' {
        InModuleScope SWDist.Agent {
            $state = @{}
            $now = [datetime]'2026-12-16T12:00'
            $e = Update-SWDistPackageState -State $state -Id '7zip' -Key '24.09-r1' -Result Failed -ExitCode 60001 -Now $now
            $e.attempts | Should -Be 1
            $e.nextAttempt | Should -Be '2026-12-16T14:00:00'
            $e = Update-SWDistPackageState -State $state -Id '7zip' -Key '24.09-r1' -Result Failed -ExitCode 60001 -Now $now
            $e.attempts | Should -Be 2
            $e.nextAttempt | Should -Be '2026-12-16T20:00:00'
        }
    }
    It 'Verschieben durch den Benutzer zählt nicht als Fehler' {
        InModuleScope SWDist.Agent {
            $state = @{ packages = @{ '7zip' = @{ key = '24.09-r1'; attempts = 1; status = 'Failed' } } }
            $e = Update-SWDistPackageState -State $state -Id '7zip' -Key '24.09-r1' -Result Deferred -ExitCode 1602 -Now (Get-Date)
            $e.attempts | Should -Be 1
            $e.status | Should -Be 'Deferred'
        }
    }
    It 'markiert DetectionMismatch als Fehler' {
        InModuleScope SWDist.Agent {
            $state = @{}
            $e = Update-SWDistPackageState -State $state -Id 'x' -Key '1.0-r1' -Result DetectionMismatch -Now (Get-Date)
            $e.status | Should -Be 'Failed'
            $e.lastError | Should -Match 'DetectionMismatch'
        }
    }
}

Describe 'Get-SWDistExitCodeResult' {
    It 'bewertet PSADT-Exit-Codes' {
        InModuleScope SWDist.Agent {
            Get-SWDistExitCodeResult 0 | Should -Be 'Success'
            Get-SWDistExitCodeResult 3010 | Should -Be 'SuccessReboot'
            Get-SWDistExitCodeResult 1602 | Should -Be 'Deferred'
            Get-SWDistExitCodeResult 1618 | Should -Be 'Retry'
            Get-SWDistExitCodeResult 60001 | Should -Be 'Failed'
            Get-SWDistExitCodeResult 42 -SuccessCodes @(0, 42) | Should -Be 'Success'
        }
    }
}

Describe 'Test-SWDistQueueRequest (Self-Service-Missbrauchsschutz)' {
    BeforeAll {
        $script:Desired = @(
            (New-Desired 'gimp' 'Available' '3.0.4'),
            (New-Desired '7zip' 'Required' '24.09'),
            (New-Desired 'vlc' 'Available' '3.0.21')
        )
        $script:Det = @{ 'gimp' = (New-Det $false); '7zip' = (New-Det $true '24.09' 'Assignment'); 'vlc' = (New-Det $true '3.0.21' 'Assignment') }
        function Test-Req($Package, $Action, $State = @{}) {
            $req = [pscustomobject]@{ package = $Package; action = $Action; path = 'C:\evil.exe'; args = '-x' }
            Test-SWDistQueueRequest -Request $req -User 'PC\jdoe' -Desired $Desired -Detection $Det -State $State -Now ([datetime]'2026-12-16T12:00')
        }
    }
    It 'nimmt einen gültigen Install-Auftrag an und ignoriert fremde Felder' {
        $r = Test-Req 'gimp' 'Install'
        $r.Accepted | Should -BeTrue
        $r.Action.Trigger | Should -Be 'SelfService'
        $r.Action.Version | Should -Be '3.0.4'
        $r.Action.PSObject.Properties.Name | Should -Not -Contain 'path'
    }
    It 'lehnt ungültige IDs und Aktionen ab' {
        (Test-Req '..\..\Windows' 'Install').Reason | Should -Be 'InvalidPackageId'
        (Test-Req 'gimp' 'Execute').Reason | Should -Be 'InvalidAction'
        (Test-Req 'GIMP' 'Install').Reason | Should -Be 'InvalidPackageId'
    }
    It 'lehnt nicht zugewiesene Pakete ab' {
        (Test-Req 'putty' 'Install').Reason | Should -Be 'NotAssigned'
    }
    It 'erlaubt keine Deinstallation von Pflichtsoftware' {
        (Test-Req '7zip' 'Uninstall').Accepted | Should -BeFalse
    }
    It 'erlaubt Deinstallation nur für über Self-Service installierte Pakete' {
        (Test-Req 'vlc' 'Uninstall').Reason | Should -Be 'NotInstalledBySelfService'
        $Det['vlc'] = New-Det $true '3.0.21' 'SelfService'
        (Test-Req 'vlc' 'Uninstall').Accepted | Should -BeTrue
    }
    It 'erlaubt Reparatur installierter Pflichtsoftware' {
        (Test-Req '7zip' 'Repair').Accepted | Should -BeTrue
    }
    It 'greift beim Rate-Limit' {
        $entries = 1..10 | ForEach-Object { @{ user = 'PC\jdoe'; at = '2026-12-16T11:30:00' } }
        (Test-Req 'gimp' 'Install' @{ selfService = $entries }).Reason | Should -Be 'RateLimit'
        $old = 1..10 | ForEach-Object { @{ user = 'PC\jdoe'; at = '2026-12-16T09:00:00' } }
        (Test-Req 'gimp' 'Install' @{ selfService = $old }).Accepted | Should -BeTrue
    }
}

Describe 'Sort-SWDistActions (Abhängigkeiten)' {
    It 'installiert Abhängigkeiten zuerst und Deinstallationen vor Installationen' {
        InModuleScope SWDist.Agent {
            $a = @(
                (New-SWDistAction -Id '7zip' -Action Install -Kind Install -Version '1' -Revision 1),
                (New-SWDistAction -Id 'vcredist' -Action Install -Kind Install -Version '1' -Revision 1),
                (New-SWDistAction -Id 'winrar' -Action Uninstall -Kind Uninstall -Version $null -Revision 0)
            )
            $s = Sort-SWDistActions -Actions $a -Dependencies @{ '7zip' = @('vcredist') }
            ($s | ForEach-Object Id) -join ',' | Should -Be 'winrar,vcredist,7zip'
        }
    }
    It 'blockiert bei fehlender Abhängigkeit, akzeptiert bereits installierte' {
        InModuleScope SWDist.Agent {
            $a = @((New-SWDistAction -Id '7zip' -Action Install -Kind Install -Version '1' -Revision 1))
            (Sort-SWDistActions -Actions $a -Dependencies @{ '7zip' = @('vcredist') })[0].Blocked | Should -Be 'DependencyMissing(vcredist)'
            $a[0].Blocked = $null
            (Sort-SWDistActions -Actions $a -Dependencies @{ '7zip' = @('vcredist') } -InstalledIds @('vcredist'))[0].Blocked | Should -BeNullOrEmpty
        }
    }
}

Describe 'Get-SWDistCatalogView' {
    It 'zeigt nur sichtbare Available/Required-Pakete mit korrektem Status' {
        $desired = @((New-Desired 'gimp' 'Available' '3.0.4'), (New-Desired '7zip' 'Required' '24.09'), (New-Desired 'winrar' 'Uninstall' $null 0), (New-Desired 'hidden' 'Available'))
        $det = @{ 'gimp' = (New-Det $false '3.0.2' 'SelfService'); '7zip' = (New-Det $true '24.09' 'Assignment'); 'hidden' = (New-Det $false) }
        $catalog = [pscustomobject]@{ packages = @(
            [pscustomobject]@{ id = 'gimp'; name = 'GIMP'; category = 'Grafik'; visible = $true },
            [pscustomobject]@{ id = '7zip'; name = '7-Zip'; category = 'Werkzeuge'; visible = $true },
            [pscustomobject]@{ id = 'hidden'; name = 'Hidden'; visible = $false }
        ) }
        $v = Get-SWDistCatalogView -Desired $desired -Detection $det -Catalog $catalog
        $v.packages.Count | Should -Be 2
        ($v.packages | Where-Object id -eq 'gimp').status | Should -Be 'UpdateAvailable'
        ($v.packages | Where-Object id -eq '7zip').managed | Should -BeTrue
        ($v.packages | Where-Object id -eq '7zip').canUninstall | Should -BeFalse
    }
}

Describe 'Test-SWDistMaintenanceWindow' {
    It 'liefert true ohne definierte Fenster' {
        InModuleScope SWDist.Agent { Test-SWDistMaintenanceWindow -Windows @() -Now (Get-Date) | Should -BeTrue }
    }
    It 'prüft Wochentag und Uhrzeit' {
        InModuleScope SWDist.Agent -Parameters @{ W = $Windows } {
            Test-SWDistMaintenanceWindow -Windows $W -Now ([datetime]'2026-12-16T12:30') | Should -BeTrue
            Test-SWDistMaintenanceWindow -Windows $W -Now ([datetime]'2026-12-19T12:30') | Should -BeFalse   # Samstag
        }
    }
    It 'unterstützt Fenster über Mitternacht (Starttag zählt)' {
        InModuleScope SWDist.Agent {
            $night = @([pscustomobject]@{ days = @('Friday'); start = '22:00'; end = '06:00' })
            Test-SWDistMaintenanceWindow -Windows $night -Now ([datetime]'2026-12-18T23:30') | Should -BeTrue    # Freitagabend
            Test-SWDistMaintenanceWindow -Windows $night -Now ([datetime]'2026-12-19T05:30') | Should -BeTrue    # Samstagmorgen = Freitagsfenster
            Test-SWDistMaintenanceWindow -Windows $night -Now ([datetime]'2026-12-19T23:30') | Should -BeFalse   # Samstagabend
            Test-SWDistMaintenanceWindow -Windows $night -Now ([datetime]'2026-12-18T05:30') | Should -BeFalse   # Freitagmorgen = Donnerstagsfenster
            Test-SWDistMaintenanceWindow -Windows $night -Now ([datetime]'2026-12-18T12:00') | Should -BeFalse
        }
    }
}

Describe 'Get-SWDistRebootDecision (automatischer Neustart)' {
    It 'startet nur bei ausstehendem Neustart, eingeschalteter Automatik und im Fenster neu' {
        InModuleScope SWDist.Agent {
            $on = [pscustomobject]@{ automatic = $true; delayMinutes = 5 }
            (Get-SWDistRebootDecision -Policy $on -PendingSince $null -InMaintenanceWindow $true).Reboot | Should -BeFalse
            $d = Get-SWDistRebootDecision -Policy $on -PendingSince '2026-12-14T10:00:00' -InMaintenanceWindow $true
            $d.Reboot | Should -BeTrue
            $d.DelaySeconds | Should -Be 300
            (Get-SWDistRebootDecision -Policy $on -PendingSince '2026-12-14T10:00:00' -InMaintenanceWindow $false).Reason | Should -Be 'AusserhalbWartungsfenster'
            (Get-SWDistRebootDecision -Policy $on -PendingSince '2026-12-14T10:00:00' -ScheduledAt '2026-12-14T10:05:00' -InMaintenanceWindow $true).Reason | Should -Be 'BereitsGeplant'
        }
    }
    It 'Client-Übersteuerung gewinnt, ohne Policy ist die Automatik aus' {
        InModuleScope SWDist.Agent {
            (Get-SWDistRebootDecision -Policy $null -PendingSince '2026-12-14T10:00:00' -InMaintenanceWindow $true).Reason | Should -Be 'AutomatikAus'
            (Get-SWDistRebootDecision -Policy $null -ClientOverride $true -PendingSince '2026-12-14T10:00:00' -InMaintenanceWindow $true).Reboot | Should -BeTrue
            (Get-SWDistRebootDecision -Policy ([pscustomobject]@{ automatic = $true }) -ClientOverride $false -PendingSince '2026-12-14T10:00:00' -InMaintenanceWindow $true).Reboot | Should -BeFalse
        }
    }
}

Describe 'JSON-Helfer' {
    It 'schreibt atomar und liest wieder ein, auch einelementige Arrays' {
        $path = Join-Path $TestDrive 'x\test.json'
        Write-SWDistJson -Path $path -InputObject ([pscustomobject]@{ list = @('a') })
        Write-SWDistJson -Path $path -InputObject ([pscustomobject]@{ list = @('b') })
        $r = Read-SWDistJson -Path $path
        @($r.list).Count | Should -Be 1
        $r.list[0] | Should -Be 'b'
        (Get-ChildItem (Split-Path $path) -Force).Count | Should -Be 1
    }
}
