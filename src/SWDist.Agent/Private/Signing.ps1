#Requires -Version 5.1
<#
    SWDist - Signaturen für Config- und Paket-Metadaten.

    Zu jeder signierten Datei gehört "<Datei>.sig" (JSON). Signiert wird ein Nutzlast-Text aus
      SWDIST-SIG-V1, relativem Pfad im Share, SHA-256 der Datei und Zeitstempel (UTC).
    Dadurch lässt sich eine Signatur weder auf eine andere Datei übertragen noch (bei Config-Dateien)
    durch einen älteren, ebenfalls signierten Stand ersetzen (Rollback-Schutz im Agenten).

    package.json enthält die SHA-256 von package.zip, detect.ps1 und Bootstrap. Eine gültige Signatur
    der package.json schützt damit alles, was der Agent als SYSTEM ausführt.

    Vertrauen kommt ausschließlich aus der lokalen agent.json (signing.trustedThumbprints), nie vom Share.
    Das Zertifikat steckt nur zur Prüfung in der .sig; geprüft wird der aus seinen Bytes berechnete Thumbprint.
#>

$script:SWDistSigPrefix = 'SWDIST-SIG-V1'
# Kompaktes UTC-Format: pwsh 7 wandelt ISO-Zeitstempel beim ConvertFrom-Json in DateTime um, dieses Format nicht.
$script:SWDistSigTimeFormat = 'yyyyMMddTHHmmssfffZ'
$script:SWDistSigning = $null

function ConvertTo-SWDistSignaturePath {
    # Relativer Pfad im Share, normalisiert: Schrägstriche, Kleinbuchstaben, ohne führenden Schrägstrich.
    param([Parameter(Mandatory)][string]$RelativePath)
    return (($RelativePath -replace '\\', '/').TrimStart('/')).ToLowerInvariant()
}

function Get-SWDistBytesSha256 {
    param([Parameter(Mandatory)][AllowEmptyCollection()][byte[]]$Bytes)
    $sha = [System.Security.Cryptography.SHA256]::Create()
    try { return ([System.BitConverter]::ToString($sha.ComputeHash($Bytes)) -replace '-', '') } finally { $sha.Dispose() }
}

function Get-SWDistSignaturePayload {
    param([Parameter(Mandatory)][string]$RelativePath, [Parameter(Mandatory)][string]$Sha256, [Parameter(Mandatory)][string]$SignedAt)
    $text = '{0}{4}{1}{4}{2}{4}{3}' -f $script:SWDistSigPrefix, (ConvertTo-SWDistSignaturePath $RelativePath), $Sha256.ToUpperInvariant(), $SignedAt, "`n"
    return [System.Text.Encoding]::UTF8.GetBytes($text)
}

function New-SWDistSignature {
    <#
        Erzeugt den Inhalt einer .sig-Datei für die Bytes einer Datei. Das Zertifikat braucht einen RSA-Privatschlüssel.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][AllowEmptyCollection()][byte[]]$Bytes,
        [Parameter(Mandatory)][string]$RelativePath,
        [Parameter(Mandatory)][System.Security.Cryptography.X509Certificates.X509Certificate2]$Certificate,
        [datetime]$SignedAt = (Get-Date)
    )
    $rsa = [System.Security.Cryptography.X509Certificates.RSACertificateExtensions]::GetRSAPrivateKey($Certificate)
    if (-not $rsa) { throw "Zertifikat $($Certificate.Thumbprint) hat keinen RSA-Privatschlüssel (oder er ist nicht zugreifbar)." }
    $at = $SignedAt.ToUniversalTime().ToString($script:SWDistSigTimeFormat, [System.Globalization.CultureInfo]::InvariantCulture)
    $sha = Get-SWDistBytesSha256 -Bytes $Bytes
    $payload = Get-SWDistSignaturePayload -RelativePath $RelativePath -Sha256 $sha -SignedAt $at
    $sig = $rsa.SignData($payload, [System.Security.Cryptography.HashAlgorithmName]::SHA256, [System.Security.Cryptography.RSASignaturePadding]::Pkcs1)
    [pscustomobject]@{
        schemaVersion = 1
        algorithm     = 'RSA-SHA256-PKCS1'
        path          = ConvertTo-SWDistSignaturePath $RelativePath
        sha256        = $sha
        signedAt      = $at
        thumbprint    = $Certificate.Thumbprint
        subject       = $Certificate.Subject
        certificate   = [Convert]::ToBase64String($Certificate.RawData)
        signature     = [Convert]::ToBase64String($sig)
    }
}

