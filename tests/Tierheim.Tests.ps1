#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.3' }
# Übernahme aus dem Tierheim-Framework (echte Beispielpakete unter fixtures\Tierheim, ohne Installer-Binaries),
# zentraler PSADT-Bootstrap im Agent-Cache, Client-Pins/Blocklisten, Preflight und HTML-Bericht.
BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '..\src\SWDist.Agent\SWDist.Agent.psd1') -Force
    Import-Module (Join-Path $PSScriptRoot '..\src\SWDist.Admin\SWDist.Admin.psd1') -Force
    $script:Base  = Join-Path ([System.IO.Path]::GetTempPath()) ('SWDistTierheim_' + [guid]::NewGuid().ToString('N'))
    $script:Share = Join-Path $Base 'share'
    $script:Repo  = Join-Path $Base 'tierheim'
    Copy-Item -Path (Join-Path $PSScriptRoot 'fixtures/Tierheim') -Destination $Repo -Recurse
    # Installer simulieren (Binaries liegen nicht in Git)
    Set-Content -Path (Join-Path $Repo '12-Tierheim/GIMP/1.0.0/Files/gimp-3.2.4-setup.exe') -Value 'fake installer'
    Set-Content -Path (Join-Path $Repo '00-Baseline/7ZIP/1.0.0/Files/7z2501-x64.msi') -Value 'fake msi'
    # Bootstrap-Scaffold wie Framework\Bootstrap\PackageScaffold
    $script:Scaffold = Join-Path $Base 'scaffold'
    New-Item -Path (Join-Path $Scaffold 'PSAppDeployToolkit') -ItemType Directory -Force | Out-Null
    Set-Content -Path (Join-Path $Scaffold 'PSAppDeployToolkit/PSAppDeployToolkit.psd1') -Value "@{ ModuleVersion = '4.1.8' }"
    New-Item -Path (Join-Path $Scaffold 'Config') -ItemType Directory -Force | Out-Null
    Set-Content -Path (Join-Path $Scaffold 'Config/config.psd1') -Value '@{}'
    Set-Content -Path (Join-Path $Scaffold 'Invoke-AppDeployToolkit.exe') -Value 'exe'
    Set-Content -Path (Join-Path $Scaffold 'Invoke-AppDeployToolkit.ps1') -Value '# Vorlage, darf nicht ins Paket'

    Initialize-SWDistRepository -Path $Share
    Set-SWDistShare -Path $Share
}
AfterAll {
    Remove-Item -LiteralPath $Base -Recurse -Force -ErrorAction SilentlyContinue
}

Describe 'Zentraler PSADT-Bootstrap' {
    It 'veröffentlicht den Bootstrap unveränderlich mit Hash und PSADT-Version' {
        $b = Publish-SWDistBootstrap -Path $Scaffold -Id 'psadt-4.1.8'
        $b.sha256 | Should -Match '^[0-9A-F]{64}$'
        $b.psadtVersion | Should -Be '4.1.8'
        $b.contents | Should -Not -Contain 'Invoke-AppDeployToolkit.ps1'
        { Publish-SWDistBootstrap -Path $Scaffold -Id 'psadt-4.1.8' } | Should -Throw '*existiert bereits*'
        @(Get-SWDistBootstrap).Count | Should -Be 1
    }
}

