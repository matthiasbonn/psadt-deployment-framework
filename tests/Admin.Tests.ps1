#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.3' }
# End-to-End der Admin-Seite in einem Test-Share (TestDrive): Repository anlegen, Paket veröffentlichen,
# zuweisen, Client freigeben, Vorschau rechnen, Status auswerten.
# Eigener Temp-Ordner statt TestDrive, weil TestDrive Änderungen je Describe-Block zurücksetzt.
BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '..\src\SWDist.Agent\SWDist.Agent.psd1') -Force   # Read-/Write-SWDistJson für Testdaten
    Import-Module (Join-Path $PSScriptRoot '..\src\SWDist.Admin\SWDist.Admin.psd1') -Force
    $script:Share = Join-Path ([System.IO.Path]::GetTempPath()) ('SWDistTest_' + [guid]::NewGuid().ToString('N'))
    Initialize-SWDistRepository -Path $Share
    Set-SWDistShare -Path $Share

    function New-FakeStagedPackage([string]$Id, [string]$Version) {
        $dir = New-SWDistPackage -Id $Id -Version $Version -Name $Id -CatalogCategory 'Werkzeuge' -SkipTemplate
        Set-Content -Path (Join-Path $dir.FullName 'Source/Invoke-AppDeployToolkit.ps1') -Value '# PSADT placeholder'
        New-Item -Path (Join-Path $dir.FullName 'Source/PSAppDeployToolkit') -ItemType Directory -Force | Out-Null
        return $dir.FullName
    }
}
AfterAll {
    Remove-Item -LiteralPath $Share -Recurse -Force -ErrorAction SilentlyContinue
}

Describe 'Repository' {
    It 'legt Struktur und Standard-Config an' {
        Join-Path $Share 'Repository/Config/assignments.json' | Should -Exist
        Join-Path $Share 'Inbox/status' | Should -Exist
        Join-Path $Share 'Admin/Staging' | Should -Exist
    }
}

Describe 'Paket-Lifecycle' {
    It 'veröffentlicht ein Paket unveränderlich mit Hash und Katalogeintrag' {
        $dir = New-FakeStagedPackage '7zip' '24.09'
        $r = Publish-SWDistPackage -Path $dir
        $r.Sha256 | Should -Match '^[0-9A-F]{64}$'
        $pkg = Read-SWDistJson -Path (Join-Path $Share 'Repository/Packages/7zip/24.09-r1/package.json')
        $pkg.sha256 | Should -Be $r.Sha256
        (Read-SWDistJson -Path (Join-Path $Share 'Repository/Catalog/catalog.json')).packages[0].id | Should -Be '7zip'
        { Publish-SWDistPackage -Path $dir } | Should -Throw '*existiert bereits*'
        (Publish-SWDistPackage -Path $dir -Revision 2).Revision | Should -Be 2
    }
    It 'lehnt ungültige package.json ab' {
        $dir = New-FakeStagedPackage 'broken' '1.0'
        $p = Read-SWDistJson -Path (Join-Path $dir 'package.json')
        $p.detection = [pscustomobject]@{ type = 'MsiProductCode'; productCode = 'kein-guid' }
        Write-SWDistJson -Path (Join-Path $dir 'package.json') -InputObject $p
        { Publish-SWDistPackage -Path $dir } | Should -Throw '*productCode*'
    }
    It 'veröffentlicht ein eigenes Uninstall-Detection-Skript mit Hash' {
        $dir = New-FakeStagedPackage 'terminal' '1.0'
        $p = Read-SWDistJson -Path (Join-Path $dir 'package.json')
        $p.detection = [pscustomobject]@{ type = 'Script' }
        $p.uninstallDetection = [pscustomobject]@{ type = 'Script'; file = 'detect-uninstall.ps1' }
        Write-SWDistJson -Path (Join-Path $dir 'package.json') -InputObject $p
        Set-Content -Path (Join-Path $dir 'detect.ps1') -Value 'exit 1'
        { Publish-SWDistPackage -Path $dir 3>$null } | Should -Throw '*detect-uninstall.ps1 fehlt*'
        Set-Content -Path (Join-Path $dir 'detect-uninstall.ps1') -Value 'exit 0'
        Publish-SWDistPackage -Path $dir | Out-Null
        $target = Join-Path $Share 'Repository/Packages/terminal/1.0-r1'
        Join-Path $target 'detect.ps1' | Should -Exist
        Join-Path $target 'detect-uninstall.ps1' | Should -Exist
        $pub = Read-SWDistJson -Path (Join-Path $target 'package.json')
        $pub.uninstallDetection.sha256 | Should -Be (Get-FileHash -LiteralPath (Join-Path $target 'detect-uninstall.ps1') -Algorithm SHA256).Hash
        $pub.detection.sha256 | Should -Be (Get-FileHash -LiteralPath (Join-Path $target 'detect.ps1') -Algorithm SHA256).Hash
    }
    It 'prüft uninstallDetection wie detection' {
        $p = [pscustomobject]@{ id = 'x'; version = '1'; revision = 1; detection = [pscustomobject]@{ type = 'File'; path = 'C:\x.exe' }
            uninstallDetection = [pscustomobject]@{ type = 'UninstallEntry' } }
        @(Test-SWDistPackageDefinition -Package $p) | Should -Contain 'uninstallDetection.displayName oder uninstallDetection.displayNameRegex fehlt'
        $p.uninstallDetection = [pscustomobject]@{ type = 'Script'; file = '..\evil.ps1'; sha256 = 'x' }
        @(Test-SWDistPackageDefinition -Package $p) | Should -Contain 'uninstallDetection.file ist kein gültiger Skriptname'
        $p.uninstallDetection = [pscustomobject]@{ type = 'UninstallEntry'; displayNameRegex = '^X' }
        @(Test-SWDistPackageDefinition -Package $p) | Should -BeNullOrEmpty
    }
    It 'listet veröffentlichte Versionen' {
        @(Get-SWDistPackage -Id '7zip').Count | Should -Be 2
    }
}

