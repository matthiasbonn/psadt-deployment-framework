#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.3' }
# Feste Paketversionen aus dem Repo-Bestand ableiten und Veröffentlichungsreife prüfen.
BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '..\src\SWDist.Agent\SWDist.Agent.psd1') -Force
    Import-Module (Join-Path $PSScriptRoot '..\src\SWDist.Admin\SWDist.Admin.psd1') -Force
    $script:Work = Join-Path ([System.IO.Path]::GetTempPath()) ('SWDistPkgVer_' + [guid]::NewGuid().ToString('N'))
    New-Item -Path (Join-Path $Work 'notepadplusplus') -ItemType Directory -Force | Out-Null
    Copy-Item -LiteralPath (Join-Path $PSScriptRoot '..\packages\notepadplusplus\1.0.0') -Destination (Join-Path $Work 'notepadplusplus') -Recurse
    $script:Src = Join-Path $Work 'notepadplusplus/1.0.0'
    $script:Installer = Join-Path $Work 'npp.8.8.8.Installer.x64.exe'
    [System.IO.File]::WriteAllBytes($Installer, [byte[]](1, 2, 3, 4))
}
AfterAll { Remove-Item -LiteralPath $Work -Recurse -Force -ErrorAction SilentlyContinue }

Describe 'Test-SWDistPackageReadiness' {
    It 'meldet Current-Version, fehlende Mindestversion und fehlenden Installer' {
        $p = @(Test-SWDistPackageReadiness -Path $Src)
        $p.Count | Should -Be 3
        ($p -join ' ') | Should -Match "AppVersion 'Current'"
        ($p -join ' ') | Should -Match 'Mindestversion'
        ($p -join ' ') | Should -Match 'npp.x64.Installer.exe fehlt'
    }
}

Describe 'New-SWDistPackageVersion' {
    BeforeAll { $script:New = (New-SWDistPackageVersion -Path $Src -InstallerPath $Installer -Version '8.8.8').FullName }
    It 'legt packages\<id>\<version> an und lässt die Vorlage unverändert' {
        Split-Path $New -Leaf | Should -Be '8.8.8'
        (Read-SWDistJson -Path (Join-Path $Src 'package.json')).version | Should -Be '1.0.0'
    }
    It 'setzt Version, Revision und Installer-Herkunft in package.json' {
        $j = Read-SWDistJson -Path (Join-Path $New 'package.json')
        $j.version | Should -Be '8.8.8'
        $j.revision | Should -Be 1
        $j.origin.installerOriginalName | Should -Be 'npp.8.8.8.Installer.x64.exe'
        $j.origin.installerSha256 | Should -Match '^[0-9A-F]{64}$'
    }
    It 'legt den Installer unter dem Namen ab, den das Skript erwartet' {
        Join-Path $New 'Source/Files/npp.x64.Installer.exe' | Should -Exist
    }
    It 'setzt AppVersion im PSADT-Skript und die Mindestversion in detect.ps1 (BOM bleibt)' {
        [System.IO.File]::ReadAllText((Join-Path $New 'Source/Invoke-AppDeployToolkit.ps1')) | Should -Match "AppVersion = '8.8.8'"
        $detect = Join-Path $New 'detect.ps1'
        [System.IO.File]::ReadAllText($detect) | Should -Match "\`$minimumVersion = '8.8.8'"
        ([System.IO.File]::ReadAllBytes($detect) | Select-Object -First 3) -join ',' | Should -Be '239,187,191'
    }
    It 'ist danach veröffentlichungsbereit' {
        @(Test-SWDistPackageReadiness -Path $New).Count | Should -Be 0
    }
    It 'überschreibt keine vorhandene Version' {
        { New-SWDistPackageVersion -Path $Src -Version '8.8.8' } | Should -Throw '*existiert bereits*'
    }
}