Describe 'Tierheim-Pakete übernehmen' {
    It 'konvertiert GIMP mit Script-Detection, Katalogdaten und Herkunft' {
        $r = ConvertFrom-SWDistTierheimPackage -Path (Join-Path $Repo '12-Tierheim/GIMP/1.0.0') -Bootstrap 'psadt-4.1.8' 3>$null
        $r.Id | Should -Be 'gimp'
        $r.Version | Should -Be '3.2.4'
        $r.Warnings.Count | Should -Be 0
        $pkg = Read-SWDistJson -Path (Join-Path $r.Path 'package.json')
        $pkg.detection.type | Should -Be 'Script'
        $pkg.install.deployMode | Should -Be 'Silent'
        $pkg.catalog.visible | Should -BeTrue
        $pkg.catalog.category | Should -Be 'Tierheim'
        $pkg.origin.packageVersion | Should -Be '1.0.0'
        Join-Path $r.Path 'detect.ps1' | Should -Exist
        Join-Path $r.Path 'Source/Files/gimp-3.2.4-setup.exe' | Should -Exist
        Join-Path $r.Path 'Source/Files/Add Setup Files Here.txt' | Should -Not -Exist
    }
    It 'meldet Widersprüche im Paket (7-Zip: Installer und Detection passen nicht zu package.json.txt)' {
        $r = ConvertFrom-SWDistTierheimPackage -Path (Join-Path $Repo '00-Baseline/7ZIP/1.0.0') 3>$null
        $r.Version | Should -Be '23.01'
        ($r.Warnings -join ' ') | Should -Match '7z2301-x64.msi.*fehlt.*7z2501-x64.msi'
        ($r.Warnings -join ' ') | Should -Match 'erwartet Version 25.01'
        ($r.Warnings -join ' ') | Should -Match '-Bootstrap'
    }
    It 'blendet Konfigurationspakete im Katalog aus und übersetzt Abhängigkeiten von Rollen' {
        $r = ConvertFrom-SWDistTierheimRepository -RepositoryRoot $Repo -Area '02-*', '10-*' 3>$null
        @($r).Count | Should -Be 2
        $lock = Read-SWDistJson -Path (Join-Path ($r | Where-Object Id -eq 'clientconfig-screenlock').Path 'package.json')
        $lock.catalog.visible | Should -BeFalse
        $role = Read-SWDistJson -Path (Join-Path ($r | Where-Object Id -eq 'role-laptop').Path 'package.json')
        $role.dependencies | Should -Contain 'clientconfig-bitlocker-local'
        $role.dependencies | Should -Contain 'pclouddrive'
        ($r | Where-Object Id -eq 'role-laptop').Warnings -join ' ' | Should -Match 'Rollen-Bündel'
    }
    It 'veröffentlicht ein konvertiertes Paket mit Bootstrap-Verweis und Detection-Hash' {
        $p = Publish-SWDistPackage -Path (Join-Path $Share 'Admin/Staging/gimp/3.2.4')
        $pkg = Read-SWDistJson -Path (Join-Path $p.Path 'package.json')
        $pkg.bootstrap.id | Should -Be 'psadt-4.1.8'
        $pkg.bootstrap.sha256 | Should -Be (Get-SWDistBootstrap).sha256
        $pkg.psadtVersion | Should -Be '4.1.8'
        $pkg.detection.sha256 | Should -Match '^[0-9A-F]{64}$'
        Join-Path $p.Path 'detect.ps1' | Should -Exist
    }
    It 'verweigert die Veröffentlichung ohne Toolkit und ohne Bootstrap' {
        { Publish-SWDistPackage -Path (Join-Path $Share 'Admin/Staging/7zip/23.01') } | Should -Throw '*-Bootstrap*'
    }
}