Describe 'Zuweisungen und Vorschau' {
    BeforeAll {
        $script:ClientId = '0c6f0f5e-1111-4a6b-9c3d-000000000042'
        Write-SWDistJson -Path (Join-Path $Share "Inbox/register/$ClientId.json") -InputObject ([pscustomobject]@{ clientId = $ClientId; hostname = 'PC-0142'; model = 'Latitude'; chassis = 'Laptop' })
    }
    It 'verweigert Zuweisungen nicht veröffentlichter Pakete und unbekannter Kategorien' {
        { Add-SWDistAssignment -Package 'gibtsnicht' -Version '1.0' -Category 'Alle' -Intent Required } | Should -Throw '*nicht veröffentlicht*'
        { Add-SWDistAssignment -Package '7zip' -Version '24.09' -Category 'Nope' -Intent Required } | Should -Throw '*existiert nicht*'
    }
    It 'zeigt neue Clients an und übernimmt sie ins Register' {
        $pending = @(Get-SWDistPendingClient)
        $pending.Count | Should -Be 1
        $pending | Approve-SWDistClient -Ring 0 -Category Alle, Buchhaltung | Out-Null
        @(Get-SWDistPendingClient).Count | Should -Be 0
        (Get-SWDistClient -Hostname 'PC-0142').ring | Should -Be 0
    }
    It 'Vorschau zeigt Ring-Staffelung, Notbremse wirkt' {
        Add-SWDistAssignment -Package '7zip' -Version '24.09' -Revision 2 -Category 'Alle' -Intent Required -PublishedAt '2026-12-14' | Out-Null
        (Get-SWDistTargetPreview -Hostname 'PC-0142' -Date '2026-12-14').Desired[0].Version | Should -Be '24.09'

        Set-SWDistClient -Hostname 'PC-0142' -Ring 2 | Out-Null
        @((Get-SWDistTargetPreview -Hostname 'PC-0142' -Date '2026-12-15').Desired).Count | Should -Be 0
        @((Get-SWDistTargetPreview -Hostname 'PC-0142' -Date '2026-12-21').Desired).Count | Should -Be 1

        Suspend-SWDistAssignment -Package '7zip' -Version '24.09'
        @((Get-SWDistTargetPreview -Hostname 'PC-0142' -Date '2026-12-21').Desired).Count | Should -Be 0
        Resume-SWDistAssignment -Package '7zip' -Version '24.09'
        @((Get-SWDistTargetPreview -Hostname 'PC-0142' -Date '2026-12-21').Desired).Count | Should -Be 1
    }
    It 'Vorschau nutzt die gemeldeten Fakten des Clients (Chassis aus der Selbstanmeldung)' {
        (Get-SWDistTargetPreview -Hostname 'PC-0142').Identity.Categories | Should -Contain 'Notebooks'
        (Get-SWDistTargetPreview -Hostname 'PC-0142' -Chassis 'Desktop').Identity.Categories | Should -Not -Contain 'Notebooks'
    }
    It 'Set-SWDistAssignment zieht einen Ring vor und setzt die Deadline (Testplan B2)' {
        @((Get-SWDistTargetPreview -Hostname 'PC-0142' -Date '2026-12-15').Desired).Count | Should -Be 0
        Set-SWDistAssignment -Package '7zip' -Version '24.09' -Category 'Alle' -RingOverrides @{ 2 = '2026-12-15' } -Deadline '2026-12-31T18:00' | Out-Null
        $d = @((Get-SWDistTargetPreview -Hostname 'PC-0142' -Date '2026-12-15').Desired)
        $d.Count | Should -Be 1
        $d[0].Deadline | Should -Be ([datetime]'2026-12-31T18:00')
        Set-SWDistAssignment -Package '7zip' -Version '24.09' -Category 'Alle' -ClearRingOverrides -ClearDeadline | Out-Null
        $a = Get-SWDistAssignment -Package '7zip'
        $a.PSObject.Properties['ringOverrides'] | Should -BeNullOrEmpty
        $a.PSObject.Properties['deadline'] | Should -BeNullOrEmpty
        { Set-SWDistAssignment -Package 'gibtsnicht' -Category 'Alle' } | Should -Throw '*Keine passende*'
    }
    It 'Uninstall-Zuweisungen bekommen publishedAt und laufen über die Ringe' {
        $u = Add-SWDistAssignment -Package 'winrar' -Category 'Alle' -Intent Uninstall -PublishedAt '2026-12-14'
        $u.publishedAt | Should -Be '2026-12-14'
        $u.PSObject.Properties['immediate'] | Should -BeNullOrEmpty
        # PC-0142 steht in Ring 2 (delayDays 7)
        @((Get-SWDistTargetPreview -Hostname 'PC-0142' -Date '2026-12-15').Desired | Where-Object Id -eq 'winrar').Count | Should -Be 0
        ((Get-SWDistTargetPreview -Hostname 'PC-0142' -Date '2026-12-21').Desired | Where-Object Id -eq 'winrar').Intent | Should -Be 'Uninstall'
        Set-SWDistAssignment -Package 'winrar' -Category 'Alle' -Intent Uninstall -Immediate | Out-Null
        ((Get-SWDistTargetPreview -Hostname 'PC-0142' -Date '2026-12-15').Desired | Where-Object Id -eq 'winrar').Intent | Should -Be 'Uninstall'
        Suspend-SWDistAssignment -Package 'winrar'
        @((Get-SWDistTargetPreview -Hostname 'PC-0142' -Date '2026-12-15').Desired | Where-Object Id -eq 'winrar').Count | Should -Be 0
        Remove-SWDistAssignment -Package 'winrar' -Category 'Alle' | Out-Null
        { Add-SWDistAssignment -Package '7zip' -Version '24.09' -Category 'Alle' -Intent Available -Immediate } | Should -Throw '*nur für -Intent Uninstall*'
    }
    It 'sichert jede Config-Änderung in Admin\History' {
        @(Get-ChildItem (Join-Path $Share 'Admin/History') -Filter 'assignments_*.json').Count | Should -BeGreaterThan 1
    }
}

