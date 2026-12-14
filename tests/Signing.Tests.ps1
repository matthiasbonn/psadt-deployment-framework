#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.3' }
# Signierung von Config und Paket-Metadaten: Admin signiert, Agent prüft (Off/Audit/Enforce), Rollback-Schutz.
# Das Testzertifikat entsteht im Speicher (CertificateRequest, .NET Framework 4.7.2+ und .NET 6+), ohne Zertifikatspeicher.
BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '..\src\SWDist.Agent\SWDist.Agent.psd1') -Force
    Import-Module (Join-Path $PSScriptRoot '..\src\SWDist.Admin\SWDist.Admin.psd1') -Force

    function New-TestCertificate([string]$Name) {
        $rsa = [System.Security.Cryptography.RSA]::Create(2048)
        $req = New-Object System.Security.Cryptography.X509Certificates.CertificateRequest -ArgumentList "CN=$Name", $rsa,
            ([System.Security.Cryptography.HashAlgorithmName]::SHA256), ([System.Security.Cryptography.RSASignaturePadding]::Pkcs1)
        return $req.CreateSelfSigned([datetimeoffset]::Now.AddDays(-1), [datetimeoffset]::Now.AddYears(1))
    }
    $script:Cert  = New-TestCertificate 'SWDist Test Signing'
    $script:Other = New-TestCertificate 'Angreifer'

    $script:Share = Join-Path ([System.IO.Path]::GetTempPath()) ('SWDistSigTest_' + [guid]::NewGuid().ToString('N'))
    Initialize-SWDistRepository -Path $Share
    Set-SWDistShare -Path $Share
    $script:Cache = Join-Path $Share '_clientcache'
    $script:Enforce = [pscustomobject]@{ mode = 'Enforce'; trustedThumbprints = @($Cert.Thumbprint) }
}
AfterAll {
    InModuleScope SWDist.Admin { $script:SWDistSigningCert = $null }
    Remove-Item -LiteralPath $Share -Recurse -Force -ErrorAction SilentlyContinue
}

Describe 'Signatur erzeugen und prüfen' {
    BeforeAll {
        $script:Bytes = [System.Text.Encoding]::UTF8.GetBytes('{ "rings": [] }')
        $script:Sig = InModuleScope SWDist.Agent -Parameters @{ B = $Bytes; C = $Cert } { param($B, $C) New-SWDistSignature -Bytes $B -RelativePath 'Repository\Config\rings.json' -Certificate $C }
        function Test-Sig($Bytes, $Path, $Sig, $Trusted) {
            InModuleScope SWDist.Agent -Parameters @{ B = $Bytes; P = $Path; S = $Sig; T = $Trusted } { param($B, $P, $S, $T) Test-SWDistSignature -Bytes $B -RelativePath $P -Signature $S -TrustedThumbprints $T }
        }
    }
    It 'gültige Signatur wird akzeptiert (Pfad normalisiert)' {
        $r = Test-Sig $Bytes 'repository/config/RINGS.json' $Sig @($Cert.Thumbprint.ToLowerInvariant())
        $r.Valid | Should -BeTrue
        $r.SignedAt.Kind | Should -Be 'Utc'
    }
    It 'geänderter Inhalt wird abgelehnt' {
        $r = Test-Sig ([System.Text.Encoding]::UTF8.GetBytes('{ "rings": [1] }')) 'Repository/Config/rings.json' $Sig @($Cert.Thumbprint)
        $r.Valid | Should -BeFalse
        $r.Reason | Should -Match 'SHA-256'
    }
    It 'Signatur einer anderen Datei wird abgelehnt' {
        (Test-Sig $Bytes 'Repository/Config/assignments.json' $Sig @($Cert.Thumbprint)).Reason | Should -Match 'gehört zu'
    }
    It 'nicht eingetragenes Zertifikat wird abgelehnt, auch wenn die Signatur mathematisch stimmt' {
        $evil = InModuleScope SWDist.Agent -Parameters @{ B = $Bytes; C = $Other } { param($B, $C) New-SWDistSignature -Bytes $B -RelativePath 'Repository/Config/rings.json' -Certificate $C }
        (Test-Sig $Bytes 'Repository/Config/rings.json' $evil @($Cert.Thumbprint)).Reason | Should -Match 'nicht als vertrauenswürdig'
    }
    It 'gefälschter Thumbprint in der .sig hilft nicht (Thumbprint wird aus dem Zertifikat berechnet)' {
        $evil = InModuleScope SWDist.Agent -Parameters @{ B = $Bytes; C = $Other } { param($B, $C) New-SWDistSignature -Bytes $B -RelativePath 'Repository/Config/rings.json' -Certificate $C }
        $evil.thumbprint = $Cert.Thumbprint
        (Test-Sig $Bytes 'Repository/Config/rings.json' $evil @($Cert.Thumbprint)).Valid | Should -BeFalse
    }
    It 'manipulierter Zeitstempel bricht die Signatur' {
        $copy = $Sig.PSObject.Copy(); $copy.signedAt = '20990101T000000000Z'
        (Test-Sig $Bytes 'Repository/Config/rings.json' $copy @($Cert.Thumbprint)).Reason | Should -Be 'Signatur ist ungültig'
    }
    It 'fehlende Signatur wird gemeldet' {
        (Test-Sig $Bytes 'Repository/Config/rings.json' $null @($Cert.Thumbprint)).Reason | Should -Match 'fehlt'
    }
    It 'unbekannter Modus gilt als Enforce' {
        InModuleScope SWDist.Agent { Get-SWDistSigningMode ([pscustomobject]@{ mode = 'enforced' }) } | Should -Be 'Enforce'
        InModuleScope SWDist.Agent { Get-SWDistSigningMode $null } | Should -Be 'Off'
    }
}

