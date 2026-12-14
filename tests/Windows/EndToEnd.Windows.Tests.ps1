#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.3' }
# Ende-zu-Ende ohne Mocks: Share (lokaler Ordner), Signierung (Enforce), PSADT-4.1.8-Bootstrap, echtes Testpaket,
# kompletter Agent-Lauf mit Installation, Wiederholungslauf, Deinstallation und Manipulationsversuch.
#
# Verändert die Maschine (HKLM:\SOFTWARE\SWDist, HKLM:\SOFTWARE\SWDistE2E) und braucht Adminrechte.
# Läuft deshalb nur, wenn SWDIST_E2E=1 gesetzt ist: in der CI (windows-latest) oder in einer Test-VM.
BeforeDiscovery {
    $isWin = $PSVersionTable.PSEdition -eq 'Desktop' -or $IsWindows
    $isAdmin = $false
    if ($isWin) { $isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator) }
    $script:SkipE2E = -not ($isWin -and $isAdmin -and $env:SWDIST_E2E -eq '1')
}
BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '..\..\src\SWDist.Agent\SWDist.Agent.psd1') -Force
    Import-Module (Join-Path $PSScriptRoot '..\..\src\SWDist.Admin\SWDist.Admin.psd1') -Force
    $script:RepoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
    $base = if ($env:SWDIST_E2E_SHARE) { $env:SWDIST_E2E_SHARE } else { Join-Path ([System.IO.Path]::GetTempPath()) ('SWDistE2E_' + [guid]::NewGuid().ToString('N')) }
    $script:Share = Join-Path $base 'share'
    $script:Root  = Join-Path ([System.IO.Path]::GetTempPath()) ('SWDistE2EClient_' + [guid]::NewGuid().ToString('N'))
    $script:RegRoot = 'HKLM:\SOFTWARE\SWDist'
    $script:OldClientId = (Get-ItemProperty -Path $RegRoot -Name ClientId -ErrorAction SilentlyContinue).ClientId
    $script:ClientId = if ($OldClientId) { $OldClientId } else { [guid]::NewGuid().ToString() }
    if (-not (Test-Path $RegRoot)) { New-Item -Path $RegRoot -Force | Out-Null }
    Set-ItemProperty -Path $RegRoot -Name ClientId -Value $ClientId
    Remove-Item -Path 'HKLM:\SOFTWARE\SWDistE2E' -Recurse -Force -ErrorAction SilentlyContinue

    # Signaturzertifikat nur im Speicher
    $rsa = [System.Security.Cryptography.RSA]::Create(3072)
    $req = New-Object System.Security.Cryptography.X509Certificates.CertificateRequest -ArgumentList 'CN=SWDist E2E', $rsa,
        ([System.Security.Cryptography.HashAlgorithmName]::SHA256), ([System.Security.Cryptography.RSASignaturePadding]::Pkcs1)
    $script:Cert = $req.CreateSelfSigned([datetimeoffset]::Now.AddDays(-1), [datetimeoffset]::Now.AddDays(1))

    Initialize-SWDistRepository -Path $Share
    Set-SWDistShare -Path $Share
    # Kein Wartungsfenster (jederzeit installieren) und kein automatischer Neustart auf dem Testrechner.
    $fw = Read-SWDistJson -Path (Join-Path $Share 'Repository\Config\framework.json')
    $fw.maintenanceWindows = @()
    $fw.reboot = [pscustomobject]@{ automatic = $false }
    Write-SWDistJson -Path (Join-Path $Share 'Repository\Config\framework.json') -InputObject $fw
    Set-SWDistSigningCertificate -Certificate $Cert | Out-Null
    Enable-SWDistSigning -Thumbprint $Cert.Thumbprint 6>$null

    Publish-SWDistBootstrap -Path (Join-Path $RepoRoot 'bootstrap\psadt-4.1.8') -Id psadt-4.1.8 | Out-Null
    $work = Join-Path $base 'staging\swdist-e2e'
    Copy-Item -LiteralPath (Join-Path $RepoRoot 'tests\fixtures\E2E\swdist-e2e\1.0') -Destination $work -Recurse
    Publish-SWDistPackage -Path $work | Out-Null

    Write-SWDistJson -Path (Join-Path $Share "Inbox\register\$ClientId.json") -InputObject ([pscustomobject]@{ clientId = $ClientId; hostname = $env:COMPUTERNAME })
    Approve-SWDistClient -ClientId $ClientId -Ring 0 -Category Alle | Out-Null
    Add-SWDistAssignment -Package swdist-e2e -Version 1.0 -Category Alle -Intent Required | Out-Null

    New-Item -Path (Join-Path $Root 'Queue') -ItemType Directory -Force | Out-Null
    Write-SWDistJson -Path (Join-Path $Root 'agent.json') -InputObject ([pscustomobject]@{
        sharePath = $Share; signing = [pscustomobject]@{ mode = 'Enforce'; trustedThumbprints = @($Cert.Thumbprint) } })

    function Get-E2EValue { (Get-ItemProperty -Path 'HKLM:\SOFTWARE\SWDistE2E' -Name Version -ErrorAction SilentlyContinue).Version }
    function Get-E2EStatus { Read-SWDistJson -Path (Join-Path $Share "Inbox\status\$ClientId.json") }
}
AfterAll {
    if ($SkipE2E) { return }
    Remove-Item -Path 'HKLM:\SOFTWARE\SWDistE2E' -Recurse -Force -ErrorAction SilentlyContinue
    Remove-Item -Path "$RegRoot\Packages\swdist-e2e" -Recurse -Force -ErrorAction SilentlyContinue
    if ($OldClientId) { Set-ItemProperty -Path $RegRoot -Name ClientId -Value $OldClientId } else { Remove-ItemProperty -Path $RegRoot -Name ClientId -ErrorAction SilentlyContinue }
    if ($env:SWDIST_E2E_KEEP -ne '1') {
        Remove-Item -LiteralPath (Split-Path $Share -Parent) -Recurse -Force -ErrorAction SilentlyContinue
        Remove-Item -LiteralPath $Root -Recurse -Force -ErrorAction SilentlyContinue
    }
}