Describe 'PSADT-Konfiguration' {
    It 'setzt Toolkit.LogPath und MSI.LogPath, auch wenn der MSI-Abschnitt zuerst kommt (Aufbau wie PSADT 4.1)' {
        $cfg = Join-Path $Share 'config.psd1'
        Set-Content -Path $cfg -Value @(
            '@{', '    MSI = @{', "        LogPath = ''", "        LogPathNoAdminRights = ''", '    }',
            '    Toolkit = @{', "        LogPath = '`$envWinDir\Logs\Software'", "        LogPathNoAdminRights = '`$envProgramData\Logs\Software'", '    }', '}')
        InModuleScope SWDist.Admin -Parameters @{ F = $cfg } { Set-SWDistPsadtLogPath -ConfigFile $F | Should -Be 2 }
        $text = Get-Content $cfg -Raw -Encoding UTF8
        ([regex]::Matches($text, "(?m)^\s*LogPath = 'C:\\ProgramData\\SWDist\\Logs\\PSADT'")).Count | Should -Be 2
        $text | Should -Match ([regex]::Escape("LogPathNoAdminRights = '`$envProgramData\Logs\Software'"))
    }
}

Describe 'Reporting' {
    It 'wertet Statusdateien aus' {
        $status = [pscustomobject]@{
            clientId = 'abc'; hostname = 'PC-0142'; ring = 2; categories = @('Alle'); lastRun = (Get-Date).AddDays(-10).ToString('o')
            lastRunResult = 'PartialFailure'; registered = $true; pendingReboot = $false; agentVersion = '0.1.0'; os = @{ build = 26100 }
            packages = @(
                [pscustomobject]@{ id = '7zip'; version = '24.09'; state = 'Installed' },
                [pscustomobject]@{ id = 'datev'; version = '18.1'; state = 'Failed' }
            )
        }
        Write-SWDistJson -Path (Join-Path $Share 'Inbox/status/abc.json') -InputObject $status
        $s = Get-SWDistClientStatus
        $s.Failed | Should -Be 1
        $s.Installed | Should -Be 1
        @(Get-SWDistStaleClients -Days 7).Count | Should -Be 1
        (Get-SWDistPackageCompliance -Package '7zip').State | Should -Be 'Installed 24.09'
    }
}