Describe 'Agent-Cache mit Bootstrap' {
    It 'ergänzt den Bootstrap, Paketdateien haben Vorrang' {
        $pkgDir = Join-Path $Share 'Repository/Packages/gimp/3.2.4-r1'
        $pkg = Read-SWDistJson -Path (Join-Path $pkgDir 'package.json')
        $cache = Join-Path $Base 'cache'
        $boot = Join-Path $Share 'Repository/Bootstrap'
        $path = InModuleScope SWDist.Agent -Parameters @{ P = $pkg; D = $pkgDir; C = $cache; B = $boot } {
            Get-SWDistPackageCache -Package $P -RepositoryPackageDir $D -CacheRoot $C -BootstrapRoot $B
        }
        Join-Path $path 'PSAppDeployToolkit/PSAppDeployToolkit.psd1' | Should -Exist
        Join-Path $path 'Invoke-AppDeployToolkit.exe' | Should -Exist
        Join-Path $path 'Files/gimp-3.2.4-setup.exe' | Should -Exist
        Get-Content (Join-Path $path 'Invoke-AppDeployToolkit.ps1') -Raw -Encoding UTF8 | Should -Match 'GIMP'
        "$path.tmp" | Should -Not -Exist
    }
    It 'verweigert einen manipulierten Bootstrap' {
        $pkgDir = Join-Path $Share 'Repository/Packages/gimp/3.2.4-r1'
        $pkg = Read-SWDistJson -Path (Join-Path $pkgDir 'package.json')
        $pkg.bootstrap.sha256 = ('0' * 64)
        $cache = Join-Path $Base 'cache2'
        $boot = Join-Path $Share 'Repository/Bootstrap'
        { InModuleScope SWDist.Agent -Parameters @{ P = $pkg; D = $pkgDir; C = $cache; B = $boot } {
            Get-SWDistPackageCache -Package $P -RepositoryPackageDir $D -CacheRoot $C -BootstrapRoot $B } } | Should -Throw '*SHA-256*'
    }
}

Describe 'Tierheim-Katalog übernehmen' {
    It 'legt Gruppen als Kategorien und Ring-Versionen als Zuweisungen an, überspringt Unveröffentlichtes' {
        $r = Import-SWDistTierheimCatalog -CatalogPath (Join-Path $Repo '12-Tierheim/Framework/Config/catalog.json') -PackageRoot (Join-Path $Repo '12-Tierheim') 3>$null
        $r.NewAssignments | Should -Be 1
        $r.NewCategories | Should -Be 1
        ($r.Notes -join ' ') | Should -Match 'nicht veröffentlicht'
        $a = Get-SWDistAssignment -Package gimp
        $a.category | Should -Be 'tierheim-standard'
        $a.PSObject.Properties['publishedAt'] | Should -BeNullOrEmpty
        @($a.ringOverrides.PSObject.Properties.Name) | Should -Be @('0', '1', '2')
        { Import-SWDistTierheimCatalog -CatalogPath (Join-Path $Repo '12-Tierheim/Framework/Config/catalog.json') -PackageRoot (Join-Path $Repo '12-Tierheim') 3>$null } | Should -Not -Throw
        @(Get-SWDistAssignment -Package gimp).Count | Should -Be 1
    }
    It 'gibt die Version nur den Ringen aus dem Katalog frei (Ring 3 bekommt nichts)' {
        $cid = '22222222-bbbb-4bbb-8bbb-000000000001'
        Approve-SWDistClient -ClientId $cid -Hostname 'TH-PC-01' -Ring 1 -Category Alle, tierheim-standard | Out-Null
        @((Get-SWDistTargetPreview -Hostname 'TH-PC-01').Desired | Where-Object Id -eq 'gimp').Count | Should -Be 1
        Set-SWDistClient -Hostname 'TH-PC-01' -Ring 3 | Out-Null
        @((Get-SWDistTargetPreview -Hostname 'TH-PC-01').Desired | Where-Object Id -eq 'gimp').Count | Should -Be 0
    }
    It 'übersetzt eine Tierheim-client.json' {
        $m = Get-SWDistTierheimClientMapping -Path (Join-Path $Repo '12-Tierheim/Framework/Config/client.sample.json')
        $m.Ring | Should -Be 1
        $m.Categories | Should -Contain 'tierheim-office'
        $m.Tags | Should -Be @('office-pc')
    }
}

