#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.3' }
# Integrationstest des kompletten Agent-Laufs gegen einen Test-Share.
# Windows-spezifische Teile (Fakten, Registry, SMB, PSADT-Aufruf) sind gemockt, alles andere läuft echt:
# Config laden/cachen, Targeting, Detection-Auswertung, Planung, Self-Service-Queue, State, Katalogsicht, Reporting.
BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '..\src\SWDist.Agent\SWDist.Agent.psd1') -Force
    Import-Module (Join-Path $PSScriptRoot '..\src\SWDist.Admin\SWDist.Admin.psd1') -Force

    $base = Join-Path ([System.IO.Path]::GetTempPath()) ('SWDistAgentTest_' + [guid]::NewGuid().ToString('N'))
    $script:Share = Join-Path $base 'share'
    $script:Root  = Join-Path $base 'client'
    $script:ClientId = '7d3c9a10-0000-4000-8000-000000000001'

    Initialize-SWDistRepository -Path $Share
    Set-SWDistShare -Path $Share
    # Kein Wartungsfenster, damit der Test zu jeder Uhrzeit installiert.
    Write-SWDistJson -Path (Join-Path $Share 'Repository/Config/framework.json') -InputObject ([pscustomobject]@{ schemaVersion = 1; maintenanceWindows = @(); maxAttempts = 3; retryHours = @(2, 8) })

    foreach ($p in @(@{ Id = 'vcredist'; Cat = 'Laufzeit' }, @{ Id = 'app-required'; Cat = 'Werkzeuge' }, @{ Id = 'app-selfservice'; Cat = 'Grafik' }, @{ Id = 'app-broken'; Cat = 'Werkzeuge' })) {
        $dir = (New-SWDistPackage -Id $p.Id -Version '1.0' -CatalogCategory $p.Cat -SkipTemplate).FullName
        Set-Content -Path (Join-Path $dir 'Source/Invoke-AppDeployToolkit.ps1') -Value '# placeholder'
        New-Item -Path (Join-Path $dir 'Source/PSAppDeployToolkit') -ItemType Directory -Force | Out-Null
        $json = Read-SWDistJson -Path (Join-Path $dir 'package.json')
        $json.detection = [pscustomobject]@{ type = 'Registry'; key = "HKLM:\SOFTWARE\Test\$($p.Id)"; valueName = 'Version'; operator = 'Exists' }
        $json.uninstallDetection = $json.detection
        if ($p.Id -eq 'app-required') { $json.dependencies = @('vcredist') }
        Write-SWDistJson -Path (Join-Path $dir 'package.json') -InputObject $json
        Publish-SWDistPackage -Path $dir | Out-Null
    }
    Write-SWDistJson -Path (Join-Path $Share "Inbox/register/$ClientId.json") -InputObject ([pscustomobject]@{ clientId = $ClientId; hostname = 'PC-TEST' })
    Approve-SWDistClient -ClientId $ClientId -Ring 0 -Category Alle, Marketing | Out-Null
    Add-SWDistAssignment -Package vcredist -Version 1.0 -Category Alle -Intent Required | Out-Null
    Add-SWDistAssignment -Package app-required -Version 1.0 -Category Alle -Intent Required | Out-Null
    Add-SWDistAssignment -Package app-broken -Version 1.0 -Category Alle -Intent Required | Out-Null
    Add-SWDistAssignment -Package app-selfservice -Version 1.0 -Category Marketing -Intent Available | Out-Null

    New-Item -Path (Join-Path $Root 'Queue') -ItemType Directory -Force | Out-Null
    Write-SWDistJson -Path (Join-Path $Root 'agent.json') -InputObject ([pscustomobject]@{ sharePath = $Share })

    # Unter Linux gibt es Get-CimInstance nicht; Pester kann nur vorhandene Befehle mocken.
    if (-not (Get-Command Get-CimInstance -ErrorAction SilentlyContinue)) { function global:Get-CimInstance { param($ClassName, $Filter) } }

    # Simulierter Client-Zustand
    $script:Sim = @{ Installed = @{}; Markers = @{}; Calls = New-Object System.Collections.Generic.List[string] }

    Mock -ModuleName SWDist.Agent Get-SWDistFacts {
        [pscustomobject]@{ ClientId = $script:ClientId; Hostname = 'PC-TEST'; Chassis = 'Desktop'; Manufacturer = 'Test'; Model = 'VM'
            OsCaption = 'Windows 11 Pro'; OsBuild = 26100; Is64Bit = $true; Tags = @{} }
    }
    Mock -ModuleName SWDist.Agent Connect-SWDistShare { $true }
    Mock -ModuleName SWDist.Agent Disconnect-SWDistShare { }
    Mock -ModuleName SWDist.Agent Get-CimInstance { [pscustomobject]@{ SerialNumber = 'SN1'; LastBootUpTime = (Get-Date).AddDays(-1) } }
    Mock -ModuleName SWDist.Agent Test-SWDistRequirements { $null }
    Mock -ModuleName SWDist.Agent Test-SWDistDetection { [bool]$script:Sim.Installed[($Detection.key -split '\\')[-1]] }
    Mock -ModuleName SWDist.Agent Get-SWDistMarker { $script:Sim.Markers[$Id] }
    Mock -ModuleName SWDist.Agent Set-SWDistMarker { $script:Sim.Markers[$Id] = [pscustomobject]@{ Version = $Version; Revision = $Revision; Source = $Source } }
    Mock -ModuleName SWDist.Agent Remove-SWDistMarker { $script:Sim.Markers.Remove($Id) }
    Mock -ModuleName SWDist.Agent Get-SWDistPackageCache { "cache/$($Package.id)" }
    $script:RebootCalls = New-Object System.Collections.Generic.List[int]
    Mock -ModuleName SWDist.Agent Invoke-SWDistReboot { $script:RebootCalls.Add($DelaySeconds); $true }
    Mock -ModuleName SWDist.Agent Invoke-SWDistPsadt {
        $id = ($PackagePath -split '/')[-1]
        $script:Sim.Calls.Add("$id/$DeploymentType/$DeployMode")
        if ($id -eq 'app-broken') { return 60001 }
        if ($DeploymentType -eq 'Uninstall') { $script:Sim.Installed.Remove($id) } else { $script:Sim.Installed[$id] = $true }
        if ($id -eq 'vcredist') { return 3010 }
        return 0
    }
}
AfterAll {
    Remove-Item -LiteralPath (Split-Path $Share -Parent) -Recurse -Force -ErrorAction SilentlyContinue
}

