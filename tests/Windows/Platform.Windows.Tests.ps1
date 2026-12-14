#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.3' }
# Windows-Teile ohne Mocks: Fakten (CIM), Detection (Registry, Datei, Skript), DPAPI, ZIP-Cache mit echtem PSADT-Bootstrap,
# PSADT-Aufruf und SWDIST_NODEFER. Läuft unter Windows PowerShell 5.1 und pwsh 7, ohne Adminrechte (nur HKCU).
# Unter Linux/macOS werden die Tests übersprungen.
BeforeDiscovery {
    $script:NotWindows = -not ($PSVersionTable.PSEdition -eq 'Desktop' -or $IsWindows)
}
BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '..\..\src\SWDist.Agent\SWDist.Agent.psd1') -Force
    Import-Module (Join-Path $PSScriptRoot '..\..\src\SWDist.Admin\SWDist.Admin.psd1') -Force
    $script:Base = Join-Path ([System.IO.Path]::GetTempPath()) ('SWDistWin_' + [guid]::NewGuid().ToString('N'))
    New-Item -Path $Base -ItemType Directory -Force | Out-Null
    $script:RepoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
}
AfterAll {
    Remove-Item -LiteralPath $Base -Recurse -Force -ErrorAction SilentlyContinue
    Remove-Item -Path 'HKCU:\Software\SWDistPesterTest' -Recurse -Force -ErrorAction SilentlyContinue
}

Describe 'Windows-Plattform' -Tag 'Windows' -Skip:$NotWindows {
    It 'Get-SWDistFacts liefert Hostname, Build und Gehäusetyp' {
        $f = InModuleScope SWDist.Agent { Get-SWDistFacts }
        $f.Hostname | Should -Be $env:COMPUTERNAME
        $f.OsBuild | Should -BeGreaterThan 10000
        $f.Chassis | Should -BeIn @('Desktop', 'Laptop', 'Virtual')
    }
    It 'Detection Registry: Exists, Equals und VersionAtLeast' {
        New-Item -Path 'HKCU:\Software\SWDistPesterTest' -Force | Out-Null
        Set-ItemProperty -Path 'HKCU:\Software\SWDistPesterTest' -Name Version -Value '2.10.1'
        InModuleScope SWDist.Agent {
            $base = @{ type = 'Registry'; key = 'HKCU:\Software\SWDistPesterTest'; valueName = 'Version' }
            Test-SWDistDetection -Detection ([pscustomobject]($base + @{ operator = 'Exists' })) | Should -BeTrue
            Test-SWDistDetection -Detection ([pscustomobject]($base + @{ operator = 'Equals'; value = '2.10.1' })) | Should -BeTrue
            Test-SWDistDetection -Detection ([pscustomobject]($base + @{ operator = 'VersionAtLeast'; value = '2.9' })) | Should -BeTrue
            Test-SWDistDetection -Detection ([pscustomobject]($base + @{ operator = 'VersionAtLeast'; value = '2.11' })) | Should -BeFalse
        }
    }
    It 'Detection File liest die Dateiversion' {
        InModuleScope SWDist.Agent {
            $d = [pscustomobject]@{ type = 'File'; path = '%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe'; minVersion = '6.0' }
            Test-SWDistDetection -Detection $d | Should -BeTrue
        }
    }
    It 'Detection Script startet Windows PowerShell 5.1 und wertet den Exit-Code aus' {
        $ok = Join-Path $Base 'ok.ps1'; Set-Content -Path $ok -Value 'exit 0'
        $no = Join-Path $Base 'no.ps1'; Set-Content -Path $no -Value 'if ($PSVersionTable.PSVersion.Major -ne 5) { exit 2 }; exit 1'
        InModuleScope SWDist.Agent -Parameters @{ Ok = $ok; No = $no } {
            param($Ok, $No)
            Test-SWDistDetection -Detection ([pscustomobject]@{ type = 'Script' }) -ScriptPath $Ok | Should -BeTrue
            Test-SWDistDetection -Detection ([pscustomobject]@{ type = 'Script' }) -ScriptPath $No | Should -BeFalse
        }
    }
    It 'DPAPI: Anmeldedatei wie Install-SWDistAgent schreibt, Agent liest' {
        Add-Type -AssemblyName System.Security
        $entropy = [System.Text.Encoding]::UTF8.GetBytes('SWDist.Share.v1')
        $p = [System.Security.Cryptography.ProtectedData]::Protect([System.Text.Encoding]::UTF8.GetBytes('Geheim-äöü'), $entropy, [System.Security.Cryptography.DataProtectionScope]::LocalMachine)
        $file = Join-Path $Base 'share.cred'
        [pscustomobject]@{ userName = 'FS01\swdist-client'; protected = [Convert]::ToBase64String($p) } | ConvertTo-Json | Set-Content -Path $file -Encoding UTF8
        $c = InModuleScope SWDist.Agent -Parameters @{ F = $file } { param($F) Unprotect-SWDistSecret -Path $F }
        $c.UserName | Should -Be 'FS01\swdist-client'
        $c.Password | Should -Be 'Geheim-äöü'
    }
    It 'Test-SWDistPendingReboot und Test-SWDistOnACPower liefern bool' {
        InModuleScope SWDist.Agent { Test-SWDistPendingReboot } | Should -BeOfType [bool]
        InModuleScope SWDist.Agent { Test-SWDistOnACPower } | Should -BeOfType [bool]
    }
}