function Test-SWDistSignature {
    <#
        Prüft Datei-Bytes gegen den Inhalt einer .sig-Datei.
        Rückgabe: Valid, Reason, SignedAt (datetime, UTC), Thumbprint.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][AllowEmptyCollection()][byte[]]$Bytes,
        [Parameter(Mandatory)][string]$RelativePath,
        $Signature,
        [string[]]$TrustedThumbprints = @()
    )
    $result = { param($ok, $reason, $at, $tp) [pscustomobject]@{ Valid = [bool]$ok; Reason = $reason; SignedAt = $at; Thumbprint = $tp } }
    if ($null -eq $Signature) { return (& $result $false 'Signatur (.sig) fehlt' $null $null) }
    if ([string](Get-SWDistProperty $Signature 'algorithm' '') -ne 'RSA-SHA256-PKCS1') { return (& $result $false 'Unbekannter Signaturalgorithmus' $null $null) }
    $rel = ConvertTo-SWDistSignaturePath $RelativePath
    if ([string](Get-SWDistProperty $Signature 'path' '') -ne $rel) { return (& $result $false "Signatur gehört zu '$($Signature.path)', nicht zu '$rel'" $null $null) }

    try {
        $raw = [Convert]::FromBase64String([string]$Signature.certificate)
        $cert = New-Object System.Security.Cryptography.X509Certificates.X509Certificate2 -ArgumentList (, $raw)
    } catch {
        return (& $result $false 'Zertifikat in der Signatur ist unlesbar' $null $null)
    }
    $tp = $cert.Thumbprint
    $trusted = @($TrustedThumbprints | Where-Object { $_ } | ForEach-Object { ([string]$_ -replace '[^0-9A-Fa-f]', '').ToUpperInvariant() })
    if ($trusted -notcontains $tp) { return (& $result $false "Zertifikat $tp ist nicht als vertrauenswürdig eingetragen" $null $tp) }

    $sha = Get-SWDistBytesSha256 -Bytes $Bytes
    if ($sha -ne ([string](Get-SWDistProperty $Signature 'sha256' '')).ToUpperInvariant()) { return (& $result $false 'Inhalt passt nicht zur Signatur (SHA-256 weicht ab)' $null $tp) }

    $at = [string](Get-SWDistProperty $Signature 'signedAt' '')
    try {
        $sigBytes = [Convert]::FromBase64String([string]$Signature.signature)
        $rsa = [System.Security.Cryptography.X509Certificates.RSACertificateExtensions]::GetRSAPublicKey($cert)
        $payload = Get-SWDistSignaturePayload -RelativePath $rel -Sha256 $sha -SignedAt $at
        $ok = $rsa.VerifyData($payload, $sigBytes, [System.Security.Cryptography.HashAlgorithmName]::SHA256, [System.Security.Cryptography.RSASignaturePadding]::Pkcs1)
    } catch {
        return (& $result $false "Signatur nicht prüfbar: $($_.Exception.Message)" $null $tp)
    }
    if (-not $ok) { return (& $result $false 'Signatur ist ungültig' $null $tp) }
    $when = [datetime]::MinValue
    if (-not [datetime]::TryParseExact($at, $script:SWDistSigTimeFormat, [System.Globalization.CultureInfo]::InvariantCulture,
            ([System.Globalization.DateTimeStyles]::AdjustToUniversal -bor [System.Globalization.DateTimeStyles]::AssumeUniversal), [ref]$when)) {
        return (& $result $false 'Zeitstempel der Signatur unlesbar' $null $tp)
    }
    return (& $result $true 'OK' $when $tp)
}

function Get-SWDistSigningMode {
    # Modus aus den lokalen Einstellungen: Off (Standard), Audit (nur melden) oder Enforce (unsignierte Dateien ablehnen).
    param($Signing)
    $mode = [string](Get-SWDistProperty $Signing 'mode' 'Off')
    if ($mode -notin @('Off', 'Audit', 'Enforce')) { return 'Enforce' }   # Tippfehler nie als "aus" werten
    return $mode
}

function Read-SWDistVerifiedJson {
    <#
        Liest eine JSON-Datei vom Share und prüft ihre Signatur gemäß Modus (agent.json "signing").
        Die Bytes werden genau einmal gelesen und daraus sowohl geprüft als auch geparst.
        Rückgabe: $null, wenn die Datei fehlt, sonst Object und SignedAt ($null ohne gültige Signatur).
        Enforce: ungültige Signatur => Ausnahme. Audit: Warnung im Log, Inhalt wird trotzdem verwendet.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Path,
        [Parameter(Mandatory)][string]$RelativePath,
        $Signing = $script:SWDistSigning
    )
    $Path = Resolve-SWDistFsPath $Path
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return $null }
    $bytes = [System.IO.File]::ReadAllBytes($Path)
    $mode = Get-SWDistSigningMode $Signing
    $signedAt = $null
    if ($mode -ne 'Off') {
        $sig = $null
        try { $sig = Read-SWDistJson -Path "$Path.sig" } catch { $sig = $null }
        $check = Test-SWDistSignature -Bytes $bytes -RelativePath $RelativePath -Signature $sig `
            -TrustedThumbprints @(ConvertTo-SWDistArray (Get-SWDistProperty $Signing 'trustedThumbprints' @()))
        if ($check.Valid) {
            $signedAt = $check.SignedAt
        } elseif ($mode -eq 'Enforce') {
            throw "Signaturprüfung $RelativePath fehlgeschlagen: $($check.Reason)"
        } else {
            Write-SWDistLog "Signaturprüfung $RelativePath (Audit): $($check.Reason)" -Severity Warning -Component Signing
        }
    }
    $text = [System.Text.Encoding]::UTF8.GetString($bytes).TrimStart([char]0xFEFF)
    if ([string]::IsNullOrWhiteSpace($text)) { return $null }
    [pscustomobject]@{ Object = ($text | ConvertFrom-Json); SignedAt = $signedAt }
}
