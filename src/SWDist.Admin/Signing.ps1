#Requires -Version 5.1
<#
    SWDist.Admin - Signierung (Teil des Admin-Moduls, wird aus SWDist.Admin.psm1 geladen).

    Ablauf einmalig:
      New-SWDistSigningCertificate -PfxPath D:\Tresor\swdist-signing.pfx   # Windows, Zertifikat in CurrentUser\My
      Enable-SWDistSigning -Thumbprint <Thumbprint>                         # Admin\signing.json + alles signieren
      Clients: Install-SWDistAgent.ps1 ... -TrustedThumbprint <Thumbprint> (Modus Enforce)

    Danach signieren alle Admin-Befehle, die Config, Katalog oder package.json schreiben, automatisch.
    Ist Signierung auf dem Share als Pflicht markiert und kein Zertifikat greifbar, schreibt kein Befehl mehr.
#>

$script:SWDistSigningCert = $null

function Get-SWDistSigningPolicy {
    # Admin\signing.json auf dem Share (nur Admins lesbar/schreibbar): required + trustedThumbprints.
    param([string]$Share)
    $s = Get-SWDistSharePath $Share
    return (Read-SWDistJson -Path (Join-SWDistPath $s 'Admin\signing.json'))
}

function Find-SWDistSigningCertificate {
    # Sucht ein Zertifikat mit Privatschlüssel in den Windows-Zertifikatspeichern (CurrentUser, dann LocalMachine).
    param([Parameter(Mandatory)][string]$Thumbprint)
    $tp = ($Thumbprint -replace '[^0-9A-Fa-f]', '').ToUpperInvariant()
    foreach ($store in @('CurrentUser', 'LocalMachine')) {
        $s = New-Object System.Security.Cryptography.X509Certificates.X509Store('My', $store)
        try {
            $s.Open([System.Security.Cryptography.X509Certificates.OpenFlags]::ReadOnly)
            $hit = @($s.Certificates.Find([System.Security.Cryptography.X509Certificates.X509FindType]::FindByThumbprint, $tp, $false)) |
                Where-Object { $_.HasPrivateKey } | Select-Object -First 1
            if ($hit) { return $hit }
        } catch {
            Write-Verbose "Zertifikatspeicher $store\My nicht lesbar: $($_.Exception.Message)"
        } finally {
            $s.Close()
        }
    }
    return $null
}

function Set-SWDistSigningCertificate {
    <#
    .SYNOPSIS
        Legt das Signaturzertifikat für diese Sitzung fest (Thumbprint aus dem Zertifikatspeicher, PFX-Datei oder Objekt).
    .EXAMPLE
        Set-SWDistSigningCertificate -Thumbprint 3F2A...
    .EXAMPLE
        Set-SWDistSigningCertificate -PfxPath D:\Tresor\swdist-signing.pfx -PfxPassword (Read-Host -AsSecureString)
    #>
    [CmdletBinding(DefaultParameterSetName = 'Thumbprint')]
    param(
        [Parameter(Mandatory, ParameterSetName = 'Thumbprint')][string]$Thumbprint,
        [Parameter(Mandatory, ParameterSetName = 'Pfx')][string]$PfxPath,
        [Parameter(ParameterSetName = 'Pfx')][SecureString]$PfxPassword,
        [Parameter(Mandatory, ParameterSetName = 'Certificate')][System.Security.Cryptography.X509Certificates.X509Certificate2]$Certificate
    )
    switch ($PSCmdlet.ParameterSetName) {
        'Thumbprint' {
            $cert = Find-SWDistSigningCertificate -Thumbprint $Thumbprint
            if (-not $cert) { throw "Kein Zertifikat mit Privatschlüssel und Thumbprint $Thumbprint in CurrentUser\My oder LocalMachine\My." }
        }
        'Pfx' {
            $flags = [System.Security.Cryptography.X509Certificates.X509KeyStorageFlags]::Exportable
            $cert = New-Object System.Security.Cryptography.X509Certificates.X509Certificate2 -ArgumentList $PfxPath, $PfxPassword, $flags
        }
        'Certificate' { $cert = $Certificate }
    }
    if (-not $cert.HasPrivateKey) { throw "Zertifikat $($cert.Thumbprint) hat keinen Privatschlüssel." }
    if (-not [System.Security.Cryptography.X509Certificates.RSACertificateExtensions]::GetRSAPrivateKey($cert)) { throw 'Nur RSA-Zertifikate werden unterstützt.' }
    $script:SWDistSigningCert = $cert
    Write-Verbose "Signaturzertifikat: $($cert.Subject) ($($cert.Thumbprint)), gültig bis $($cert.NotAfter)"
    $cert
}

