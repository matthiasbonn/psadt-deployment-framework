#Requires -Version 5.1
#Requires -RunAsAdministrator
<#
.SYNOPSIS
    Onboarding eines Clients für SWDist (Workgroup oder Entra-joined).
.DESCRIPTION
    - legt C:\ProgramData\SWDist mit restriktiven NTFS-Rechten an
    - kopiert Agent und Self-Service-App
    - erzeugt die ClientId (HKLM:\SOFTWARE\SWDist\ClientId) und optionale Tags
    - speichert die Share-Anmeldedaten DPAPI-verschlüsselt (Bereich LocalMachine, Datei nur SYSTEM/Admins)
    - registriert den geplanten Task "\SWDist\SWDist Agent" (SYSTEM) und erlaubt Benutzern, ihn zu starten
    - legt die Startmenü-Verknüpfung "Software-Katalog" an
    Die Anmeldung beim Admin (Inbox\register) schreibt der Agent bei seinem ersten Lauf selbst.
.EXAMPLE
    .\Install-SWDistAgent.ps1 -SharePath \\FS01\SWDist$ -ShareUser FS01\swdist-client -StartNow
.EXAMPLE
    .\Install-SWDistAgent.ps1 -SharePath \\FS01\SWDist$ -ShareUser FS01\swdist-client -Ring 0 -Tags @{ Werkstatt = '1' }
.EXAMPLE
    .\Install-SWDistAgent.ps1 -SharePath \\FS01\SWDist$ -ShareUser FS01\swdist-client -TrustedThumbprint 3F2A... -StartNow
    Mit Signaturprüfung (Modus Enforce): Der Agent akzeptiert nur Config und Pakete, die mit diesem Zertifikat signiert sind.
.PARAMETER TrustedThumbprint
    Thumbprints der Signaturzertifikate (Enable-SWDistSigning). Werden nur lokal in agent.json gespeichert (nur Admins/SYSTEM schreiben).
.PARAMETER SigningMode
    Off, Audit (nur melden) oder Enforce. Standard: Enforce mit -TrustedThumbprint, sonst Off.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][ValidatePattern('^\\\\[^\\]+\\[^\\]+')][string]$SharePath,
    [string]$ShareUser,
    [SecureString]$SharePassword,
    [ValidateRange(0, 9)][int]$Ring = -1,
    [hashtable]$Tags = @{},
    [string]$SourcePath = (Join-Path (Split-Path $PSScriptRoot -Parent) 'src'),
    [string[]]$TrustedThumbprint = @(),
    [ValidateSet('Off', 'Audit', 'Enforce')][string]$SigningMode,
    [switch]$StartNow
)
$ErrorActionPreference = 'Stop'
$root = Join-Path $env:ProgramData 'SWDist'
$regRoot = 'HKLM:\SOFTWARE\SWDist'
$taskPath = '\SWDist\'
$taskName = 'SWDist Agent'

function Invoke-Icacls {
    param([string[]]$Arguments)
    $out = & "$env:SystemRoot\System32\icacls.exe" @Arguments 2>&1
    if ($LASTEXITCODE -ne 0) { throw "icacls $($Arguments -join ' ') fehlgeschlagen: $out" }
}

Write-Host "SWDist-Agent wird eingerichtet unter $root"

# 1. Ordner und Rechte (SIDs statt Namen, damit es auf jeder Sprachversion funktioniert)
$system = '*S-1-5-18'; $admins = '*S-1-5-32-544'; $users = '*S-1-5-32-545'; $creatorOwner = '*S-1-3-0'
foreach ($d in @('', 'Agent', 'Cache', 'State', 'Queue', 'Logs')) { New-Item -Path (Join-Path $root $d) -ItemType Directory -Force | Out-Null }
Invoke-Icacls @($root, '/inheritance:r', '/grant:r', "${system}:(OI)(CI)F", "${admins}:(OI)(CI)F", "${users}:(OI)(CI)RX")
foreach ($d in @('Cache', 'Logs')) {
    Invoke-Icacls @((Join-Path $root $d), '/inheritance:r', '/grant:r', "${system}:(OI)(CI)F", "${admins}:(OI)(CI)F")
}
# Queue: Benutzer dürfen nur Dateien anlegen (kein Auflisten, kein Lesen fremder Aufträge), eigene Dateien schreiben.
Invoke-Icacls @((Join-Path $root 'Queue'), '/inheritance:r', '/grant:r', "${system}:(OI)(CI)F", "${admins}:(OI)(CI)F", "${users}:(WD,S)", "${creatorOwner}:(OI)(IO)M")

