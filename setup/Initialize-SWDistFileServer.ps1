#Requires -Version 5.1
#Requires -RunAsAdministrator
<#
.SYNOPSIS
    Richtet den SWDist-Share auf einem Windows-Fileserver ohne Domäne ein (Workgroup).
.DESCRIPTION
    - lokale Konten swdist-client (Agent: Repository lesen, Inbox schreiben) und swdist-admin (Pflege)
    - Ordnerstruktur aus share-template
    - NTFS-Rechte: Repository nur lesen, Inbox nur Dateien anlegen (kein Auflisten), Admin nur Admins
    - SMB-Share mit Verschlüsselung und zugriffsbasierter Aufzählung
    - optional (-Harden): SMB-Signierung erzwingen, SMB1 aus, nur NTLMv2
.EXAMPLE
    .\Initialize-SWDistFileServer.ps1 -Path D:\SWDist -ShareName 'SWDist$' -Harden
#>
[CmdletBinding()]
param(
    [string]$Path = 'D:\SWDist',
    [string]$ShareName = 'SWDist$',
    [string]$TemplatePath = (Join-Path (Split-Path $PSScriptRoot -Parent) 'share-template'),
    [switch]$Harden
)
$ErrorActionPreference = 'Stop'

function Invoke-Icacls {
    param([string[]]$Arguments)
    $out = & "$env:SystemRoot\System32\icacls.exe" @Arguments 2>&1
    if ($LASTEXITCODE -ne 0) { throw "icacls $($Arguments -join ' ') fehlgeschlagen: $out" }
}

# 1. Lokale Konten
foreach ($acct in @(
        @{ Name = 'swdist-client'; Desc = 'SWDist Agent: Repository lesen, Inbox schreiben' },
        @{ Name = 'swdist-admin';  Desc = 'SWDist Admin: Pakete und Konfiguration pflegen' })) {
    if (-not (Get-LocalUser -Name $acct.Name -ErrorAction SilentlyContinue)) {
        $pw = Read-Host -AsSecureString "Neues Passwort für $($acct.Name) (lang, zufällig, in den Passwortmanager)"
        New-LocalUser -Name $acct.Name -Password $pw -Description $acct.Desc -PasswordNeverExpires -UserMayNotChangePassword -AccountNeverExpires | Out-Null
        Write-Host "Konto $($acct.Name) angelegt."
    }
}
Write-Warning 'Empfehlung: beiden Konten per secpol.msc "Lokal anmelden verweigern" und "Anmelden über Remotedesktopdienste verweigern" zuweisen.'

# 2. Struktur
New-Item -Path $Path -ItemType Directory -Force | Out-Null
foreach ($item in (Get-ChildItem -LiteralPath $TemplatePath -Recurse)) {
    $rel = $item.FullName.Substring($TemplatePath.TrimEnd('\').Length).TrimStart('\')
    $dest = Join-Path $Path $rel
    if ($item.PSIsContainer) { New-Item -Path $dest -ItemType Directory -Force | Out-Null }
    elseif ($item.Name -ne '.gitkeep' -and -not (Test-Path -LiteralPath $dest)) { Copy-Item -LiteralPath $item.FullName -Destination $dest }
}

# 3. NTFS-Rechte
$client = "$env:COMPUTERNAME\swdist-client"
$admin  = "$env:COMPUTERNAME\swdist-admin"
$system = '*S-1-5-18'; $admins = '*S-1-5-32-544'; $creatorOwner = '*S-1-3-0'
Invoke-Icacls @($Path, '/inheritance:r', '/grant:r', "${system}:(OI)(CI)F", "${admins}:(OI)(CI)F", "${admin}:(OI)(CI)M")
Invoke-Icacls @((Join-Path $Path 'Repository'), '/grant', "${client}:(OI)(CI)RX")
# Inbox: Ordner betreten (ohne Auflisten), in den Unterordnern nur Dateien anlegen, eigene Dateien überschreiben.
Invoke-Icacls @((Join-Path $Path 'Inbox'), '/grant', "${client}:(X,RA)")
foreach ($sub in @('status', 'logs', 'register')) {
    Invoke-Icacls @((Join-Path $Path "Inbox\$sub"), '/grant', "${client}:(X,RA,WD,S)", "${creatorOwner}:(OI)(IO)M")
}
# Admin\: kein Zugriff für swdist-client (nichts zu tun, da nicht vererbt).

# 4. SMB-Share
if (-not (Get-SmbShare -Name $ShareName -ErrorAction SilentlyContinue)) {
    New-SmbShare -Name $ShareName -Path $Path -FullAccess 'BUILTIN\Administrators' -ChangeAccess @($admin, $client) `
        -EncryptData $true -FolderEnumerationMode AccessBased | Out-Null
    Write-Host "Share \\$env:COMPUTERNAME\$ShareName angelegt (verschlüsselt)."
}

# 5. Härtung
if ($Harden) {
    Set-SmbServerConfiguration -RequireSecuritySignature $true -EnableSMB1Protocol $false -Confirm:$false
    Set-ItemProperty -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\Lsa' -Name LmCompatibilityLevel -Value 5 -Type DWord
    Write-Host 'SMB-Signierung erzwungen, SMB1 aus, nur NTLMv2.'
}

Write-Host ''
Write-Host 'Nächste Schritte:'
Write-Host "  1. Admin-PC: Import-Module <Repo>\src\SWDist.Admin; Set-SWDistShare -Path \\$env:COMPUTERNAME\$ShareName"
Write-Host "  2. Client:   .\Install-SWDistAgent.ps1 -SharePath \\$env:COMPUTERNAME\$ShareName -ShareUser $client -StartNow"
Write-Host '  3. Objektzugriffs-Auditing auf Repository\ aktivieren (Schreibzugriffe protokollieren).'