function Get-SWDistSigningCertificateForWrite {
    <#
        Liefert das Zertifikat für einen Schreibvorgang oder $null (Signierung nicht eingerichtet).
        Ist auf dem Share "required" gesetzt, wird ohne Zertifikat abgebrochen, bevor etwas geschrieben wird.
    #>
    param([string]$Share)
    if ($script:SWDistSigningCert) { return $script:SWDistSigningCert }
    $policy = Get-SWDistSigningPolicy -Share $Share
    if (-not $policy) { return $null }
    foreach ($tp in (ConvertTo-SWDistArray (Get-SWDistProperty $policy 'trustedThumbprints'))) {
        $cert = Find-SWDistSigningCertificate -Thumbprint $tp
        if ($cert) { $script:SWDistSigningCert = $cert; return $cert }
    }
    if ([bool](Get-SWDistProperty $policy 'required' $false)) {
        throw 'Signierung ist auf diesem Share Pflicht (Admin\signing.json), aber kein Signaturzertifikat ist greifbar. Set-SWDistSigningCertificate ausführen.'
    }
    return $null
}

function Get-SWDistRelativeSharePath {
    param([Parameter(Mandatory)][string]$Share, [Parameter(Mandatory)][string]$Path)
    $full = [System.IO.Path]::GetFullPath((Resolve-SWDistFsPath $Path))
    $root = [System.IO.Path]::GetFullPath((Resolve-SWDistFsPath $Share)).TrimEnd('\', '/')
    if (-not $full.StartsWith($root, [System.StringComparison]::OrdinalIgnoreCase)) { throw "$Path liegt nicht im Share $Share." }
    return (ConvertTo-SWDistSignaturePath $full.Substring($root.Length))
}

function Write-SWDistSignedJson {
    <#
        Schreibt eine JSON-Datei auf den Share und, wenn Signierung eingerichtet ist, vorher ihre .sig.
        RelativePath ist der Pfad, unter dem der Agent die Datei liest (bei Veröffentlichung also der Zielpfad,
        nicht der Staging-Ordner).
    #>
    param(
        [Parameter(Mandatory)][string]$Path,
        [Parameter(Mandatory)][string]$RelativePath,
        [Parameter(Mandatory)][AllowNull()]$InputObject,
        [string]$Share
    )
    $s = Get-SWDistSharePath $Share
    $cert = Get-SWDistSigningCertificateForWrite -Share $s
    $json = ConvertTo-Json -InputObject $InputObject -Depth 12
    if ($cert) {
        $sig = New-SWDistSignature -Bytes ($script:SWDistUtf8NoBom.GetBytes($json)) -RelativePath $RelativePath -Certificate $cert
        Write-SWDistJson -Path "$Path.sig" -InputObject $sig
    }
    Write-SWDistJson -Path $Path -Text $json
}

function Get-SWDistSignedFiles {
    # Alle Dateien, die der Agent signiert erwartet: Config, Katalog, package.json jeder veröffentlichten Version.
    param([Parameter(Mandatory)][string]$Share)
    $repo = Join-SWDistPath $Share 'Repository'
    foreach ($f in (Get-ChildItem -LiteralPath (Join-SWDistPath $repo 'Config') -Filter '*.json' -File -ErrorAction SilentlyContinue)) { $f.FullName }
    $cat = Join-SWDistPath $repo 'Catalog\catalog.json'
    if (Test-Path -LiteralPath $cat) { $cat }
    foreach ($d in (Get-ChildItem -LiteralPath (Join-SWDistPath $repo 'Packages') -Directory -ErrorAction SilentlyContinue)) {
        foreach ($v in (Get-ChildItem -LiteralPath $d.FullName -Directory | Where-Object Name -notlike '*.publishing')) {
            $p = Join-Path $v.FullName 'package.json'
            if (Test-Path -LiteralPath $p) { $p }
        }
    }
}

function Update-SWDistSignature {
    <#
    .SYNOPSIS
        Signiert alle Config-Dateien, den Katalog und alle veröffentlichten package.json (neu).
    .DESCRIPTION
        Nach Enable-SWDistSigning und nach einem Zertifikatswechsel ausführen. Der Inhalt der Dateien bleibt unverändert.
        Achtung: Wer hier signiert, bestätigt den aktuellen Inhalt. Vorher Test-SWDistRepositorySignature lesen,
        wenn der Verdacht besteht, dass jemand Dateien auf dem Share verändert hat.
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param([string]$Share)
    $s = Get-SWDistSharePath $Share
    $cert = Get-SWDistSigningCertificateForWrite -Share $s
    if (-not $cert) { throw 'Kein Signaturzertifikat. Set-SWDistSigningCertificate ausführen.' }
    foreach ($file in (Get-SWDistSignedFiles -Share $s)) {
        $rel = Get-SWDistRelativeSharePath -Share $s -Path $file
        if (-not $PSCmdlet.ShouldProcess($rel, 'signieren')) { continue }
        $bytes = [System.IO.File]::ReadAllBytes((Resolve-SWDistFsPath $file))
        Write-SWDistJson -Path "$file.sig" -InputObject (New-SWDistSignature -Bytes $bytes -RelativePath $rel -Certificate $cert)
        [pscustomobject]@{ Path = $rel; Thumbprint = $cert.Thumbprint }
    }
}

function Test-SWDistRepositorySignature {
    <#
    .SYNOPSIS
        Prüft alle signierten Dateien des Shares so, wie der Agent sie prüft.
    .EXAMPLE
        Test-SWDistRepositorySignature | Where-Object { -not $_.Valid }
    #>
    [CmdletBinding()]
    param([string]$Share, [string[]]$TrustedThumbprint)
    $s = Get-SWDistSharePath $Share
    if (-not $TrustedThumbprint) {
        $TrustedThumbprint = @(ConvertTo-SWDistArray (Get-SWDistProperty (Get-SWDistSigningPolicy -Share $s) 'trustedThumbprints'))
    }
    if (-not $TrustedThumbprint) { throw 'Keine vertrauenswürdigen Thumbprints (Admin\signing.json fehlt). -TrustedThumbprint angeben.' }
    foreach ($file in (Get-SWDistSignedFiles -Share $s)) {
        $rel = Get-SWDistRelativeSharePath -Share $s -Path $file
        $sig = $null
        try { $sig = Read-SWDistJson -Path "$file.sig" } catch { $sig = $null }
        $r = Test-SWDistSignature -Bytes ([System.IO.File]::ReadAllBytes((Resolve-SWDistFsPath $file))) -RelativePath $rel -Signature $sig -TrustedThumbprints $TrustedThumbprint
        [pscustomobject]@{ Path = $rel; Valid = $r.Valid; Reason = $r.Reason; SignedAt = $r.SignedAt; Thumbprint = $r.Thumbprint }
    }
}

function Enable-SWDistSigning {
    <#
    .SYNOPSIS
        Schaltet Signierung für den Share ein: Admin\signing.json (Pflicht + vertrauenswürdige Thumbprints) und alles signieren.
    .PARAMETER Thumbprint
        Vertrauenswürdige Zertifikate. Für einen späteren Wechsel das neue Zertifikat schon jetzt mit eintragen
        (und auf den Clients), dann ist der Wechsel ohne Neuinstallation möglich.
    .EXAMPLE
        Enable-SWDistSigning -Thumbprint 3F2A...
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param([Parameter(Mandatory)][string[]]$Thumbprint, [string]$Share)
    $s = Get-SWDistSharePath $Share
    $tps = @($Thumbprint | ForEach-Object { ($_ -replace '[^0-9A-Fa-f]', '').ToUpperInvariant() } | Where-Object { $_.Length -eq 40 })
    if (-not $tps) { throw 'Kein gültiger Thumbprint (40 Hex-Zeichen).' }
    if (-not $script:SWDistSigningCert) {
        foreach ($tp in $tps) { $c = Find-SWDistSigningCertificate -Thumbprint $tp; if ($c) { $script:SWDistSigningCert = $c; break } }
    }
    if (-not $script:SWDistSigningCert) { throw 'Kein passendes Zertifikat mit Privatschlüssel gefunden. Zuerst Set-SWDistSigningCertificate.' }
    if ($tps -notcontains $script:SWDistSigningCert.Thumbprint) { throw "Das gesetzte Zertifikat $($script:SWDistSigningCert.Thumbprint) ist nicht unter -Thumbprint aufgeführt." }
    if (-not $PSCmdlet.ShouldProcess($s, 'Signierung einschalten')) { return }
    Write-SWDistJson -Path (Join-SWDistPath $s 'Admin\signing.json') -InputObject ([pscustomobject]@{
        schemaVersion = 1; required = $true; trustedThumbprints = $tps; enabledAt = (Get-Date).ToString('s')
    })
    Update-SWDistSignature -Share $s | Out-Null
    Write-Host "Signierung eingeschaltet. Clients mit -TrustedThumbprint $($tps -join ',') und Modus Enforce einrichten."
}

function New-SWDistSigningCertificate {
    <#
    .SYNOPSIS
        Erstellt ein selbstsigniertes RSA-3072-Codesignaturzertifikat in CurrentUser\My (nur Windows).
    .DESCRIPTION
        Für kleine Umgebungen ohne PKI. Den Privatschlüssel als PFX offline sichern (Tresor, verschlüsselter USB-Stick):
        Ohne ihn muss jeder Client einen neuen Thumbprint bekommen. Der Share speichert nur den öffentlichen Teil.
    .EXAMPLE
        New-SWDistSigningCertificate -PfxPath D:\Tresor\swdist-signing.pfx
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param(
        [string]$Subject = 'CN=SWDist Signing',
        [ValidateRange(1, 10)][int]$Years = 5,
        [string]$PfxPath,
        [SecureString]$PfxPassword,
        [string]$Share
    )
    if (-not (Get-Command New-SelfSignedCertificate -ErrorAction SilentlyContinue)) { throw 'New-SelfSignedCertificate gibt es nur unter Windows.' }
    if (-not $PSCmdlet.ShouldProcess($Subject, 'Zertifikat erstellen')) { return }
    $cert = New-SelfSignedCertificate -Subject $Subject -Type CodeSigningCert -KeyAlgorithm RSA -KeyLength 3072 -HashAlgorithm SHA256 `
        -KeyExportPolicy Exportable -CertStoreLocation 'Cert:\CurrentUser\My' -NotAfter (Get-Date).AddYears($Years)
    if ($PfxPath) {
        if (-not $PfxPassword) { $PfxPassword = Read-Host -AsSecureString 'Kennwort für die PFX-Sicherung' }
        Export-PfxCertificate -Cert $cert -FilePath $PfxPath -Password $PfxPassword | Out-Null
    }
    $s = $null
    try { $s = Get-SWDistSharePath $Share } catch { $s = $null }
    if ($s) {
        $dir = Join-SWDistPath $s 'Admin\Signing'
        if (-not (Test-Path -LiteralPath $dir)) { New-Item -Path $dir -ItemType Directory -Force | Out-Null }
        Export-Certificate -Cert $cert -FilePath (Join-Path $dir "$($cert.Thumbprint).cer") | Out-Null
    }
    $script:SWDistSigningCert = $cert
    $cert
}