Describe 'Admin: Signierung einschalten' {
    It 'Enable-SWDistSigning schreibt Admin\signing.json und signiert alles' {
        Set-SWDistSigningCertificate -Certificate $Cert | Out-Null
        Enable-SWDistSigning -Thumbprint $Cert.Thumbprint 6>$null
        Join-Path $Share 'Admin/signing.json' | Should -Exist
        $r = @(Test-SWDistRepositorySignature)
        $r.Count | Should -BeGreaterThan 3
        @($r | Where-Object { -not $_.Valid }).Count | Should -Be 0
    }
    It 'Admin-Befehle signieren automatisch, auch beim Veröffentlichen' {
        $dir = (New-SWDistPackage -Id sigtest -Version '1.0' -CatalogCategory Werkzeuge -SkipTemplate).FullName
        Set-Content -Path (Join-Path $dir 'Source/Invoke-AppDeployToolkit.ps1') -Value '# placeholder'
        New-Item -Path (Join-Path $dir 'Source/PSAppDeployToolkit') -ItemType Directory -Force | Out-Null
        Publish-SWDistPackage -Path $dir | Out-Null
        Add-SWDistAssignment -Package sigtest -Version 1.0 -Category Alle -Intent Required | Out-Null
        Join-Path $Share 'Repository/Packages/sigtest/1.0-r1/package.json.sig' | Should -Exist
        @(Test-SWDistRepositorySignature | Where-Object { -not $_.Valid }).Count | Should -Be 0
    }
    It 'Test-SWDistRepositorySignature findet eine Manipulation auf dem Share' {
        $f = Join-Path $Share 'Repository/Config/assignments.json'
        $orig = [System.IO.File]::ReadAllText($f)
        [System.IO.File]::WriteAllText($f, $orig.Replace('"Required"', '"Uninstall"'))
        try {
            $bad = @(Test-SWDistRepositorySignature | Where-Object { -not $_.Valid })
            $bad.Path | Should -Be 'repository/config/assignments.json'
        } finally {
            [System.IO.File]::WriteAllText($f, $orig)
        }
    }
    It 'Pflicht-Signierung ohne Zertifikat verhindert jeden Schreibvorgang' {
        InModuleScope SWDist.Admin { $script:SWDistSigningCert = $null }
        try {
            { Add-SWDistAssignment -Package sigtest -Version 1.0 -Category Marketing -Intent Available } | Should -Throw '*Pflicht*'
        } finally {
            Set-SWDistSigningCertificate -Certificate $Cert | Out-Null
        }
    }
}

