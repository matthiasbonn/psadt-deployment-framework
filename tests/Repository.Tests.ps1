#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.3' }
# Konsistenz des Repositorys: Paketbestand, Bootstrap, Dateikodierung (PS 5.1 braucht BOM für Umlaute).
BeforeDiscovery {
    $root = Join-Path $PSScriptRoot '..'
    $script:Packages = @(Get-ChildItem -Path (Join-Path $root 'packages') -Directory | ForEach-Object { Get-ChildItem -LiteralPath $_.FullName -Directory } |
        ForEach-Object { @{ Name = "$($_.Parent.Name)/$($_.Name)"; Path = $_.FullName } })
    $script:CodeFiles = @(foreach ($d in @('src', 'setup', 'tests')) {
        Get-ChildItem -Path (Join-Path $root $d) -Recurse -File -Include *.ps1, *.psm1, *.psd1 | Where-Object { $_.FullName -notmatch '[\\/]fixtures[\\/]' } |
            ForEach-Object { @{ Name = $_.FullName.Substring((Resolve-Path $root).Path.Length + 1); Path = $_.FullName } }
    })
}
BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '..\src\SWDist.Agent\SWDist.Agent.psd1') -Force
    Import-Module (Join-Path $PSScriptRoot '..\src\SWDist.Admin\SWDist.Admin.psd1') -Force
    $script:Bootstraps = @(Get-ChildItem -Path (Join-Path $PSScriptRoot '..\bootstrap') -Directory | ForEach-Object Name)
    # Bekannte Vorlagen ohne feste Version (siehe packages/README.md): erst mit New-SWDistPackageVersion veröffentlichbar.
    $script:CurrentTemplates = @('bitwardendesktop', 'everything', 'microsoftpowertoys', 'notepadplusplus', 'sysinternalssuite',
        'visualstudiocode', 'windowsterminal', 'googlechromeenterprise', 'mozillafirefoxesr')
}

Describe 'Paket <Name>' -ForEach $Packages {
    BeforeAll { $script:Pkg = Read-SWDistJson -Path (Join-Path $Path 'package.json') }
    It 'package.json ist gültig und passt zum Ordner' {
        $p = $Pkg.PSObject.Copy()
        if ($p.detection.type -eq 'Script') { $p.detection = [pscustomobject]@{ type = 'Script'; sha256 = 'x' } }
        if ($p.uninstallDetection.type -eq 'Script') { $p.uninstallDetection = [pscustomobject]@{ type = 'Script'; file = $p.uninstallDetection.file; sha256 = 'x' } }
        @(Test-SWDistPackageDefinition -Package $p) | Should -BeNullOrEmpty
        $p.id | Should -Be (Split-Path (Split-Path $Path -Parent) -Leaf)
        $p.version | Should -Be (Split-Path $Path -Leaf)
    }
    It 'hat eine uninstallDetection, die jede Version erkennt' {
        # Ohne eigene Regel prüft eine Uninstall-Zuweisung mit detect.ps1, und das erkennt Versionen unter der
        # Mindestversion nicht: diese blieben installiert. Deshalb hat jedes Paket eine versionsfreie Regel.
        $u = $Pkg.uninstallDetection
        $u | Should -Not -BeNullOrEmpty
        $u.PSObject.Properties.Name | Should -Not -Contain 'version'
        $u.PSObject.Properties.Name | Should -Not -Contain 'minVersion'
        if ($u.type -eq 'Script') { Join-Path $Path $u.file | Should -Exist }
    }
    It 'verweist auf einen Bootstrap aus bootstrap/' {
        $Bootstraps | Should -Contain $Pkg.bootstrap.id
    }
    It 'hat PSADT-Skript und detect.ps1' {
        Join-Path $Path 'Source/Invoke-AppDeployToolkit.ps1' | Should -Exist
        if ($Pkg.detection.type -eq 'Script') { Join-Path $Path 'detect.ps1' | Should -Exist }
    }
    It 'hat eine feste Version (oder ist eine bekannte Vorlage)' {
        $text = [System.IO.File]::ReadAllText((Join-Path $Path 'Source/Invoke-AppDeployToolkit.ps1'))
        if ($text -match "AppVersion\s*=\s*'Current'") { $CurrentTemplates | Should -Contain $Pkg.id }
    }
    It 'origin.installerFile ist der Installer, den das PSADT-Skript aufruft' {
        # Test-SWDistPackageReadiness und New-SWDistPackageVersion legen den Installer unter diesem Namen ab.
        $name = [string]$Pkg.origin.installerFile
        if (-not $name) { return }
        $text = [System.IO.File]::ReadAllText((Join-Path $Path 'Source/Invoke-AppDeployToolkit.ps1'))
        $text.Contains($name) | Should -BeTrue -Because "Source/Files/$name muss zum Skript passen"
    }
    It 'PSADT-Skript und detect.ps1 sind fehlerfrei parsebar' {
        foreach ($f in @('Source/Invoke-AppDeployToolkit.ps1', 'detect.ps1', 'detect-uninstall.ps1')) {
            $file = Join-Path $Path $f
            if (-not (Test-Path $file)) { continue }
            $errors = $null
            [System.Management.Automation.Language.Parser]::ParseFile($file, [ref]$null, [ref]$errors) | Out-Null
            @($errors).Count | Should -Be 0 -Because $f
        }
    }
}

Describe 'Dateikodierung <Name>' -ForEach $CodeFiles {
    It 'ist UTF-8 mit BOM, wenn Nicht-ASCII-Zeichen vorkommen (sonst liest PS 5.1 Umlaute falsch)' {
        $bytes = [System.IO.File]::ReadAllBytes($Path)
        $hasBom = $bytes.Length -ge 3 -and $bytes[0] -eq 239 -and $bytes[1] -eq 187 -and $bytes[2] -eq 191
        $nonAscii = @($bytes | Where-Object { $_ -gt 127 }).Count -gt 0
        if ($nonAscii) { $hasBom | Should -BeTrue }
    }
}