Describe 'Agent Ende-zu-Ende' -Tag 'Windows', 'E2E' -Skip:$SkipE2E {
    It 'Share ist vollständig signiert' {
        @(Test-SWDistRepositorySignature | Where-Object { -not $_.Valid }).Count | Should -Be 0
    }
    It 'erster Lauf installiert das Paket mit PSADT 4.1.8 (Silent, Deadline-Konvention)' {
        Invoke-SWDistAgent -Root $Root
        Get-E2EValue | Should -Be '1.0'
        (Get-E2EStatus).lastRunResult | Should -Be 'Success'
        (Get-ItemProperty -Path "$RegRoot\Packages\swdist-e2e").Version | Should -Be '1.0'
        Get-ChildItem -Path 'C:\Windows\Logs\Software' -Filter '*SWDist*E2E*' -ErrorAction SilentlyContinue | Should -Not -BeNullOrEmpty
    }
    It 'zweiter Lauf erkennt das Paket und installiert nicht erneut' {
        Set-ItemProperty -Path 'HKLM:\SOFTWARE\SWDistE2E' -Name Marker -Value 'unverändert'
        Invoke-SWDistAgent -Root $Root
        (Get-ItemProperty -Path 'HKLM:\SOFTWARE\SWDistE2E' -Name Marker).Marker | Should -Be 'unverändert'
        (Get-E2EStatus).lastRunResult | Should -Be 'Success'
    }
    It 'Uninstall-Zuweisung entfernt das Paket' {
        Remove-SWDistAssignment -Package swdist-e2e -Version 1.0 -Category Alle | Out-Null
        Add-SWDistAssignment -Package swdist-e2e -Version 1.0 -Category Alle -Intent Uninstall | Out-Null
        Invoke-SWDistAgent -Root $Root
        Test-Path 'HKLM:\SOFTWARE\SWDistE2E' | Should -BeFalse
    }
    It 'unsigniert manipulierte Zuweisung wird ignoriert (Enforce): nichts wird installiert' {
        $f = Join-Path $Share 'Repository\Config\assignments.json'
        $text = [System.IO.File]::ReadAllText($f)
        [System.IO.File]::WriteAllText($f, $text.Replace('"Uninstall"', '"Required"'))
        Invoke-SWDistAgent -Root $Root
        Test-Path 'HKLM:\SOFTWARE\SWDistE2E' | Should -BeFalse
        Get-Content -Path (Join-Path $Root 'Logs\SWDistAgent.log') -Raw -Encoding UTF8 | Should -Match 'Signaturprüfung'
    }
}