# 2. Agent und Self-Service-App kopieren
$agentDir = Join-Path $root 'Agent'
# Bei erneutem Aufruf (Update) alte Modulversion vollständig ersetzen, damit keine verwaisten Dateien mitgeladen werden.
foreach ($old in @('SWDist.Agent', 'SelfService')) {
    $p = Join-Path $agentDir $old
    if (Test-Path -LiteralPath $p) { Remove-Item -LiteralPath $p -Recurse -Force }
}
Copy-Item -Path (Join-Path $SourcePath 'SWDist.Agent') -Destination $agentDir -Recurse -Force
Copy-Item -Path (Join-Path $SourcePath 'Start-SWDistAgent.ps1') -Destination $agentDir -Force
New-Item -Path (Join-Path $agentDir 'SelfService') -ItemType Directory -Force | Out-Null
Copy-Item -Path (Join-Path $SourcePath 'SelfService\SWDist.Catalog.ps1') -Destination (Join-Path $agentDir 'SelfService') -Force
Get-ChildItem -Path $agentDir -Recurse -File | Unblock-File

# 3. Identität und Tags
if (-not (Test-Path $regRoot)) { New-Item -Path $regRoot -Force | Out-Null }
$clientId = (Get-ItemProperty -Path $regRoot -Name ClientId -ErrorAction SilentlyContinue).ClientId
if (-not $clientId) {
    $clientId = [guid]::NewGuid().ToString()
    Set-ItemProperty -Path $regRoot -Name ClientId -Value $clientId
}
$tagKey = Join-Path $regRoot 'Tags'
if (-not (Test-Path $tagKey)) { New-Item -Path $tagKey -Force | Out-Null }
if ($Ring -ge 0) { $Tags['Ring'] = [string]$Ring }
foreach ($k in $Tags.Keys) { Set-ItemProperty -Path $tagKey -Name $k -Value ([string]$Tags[$k]) }
Write-Host "ClientId: $clientId"