Describe 'Agent: Config und Pakete nur mit gültiger Signatur' {
    BeforeAll {
        function Get-Config($Signing) {
            InModuleScope SWDist.Agent -Parameters @{ S = $Share; C = $Cache; G = $Signing } { param($S, $C, $G) Get-SWDistConfig -SharePath $S -Online $true -CacheDir $C -Signing $G }
        }
        Mock -ModuleName SWDist.Agent Write-SWDistLog { }
    }
    It 'Enforce: gültig signierte Config kommt vom Share' {
        (Get-Config $Enforce)['source'] | Should -Be 'Share'
        Join-Path $Cache 'signatures.json' | Should -Exist
    }
    It 'Enforce: manipulierte Config wird verworfen, der Agent nutzt den letzten gültigen Stand' {
        $f = Join-Path $Share 'Repository/Config/assignments.json'
        $orig = [System.IO.File]::ReadAllText($f)
        [System.IO.File]::WriteAllText($f, $orig.Replace('"Required"', '"Uninstall"'))
        try {
            $c = Get-Config $Enforce
            $c['source'] | Should -Be 'Cache'
            @($c['assignments'].assignments | Where-Object { $_.intent -eq 'Uninstall' }).Count | Should -Be 0
        } finally {
            [System.IO.File]::WriteAllText($f, $orig)
        }
    }
    It 'Audit: manipulierte Config wird verwendet, aber gemeldet' {
        $f = Join-Path $Share 'Repository/Config/rings.json'
        $orig = [System.IO.File]::ReadAllText($f)
        [System.IO.File]::WriteAllText($f, $orig + ' ')
        try {
            (Get-Config ([pscustomobject]@{ mode = 'Audit'; trustedThumbprints = @($Cert.Thumbprint) }))['source'] | Should -Be 'Share'
            Should -Invoke -ModuleName SWDist.Agent Write-SWDistLog -ParameterFilter { $Message -like '*Audit*' }
        } finally {
            [System.IO.File]::WriteAllText($f, $orig)
        }
    }
    It 'Enforce: ein älterer, ebenfalls gültig signierter Stand (Rollback) wird abgelehnt' {
        $f = Join-Path $Share 'Repository/Config/assignments.json'
        $oldText = [System.IO.File]::ReadAllText($f)
        $oldSig  = [System.IO.File]::ReadAllText("$f.sig")
        Start-Sleep -Milliseconds 20
        Add-SWDistAssignment -Package sigtest -Version 1.0 -Category Marketing -Intent Available | Out-Null
        (Get-Config $Enforce)['source'] | Should -Be 'Share'      # neuer Stand akzeptiert und gemerkt
        $newText = [System.IO.File]::ReadAllText($f); $newSig = [System.IO.File]::ReadAllText("$f.sig")
        [System.IO.File]::WriteAllText($f, $oldText); [System.IO.File]::WriteAllText("$f.sig", $oldSig)
        try {
            (Get-Config $Enforce)['source'] | Should -Be 'Cache'
        } finally {
            [System.IO.File]::WriteAllText($f, $newText); [System.IO.File]::WriteAllText("$f.sig", $newSig)
        }
    }
    It 'Enforce: package.json mit fremder Signatur wird nicht geladen' {
        $f = Join-Path $Share 'Repository/Packages/sigtest/1.0-r1/package.json'
        $origSig = [System.IO.File]::ReadAllText("$f.sig")
        $evil = InModuleScope SWDist.Agent -Parameters @{ B = [System.IO.File]::ReadAllBytes($f); C = $Other } { param($B, $C) New-SWDistSignature -Bytes $B -RelativePath 'Repository/Packages/sigtest/1.0-r1/package.json' -Certificate $C }
        Write-SWDistJson -Path "$f.sig" -InputObject $evil
        try {
            { InModuleScope SWDist.Agent -Parameters @{ S = $Share; M = (Join-Path $Cache 'meta'); G = $Enforce } { param($S, $M, $G)
                Get-SWDistPackageInfo -Id sigtest -Version '1.0' -Revision 1 -SharePath $S -Online $true -MetaCache $M -Signing $G } } | Should -Throw '*nicht als vertrauenswürdig*'
        } finally {
            [System.IO.File]::WriteAllText("$f.sig", $origSig)
        }
    }
    It 'Enforce: gültig signiertes Paket wird geladen' {
        $i = InModuleScope SWDist.Agent -Parameters @{ S = $Share; M = (Join-Path $Cache 'meta'); G = $Enforce } { param($S, $M, $G)
            Get-SWDistPackageInfo -Id sigtest -Version '1.0' -Revision 1 -SharePath $S -Online $true -MetaCache $M -Signing $G }
        $i.Package.id | Should -Be 'sigtest'
    }
    It 'Off: unsignierte Dateien werden wie bisher gelesen' {
        Remove-Item -LiteralPath (Join-Path $Share 'Repository/Config/rings.json.sig')
        try {
            (Get-Config $null)['source'] | Should -Be 'Share'
            (Get-Config $Enforce)['source'] | Should -Be 'Cache'
        } finally {
            Update-SWDistSignature | Out-Null
        }
    }
}