Describe 'Agent-Lauf' {
    It 'PlanOnly zeigt die geplanten Aktionen in Abhängigkeitsreihenfolge, ohne zu installieren' {
        $r = Invoke-SWDistAgent -Root $Root -PlanOnly
        ($r.Actions | ForEach-Object Id) -join ',' | Should -Be 'app-broken,vcredist,app-required'
        $Sim.Calls.Count | Should -Be 0
    }
    It 'installiert Pflichtsoftware, meldet Status und schreibt die Katalogsicht' {
        Invoke-SWDistAgent -Root $Root
        $Sim.Calls | Should -Contain 'vcredist/Install/Auto'
        $Sim.Calls | Should -Contain 'app-required/Install/Auto'
        $Sim.Markers['app-required'].Source | Should -Be 'Assignment'

        $status = Read-SWDistJson -Path (Join-Path $Share "Inbox/status/$ClientId.json")
        $status.pendingReboot | Should -BeTrue
        ($status.packages | Where-Object id -eq 'app-required').state | Should -Be 'Installed'
        ($status.packages | Where-Object id -eq 'app-broken').state | Should -Be 'Failed'
        $status.lastRunResult | Should -Be 'PartialFailure'

        $view = Read-SWDistJson -Path (Join-Path $Root 'State/catalog-view.json')
        ($view.packages | Where-Object id -eq 'app-selfservice').canInstall | Should -BeTrue
        ($view.packages | Where-Object id -eq 'app-required').managed | Should -BeTrue
        Join-Path $Root 'State/config-cache/assignments.json' | Should -Exist
    }
    It 'ist idempotent und respektiert den Wiederholungsabstand' {
        $Sim.Calls.Clear()
        @(Get-ChildItem (Join-Path $Share 'Inbox/logs') -File).Count | Should -BeGreaterThan 0   # erster Lauf mit Aktionen hat Logs geliefert
        Get-ChildItem (Join-Path $Share 'Inbox/logs') -File | Remove-Item -Force
        Invoke-SWDistAgent -Root $Root
        $Sim.Calls.Count | Should -Be 0
        @(Get-ChildItem (Join-Path $Share 'Inbox/logs') -File).Count | Should -Be 0   # Lauf ohne Aktion lädt keine Logs hoch
        $state = Read-SWDistJson -Path (Join-Path $Root 'State/state.json')
        $state.packages.'app-broken'.attempts | Should -Be 1
    }
    It 'führt einen Self-Service-Auftrag interaktiv aus und verwirft unzulässige' {
        $Sim.Calls.Clear()
        Write-SWDistJson -Path (Join-Path $Root 'Queue/a.json') -InputObject ([pscustomobject]@{ package = 'app-selfservice'; action = 'Install' })
        Write-SWDistJson -Path (Join-Path $Root 'Queue/b.json') -InputObject ([pscustomobject]@{ package = 'app-required'; action = 'Uninstall' })
        Write-SWDistJson -Path (Join-Path $Root 'Queue/c.json') -InputObject ([pscustomobject]@{ package = '..\evil'; action = 'Install' })
        Invoke-SWDistAgent -Root $Root
        @($Sim.Calls) | Should -Be @('app-selfservice/Install/Interactive')
        $Sim.Markers['app-selfservice'].Source | Should -Be 'SelfService'
        @(Get-ChildItem (Join-Path $Root 'Queue')).Count | Should -Be 0
        $log = Get-Content (Join-Path $Root 'Logs/SWDistAgent.log') -Raw -Encoding UTF8
        $log | Should -Match 'Self-Service abgelehnt \(NotAvailable\(Required\)\)'
        $log | Should -Match 'Self-Service abgelehnt \(InvalidPackageId\)'
    }
    It 'deinstalliert bei Uninstall-Zuweisung und entfernt den Marker' {
        $Sim.Calls.Clear()
        Add-SWDistAssignment -Package app-selfservice -Category Alle -Intent Uninstall | Out-Null
        Invoke-SWDistAgent -Root $Root
        @($Sim.Calls) | Should -Be @('app-selfservice/Uninstall/Silent')
        $Sim.Markers.ContainsKey('app-selfservice') | Should -BeFalse
    }
    It 'plant den automatischen Neustart einmal, wenn eingeschaltet' {
        $RebootCalls.Count | Should -Be 0   # framework.json im Test ohne "reboot": Automatik aus
        Write-SWDistJson -Path (Join-Path $Share 'Repository/Config/framework.json') -InputObject ([pscustomobject]@{
            schemaVersion = 1; maintenanceWindows = @(); maxAttempts = 3; retryHours = @(2, 8)
            reboot = [pscustomobject]@{ automatic = $true; delayMinutes = 2 } })
        Invoke-SWDistAgent -Root $Root
        @($RebootCalls) | Should -Be @(120)
        Invoke-SWDistAgent -Root $Root
        $RebootCalls.Count | Should -Be 1
        (Read-SWDistJson -Path (Join-Path $Root 'State/state.json')).rebootScheduledAt | Should -Not -BeNullOrEmpty
    }
    It 'arbeitet mit der gecachten Config weiter, wenn eine Config-Datei kaputt ist' {
        Set-Content -Path (Join-Path $Share 'Repository/Config/assignments.json') -Value '{ kaputt'
        { Invoke-SWDistAgent -Root $Root } | Should -Not -Throw
        Get-Content (Join-Path $Root 'Logs/SWDistAgent.log') -Raw -Encoding UTF8 | Should -Match 'assignments.json ungültig'
    }
}