# 4. Share-Anmeldedaten
$credFile = Join-Path $root 'State\share.cred'
if ($ShareUser) {
    if (-not $SharePassword) { $SharePassword = Read-Host -AsSecureString "Passwort für $ShareUser" }
    Add-Type -AssemblyName System.Security
    $bstr = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($SharePassword)
    try {
        $plain = [Runtime.InteropServices.Marshal]::PtrToStringBSTR($bstr)
        $entropy = [System.Text.Encoding]::UTF8.GetBytes('SWDist.Share.v1')
        $protected = [System.Security.Cryptography.ProtectedData]::Protect([System.Text.Encoding]::UTF8.GetBytes($plain), $entropy,
            [System.Security.Cryptography.DataProtectionScope]::LocalMachine)
    } finally {
        [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($bstr)
        $plain = $null
    }
    $json = [pscustomobject]@{ userName = $ShareUser; protected = [Convert]::ToBase64String($protected); createdAt = (Get-Date).ToString('s') } | ConvertTo-Json
    [System.IO.File]::WriteAllText($credFile, $json, (New-Object System.Text.UTF8Encoding($false)))
    Invoke-Icacls @($credFile, '/inheritance:r', '/grant:r', "${system}:F", "${admins}:F")

    # Verbindung testen
    $bstr = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($SharePassword)
    try {
        New-SmbMapping -RemotePath $SharePath -UserName $ShareUser -Password ([Runtime.InteropServices.Marshal]::PtrToStringBSTR($bstr)) -Persistent $false -ErrorAction Stop | Out-Null
        if (-not (Test-Path (Join-Path $SharePath 'Repository\Config\assignments.json'))) { Write-Warning 'Share erreichbar, aber Repository\Config\assignments.json nicht lesbar.' }
        else { Write-Host 'Share-Zugriff OK.' }
    } catch {
        Write-Warning "Share-Test fehlgeschlagen: $($_.Exception.Message)"
    } finally {
        [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($bstr)
        Remove-SmbMapping -RemotePath $SharePath -Force -ErrorAction SilentlyContinue
    }
} elseif (-not (Test-Path $credFile)) {
    Write-Warning 'Keine Share-Anmeldedaten angegeben. Der Agent greift dann mit dem Computerkonto zu (nur mit passender Share-Freigabe).'
}

# Signaturprüfung: Vertrauensanker liegt nur hier lokal, nie auf dem Share.
$thumbs = @($TrustedThumbprint | ForEach-Object { ($_ -replace '[^0-9A-Fa-f]', '').ToUpperInvariant() } | Where-Object { $_.Length -eq 40 })
if ($TrustedThumbprint.Count -gt 0 -and $thumbs.Count -ne $TrustedThumbprint.Count) { throw 'Ungültiger Thumbprint (40 Hex-Zeichen erwartet).' }
if (-not $SigningMode) { $SigningMode = if ($thumbs) { 'Enforce' } else { 'Off' } }
if ($SigningMode -ne 'Off' -and -not $thumbs) { throw "SigningMode $SigningMode braucht -TrustedThumbprint." }
if ($SigningMode -eq 'Off') { Write-Warning 'Signaturprüfung ist aus: Wer auf Repository\ schreiben kann, kann Software auf diesem Client ausführen. Für den Produktivbetrieb -TrustedThumbprint angeben.' }
[pscustomobject]@{
    sharePath   = $SharePath
    installedAt = (Get-Date).ToString('s')
    signing     = [pscustomobject]@{ mode = $SigningMode; trustedThumbprints = $thumbs }
} | ConvertTo-Json -Depth 4 | Set-Content -Path (Join-Path $root 'agent.json') -Encoding UTF8

# 5. Geplanter Task
$ps = "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe"
$action = New-ScheduledTaskAction -Execute $ps -Argument "-NoProfile -NonInteractive -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$agentDir\Start-SWDistAgent.ps1`""
$tStartup = New-ScheduledTaskTrigger -AtStartup;  $tStartup.Delay = 'PT5M'
$tLogon   = New-ScheduledTaskTrigger -AtLogOn;    $tLogon.Delay = 'PT2M'
$tRepeat  = New-ScheduledTaskTrigger -Once -At ((Get-Date).Date.AddMinutes(5)) -RepetitionInterval (New-TimeSpan -Hours 2) -RandomDelay (New-TimeSpan -Minutes 30)
$settings = New-ScheduledTaskSettingsSet -RunOnlyIfNetworkAvailable -MultipleInstances IgnoreNew -ExecutionTimeLimit (New-TimeSpan -Hours 4) `
    -StartWhenAvailable -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries
$principal = New-ScheduledTaskPrincipal -UserId 'S-1-5-18' -LogonType ServiceAccount -RunLevel Highest
Register-ScheduledTask -TaskPath $taskPath -TaskName $taskName -Action $action -Trigger @($tStartup, $tLogon, $tRepeat) `
    -Settings $settings -Principal $principal -Description 'SWDist: prüft und installiert zugewiesene Software (PSADT).' -Force | Out-Null

# Benutzern erlauben, genau diesen Task zu starten (Lesen + Ausführen für Authenticated Users). Starten heißt nicht ändern.
$svc = New-Object -ComObject Schedule.Service
$svc.Connect()
$task = $svc.GetFolder($taskPath.TrimEnd('\')).GetTask($taskName)
$sddl = $task.GetSecurityDescriptor(4)   # nur DACL
if ($sddl -notmatch '\(A;;GRGX;;;AU\)') { $task.SetSecurityDescriptor($sddl + '(A;;GRGX;;;AU)', 0) }

# 6. Startmenü-Verknüpfung
$lnk = Join-Path $env:ProgramData 'Microsoft\Windows\Start Menu\Programs\Software-Katalog.lnk'
$shell = New-Object -ComObject WScript.Shell
$sc = $shell.CreateShortcut($lnk)
$sc.TargetPath = $ps
$sc.Arguments = "-NoProfile -STA -WindowStyle Hidden -ExecutionPolicy Bypass -File `"$agentDir\SelfService\SWDist.Catalog.ps1`""
$sc.Description = 'Freigegebene Software selbst installieren'
$sc.Save()

Write-Host 'Fertig.'
if ($StartNow) {
    Start-ScheduledTask -TaskPath $taskPath -TaskName $taskName
    Write-Host "Agent gestartet. Log: $root\Logs\SWDistAgent.log"
}