Describe 'Client-Pins und Blocklisten' {
    It 'Pin wählt die Version unabhängig vom Ring, Block schließt aus' {
        Set-SWDistClient -Hostname 'TH-PC-01' -Pin @{ gimp = '3.2.4' } | Out-Null
        $d = (Get-SWDistTargetPreview -Hostname 'TH-PC-01').Desired | Where-Object Id -eq 'gimp'
        $d.Version | Should -Be '3.2.4'
        $d.Reason | Should -Match 'Client-Pin'
        Set-SWDistClient -Hostname 'TH-PC-01' -Block gimp | Out-Null
        ((Get-SWDistTargetPreview -Hostname 'TH-PC-01').Desired | Where-Object Id -eq 'gimp').Intent | Should -Be 'Excluded'
        Set-SWDistClient -Hostname 'TH-PC-01' -Unblock gimp -RemovePin gimp | Out-Null
        $c = Get-SWDistClient -Hostname 'TH-PC-01'
        $c.PSObject.Properties['pins'] | Should -BeNullOrEmpty
        $c.PSObject.Properties['blockedPackages'] | Should -BeNullOrEmpty
    }
    It 'Pin respektiert die Notbremse' {
        Set-SWDistClient -Hostname 'TH-PC-01' -Pin @{ gimp = '3.2.4' } | Out-Null
        Suspend-SWDistAssignment -Package gimp
        @((Get-SWDistTargetPreview -Hostname 'TH-PC-01').Desired | Where-Object Id -eq 'gimp').Count | Should -Be 0
        Resume-SWDistAssignment -Package gimp
    }
}

Describe 'Preflight' {
    It 'Akku und ausstehender Neustart sind vorübergehend, OS-Build nicht' {
        InModuleScope SWDist.Agent {
            Mock Test-SWDistOnACPower { $false }
            Mock Test-SWDistPendingReboot { $true }
            $facts = [pscustomobject]@{ OsBuild = 26100; Is64Bit = $true }
            $r = Test-SWDistRequirements -Package ([pscustomobject]@{ requirements = [pscustomobject]@{ requireACPower = $true } }) -Facts $facts
            $r.Transient | Should -BeTrue
            $r.Reason | Should -Match 'Akku'
            (Test-SWDistRequirements -Package ([pscustomobject]@{ requirements = [pscustomobject]@{ requireNoPendingReboot = $true } }) -Facts $facts).Transient | Should -BeTrue
            $r = Test-SWDistRequirements -Package ([pscustomobject]@{ requirements = [pscustomobject]@{ minOsBuild = 30000 } }) -Facts $facts
            $r.Transient | Should -BeFalse
            Test-SWDistRequirements -Package ([pscustomobject]@{ requirements = [pscustomobject]@{ architecture = @('x64') } }) -Facts $facts | Should -BeNullOrEmpty
        }
    }
}

Describe 'HTML-Statusbericht' {
    It 'zeigt Clients, Paketstände und Probleme' {
        $status = [pscustomobject]@{
            clientId = 'c1'; hostname = 'TH-PC-<01>'; ring = 1; categories = @('Alle'); lastRun = (Get-Date).ToString('o')
            lastRunResult = 'PartialFailure'; registered = $true; pendingReboot = $true; agentVersion = '0.3.0'; os = @{ build = 26100 }
            packages = @(
                [pscustomobject]@{ id = 'gimp'; version = '3.2.4'; state = 'Installed' },
                [pscustomobject]@{ id = 'vlc'; version = '3.0.23'; state = 'Failed'; exitCode = 60001; attempts = 2; lastError = 'x' }
            )
        }
        Write-SWDistJson -Path (Join-Path $Share 'Inbox/status/c1.json') -InputObject $status
        $f = New-SWDistStatusReport -Path (Join-Path $Base 'report.html')
        $html = Get-Content $f.FullName -Raw -Encoding UTF8
        $html | Should -Match 'TH-PC-&lt;01&gt;'
        $html | Should -Match 'vlc 3.0.23 fehlgeschlagen'
        $html | Should -Match 's-Failed'
    }
}