Describe 'Paket-Cache mit echtem PSADT-Bootstrap' -Tag 'Windows' -Skip:$NotWindows {
    BeforeAll {
        $script:Share = Join-Path $Base 'share'
        Initialize-SWDistRepository -Path $Share
        Set-SWDistShare -Path $Share
        $boot = Publish-SWDistBootstrap -Path (Join-Path $RepoRoot 'bootstrap\psadt-4.1.8') -Id psadt-4.1.8
        $work = Join-Path $Base 'pkg'
        Copy-Item -LiteralPath (Join-Path $RepoRoot 'tests\fixtures\E2E\swdist-e2e\1.0') -Destination $work -Recurse
        $script:Pub = Publish-SWDistPackage -Path $work
        $script:Pkg = Read-SWDistJson -Path (Join-Path $Pub.Path 'package.json')
        $script:Boot = $boot
    }
    It 'Bootstrap meldet PSADT 4.1.8' { $Boot.psadtVersion | Should -Be '4.1.8' }
    It 'entpackt das Paket, prüft SHA-256 und ergänzt den Bootstrap' {
        $dir = InModuleScope SWDist.Agent -Parameters @{ P = $Pkg; R = $Pub.Path; C = (Join-Path $Base 'cache'); B = (Join-Path $Share 'Repository\Bootstrap') } {
            param($P, $R, $C, $B) Get-SWDistPackageCache -Package $P -RepositoryPackageDir $R -CacheRoot $C -BootstrapRoot $B
        }
        Join-Path $dir 'Invoke-AppDeployToolkit.ps1' | Should -Exist
        Join-Path $dir 'Invoke-AppDeployToolkit.exe' | Should -Exist
        Join-Path $dir 'PSAppDeployToolkit\PSAppDeployToolkit.psd1' | Should -Exist
        (Import-PowerShellDataFile (Join-Path $dir 'PSAppDeployToolkit\PSAppDeployToolkit.psd1')).ModuleVersion | Should -Be '4.1.8'
    }
    It 'verwirft ein manipuliertes package.zip' {
        $bad = $Pkg.PSObject.Copy(); $bad.sha256 = ('0' * 64)
        { InModuleScope SWDist.Agent -Parameters @{ P = $bad; R = $Pub.Path; C = (Join-Path $Base 'cache2'); B = (Join-Path $Share 'Repository\Bootstrap') } {
            param($P, $R, $C, $B) Get-SWDistPackageCache -Package $P -RepositoryPackageDir $R -CacheRoot $C -BootstrapRoot $B } } | Should -Throw '*SHA-256*'
    }
}

Describe 'PSADT-Aufruf' -Tag 'Windows' -Skip:$NotWindows {
    It 'liefert den Exit-Code des Pakets und setzt SWDIST_NODEFER nur bei Bedarf' {
        $pkg = Join-Path $Base 'fakepsadt'
        New-Item -Path $pkg -ItemType Directory -Force | Out-Null
        $out = Join-Path $Base 'nodefer.txt'
        Set-Content -Path (Join-Path $pkg 'Invoke-AppDeployToolkit.ps1') -Value "param(`$DeploymentType, `$DeployMode); Set-Content -Path '$out' -Value (`"`$DeploymentType/`$DeployMode/`" + `$env:SWDIST_NODEFER); exit 3010"
        $code = InModuleScope SWDist.Agent -Parameters @{ P = $pkg } { param($P) Invoke-SWDistPsadt -PackagePath $P -DeploymentType Install -DeployMode Silent -NoDefer -TimeoutMinutes 2 }
        $code | Should -Be 3010
        (Get-Content $out) | Should -Be 'Install/Silent/1'
        $null = InModuleScope SWDist.Agent -Parameters @{ P = $pkg } { param($P) Invoke-SWDistPsadt -PackagePath $P -DeploymentType Uninstall -DeployMode Silent -TimeoutMinutes 2 }
        (Get-Content $out) | Should -Be 'Uninstall/Silent/'
        [Environment]::GetEnvironmentVariable('SWDIST_NODEFER', 'Process') | Should -BeNullOrEmpty
    }
}
