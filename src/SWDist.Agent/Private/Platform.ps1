#Requires -Version 5.1
<#
    SWDist - Windows-spezifische Funktionen: Fakten, Detection, Share-Verbindung,
    Paketausführung, Marker in der Registry. Nicht unter Linux/pwsh testbar.
#>

$script:SWDistRegRoot = 'HKLM:\SOFTWARE\SWDist'

#region Fakten und Identität

function Get-SWDistClientId {
    $v = Get-ItemProperty -Path $script:SWDistRegRoot -Name ClientId -ErrorAction SilentlyContinue
    if ($v) { return [string]$v.ClientId }
    return $null
}

function Get-SWDistTags {
    $tags = @{}
    $key = Join-Path $script:SWDistRegRoot 'Tags'
    if (Test-Path $key) {
        $item = Get-Item -Path $key
        foreach ($name in $item.GetValueNames()) { if ($name) { $tags[$name] = [string]$item.GetValue($name) } }
    }
    return $tags
}

function Get-SWDistFacts {
    <#
        Sammelt die Eigenschaften, die Kategorie-Regeln auswerten.
    #>
    $enclosure = Get-CimInstance -ClassName Win32_SystemEnclosure -ErrorAction SilentlyContinue | Select-Object -First 1
    $cs = Get-CimInstance -ClassName Win32_ComputerSystem -ErrorAction SilentlyContinue
    $os = Get-CimInstance -ClassName Win32_OperatingSystem -ErrorAction SilentlyContinue
    # Notebook-Gehäusetypen laut SMBIOS: Portable, Laptop, Notebook, Hand Held, Sub Notebook, Convertible, Detachable ...
    $laptopTypes = @(8, 9, 10, 11, 12, 14, 18, 21, 30, 31, 32)
    $chassis = 'Desktop'
    if ($enclosure -and (@($enclosure.ChassisTypes) | Where-Object { $laptopTypes -contains [int]$_ })) { $chassis = 'Laptop' }
    if ($cs -and $cs.Model -match 'Virtual|VMware|KVM|HVM') { $chassis = 'Virtual' }

    [pscustomobject]@{
        ClientId     = Get-SWDistClientId
        Hostname     = $env:COMPUTERNAME
        Chassis      = $chassis
        Manufacturer = if ($cs) { [string]$cs.Manufacturer } else { '' }
        Model        = if ($cs) { [string]$cs.Model } else { '' }
        OsCaption    = if ($os) { [string]$os.Caption } else { '' }
        OsBuild      = if ($os) { [int]$os.BuildNumber } else { 0 }
        Is64Bit      = [Environment]::Is64BitOperatingSystem
        Tags         = Get-SWDistTags
    }
}

#endregion

#region Detection

function Get-SWDistUninstallEntries {
    <#
        Liest die Uninstall-Einträge (64 und 32 Bit) aus HKLM.
    #>
    $paths = @(
        'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*',
        'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*'
    )
    foreach ($p in $paths) {
        Get-ItemProperty -Path $p -ErrorAction SilentlyContinue | ForEach-Object {
            [pscustomobject]@{
                KeyName        = $_.PSChildName
                DisplayName    = [string]$_.DisplayName
                DisplayVersion = [string]$_.DisplayVersion
            }
        }
    }
}

function Test-SWDistVersionCondition {
    # Prüft $Actual gegen version (exakt) bzw. minVersion aus der Detection-Regel.
    param($Detection, [string]$Actual)
    $exact = Get-SWDistProperty $Detection 'version'
    $min   = Get-SWDistProperty $Detection 'minVersion'
    if ($exact -and (Compare-SWDistVersion $Actual $exact) -ne 0) { return $false }
    if ($min -and (Compare-SWDistVersion $Actual $min) -lt 0) { return $false }
    return $true
}

function Test-SWDistDetection {
    <#
        Führt die Detection-Regel aus package.json aus. $true = Zielversion installiert.
        ScriptPath: lokaler Pfad zum Detection-Skript (nur für Typ Script, bereits per Hash geprüft).
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Detection, [string]$ScriptPath)
    $type = [string](Get-SWDistProperty $Detection 'type' '')
    switch ($type) {
        'MsiProductCode' {
            $code = [string](Get-SWDistProperty $Detection 'productCode' '')
            $hit = Get-SWDistUninstallEntries | Where-Object { $_.KeyName -eq $code } | Select-Object -First 1
            if (-not $hit) { return $false }
            return (Test-SWDistVersionCondition -Detection $Detection -Actual $hit.DisplayVersion)
        }
        'UninstallEntry' {
            # displayName = Wildcard (-like), displayNameRegex = regulärer Ausdruck (-match). Ohne version/minVersion
            # zählt jede Version (typisch für uninstallDetection: auch ältere Versionen gelten als vorhanden).
            $name  = [string](Get-SWDistProperty $Detection 'displayName' '')
            $regex = [string](Get-SWDistProperty $Detection 'displayNameRegex' '')
            $entries = if ($regex) { Get-SWDistUninstallEntries | Where-Object { $_.DisplayName -match $regex } }
                       else { Get-SWDistUninstallEntries | Where-Object { $_.DisplayName -like $name } }
            foreach ($e in $entries) {
                if (Test-SWDistVersionCondition -Detection $Detection -Actual $e.DisplayVersion) { return $true }
            }
            return $false
        }
        'File' {
            $path = [Environment]::ExpandEnvironmentVariables([string](Get-SWDistProperty $Detection 'path' ''))
            if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { return $false }
            $fv = (Get-Item -LiteralPath $path).VersionInfo.FileVersionRaw
            return (Test-SWDistVersionCondition -Detection $Detection -Actual ([string]$fv))
        }
        'Registry' {
            $key  = [string](Get-SWDistProperty $Detection 'key' '')
            $name = [string](Get-SWDistProperty $Detection 'valueName' '')
            $op   = [string](Get-SWDistProperty $Detection 'operator' 'Exists')
            $expected = Get-SWDistProperty $Detection 'value'
            $item = Get-ItemProperty -Path $key -Name $name -ErrorAction SilentlyContinue
            if (-not $item) { return $false }
            $actual = $item.$name
            switch ($op) {
                'Exists'        { return $true }
                'Equals'        { return ([string]$actual -eq [string]$expected) }
                'VersionAtLeast'{ return ((Compare-SWDistVersion $actual $expected) -ge 0) }
                default         { return $false }
            }
        }
        'Script' {
            if (-not $ScriptPath -or -not (Test-Path -LiteralPath $ScriptPath)) { throw 'Detection-Skript fehlt im lokalen Cache.' }
            $p = Start-Process -FilePath "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe" `
                -ArgumentList @('-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass', '-File', "`"$ScriptPath`"") `
                -WindowStyle Hidden -Wait -PassThru
            return ($p.ExitCode -eq 0)
        }
        default { throw "Unbekannter Detection-Typ '$type'." }
    }
}

#endregion

#region Marker (nur Reporting/Self-Service, nie alleinige Detection)

function Get-SWDistMarker {
    param([Parameter(Mandatory)][string]$Id)
    $key = Join-Path (Join-Path $script:SWDistRegRoot 'Packages') $Id
    $item = Get-ItemProperty -Path $key -ErrorAction SilentlyContinue
    if (-not $item) { return $null }
    [pscustomobject]@{ Version = [string]$item.Version; Revision = [int]$item.Revision; Source = [string]$item.Source; InstalledAt = [string]$item.InstalledAt }
}

function Set-SWDistMarker {
    param([Parameter(Mandatory)][string]$Id, [string]$Version, [int]$Revision, [string]$Source)
    $key = Join-Path (Join-Path $script:SWDistRegRoot 'Packages') $Id
    if (-not (Test-Path $key)) { New-Item -Path $key -Force | Out-Null }
    Set-ItemProperty -Path $key -Name Version -Value $Version
    Set-ItemProperty -Path $key -Name Revision -Value $Revision -Type DWord
    Set-ItemProperty -Path $key -Name Source -Value $Source
    Set-ItemProperty -Path $key -Name InstalledAt -Value (Get-Date).ToString('s')
}

function Remove-SWDistMarker {
    param([Parameter(Mandatory)][string]$Id)
    $key = Join-Path (Join-Path $script:SWDistRegRoot 'Packages') $Id
    if (Test-Path $key) { Remove-Item -Path $key -Recurse -Force }
}

#endregion

#region Share-Verbindung

function Unprotect-SWDistSecret {
    <#
        Entschlüsselt das Share-Passwort (DPAPI, Bereich LocalMachine; Datei nur für SYSTEM/Admins lesbar).
    #>
    param([Parameter(Mandatory)][string]$Path)
    Add-Type -AssemblyName System.Security
    $data = Read-SWDistJson -Path $Path
    $entropy = [System.Text.Encoding]::UTF8.GetBytes('SWDist.Share.v1')
    $bytes = [System.Security.Cryptography.ProtectedData]::Unprotect(
        [Convert]::FromBase64String([string]$data.protected), $entropy,
        [System.Security.Cryptography.DataProtectionScope]::LocalMachine)
    [pscustomobject]@{ UserName = [string]$data.userName; Password = [System.Text.Encoding]::UTF8.GetString($bytes) }
}

function Connect-SWDistShare {
    <#
        Verbindet den Share ohne Laufwerksbuchstaben. Ohne Anmeldedatei wird nur die Erreichbarkeit geprüft
        (z. B. wenn der Share für das Computerkonto lesbar ist).
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingPlainTextForPassword', 'CredentialFile', Justification = 'Pfad zur DPAPI-geschützten Datei, kein Kennwort')]
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$SharePath, [string]$CredentialFile)
    if ($CredentialFile -and (Test-Path -LiteralPath $CredentialFile)) {
        $cred = Unprotect-SWDistSecret -Path $CredentialFile
        $existing = Get-SmbMapping -RemotePath $SharePath -ErrorAction SilentlyContinue
        if (-not $existing) {
            try {
                New-SmbMapping -RemotePath $SharePath -UserName $cred.UserName -Password $cred.Password -Persistent $false -ErrorAction Stop | Out-Null
            } catch {
                Write-SWDistLog "SMB-Verbindung zu $SharePath fehlgeschlagen: $($_.Exception.Message)" -Severity Warning -Component Share
                return $false
            } finally {
                $cred = $null
            }
        }
    }
    return (Test-Path -LiteralPath (Join-SWDistPath $SharePath 'Repository\Config\assignments.json'))
}

function Disconnect-SWDistShare {
    param([Parameter(Mandatory)][string]$SharePath)
    Remove-SmbMapping -RemotePath $SharePath -Force -UpdateProfile -ErrorAction SilentlyContinue
}

#endregion

#region Paketausführung

function Test-SWDistPendingReboot {
    # Ausstehender Neustart laut Windows (CBS, Windows Update, umbenannte Dateien).
    if (Test-Path -LiteralPath 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending') { return $true }
    if (Test-Path -LiteralPath 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired') { return $true }
    $sm = Get-ItemProperty -LiteralPath 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager' -Name PendingFileRenameOperations -ErrorAction SilentlyContinue
    return [bool]$sm
}

function Test-SWDistOnACPower {
    # $true ohne Akku (Desktop) oder wenn mindestens ein Akku am Netz hängt (BatteryStatus 2 = AC).
    $battery = @(Get-CimInstance -ClassName Win32_Battery -ErrorAction SilentlyContinue)
    if ($battery.Count -eq 0) { return $true }
    return (@($battery | Where-Object { [int]$_.BatteryStatus -eq 2 }).Count -gt 0)
}

function Test-SWDistRequirements {
    <#
        Prüft requirements aus package.json. Rückgabe: $null = erfüllt, sonst @{ Reason; Transient }.
        Transient = vorübergehend (Akku, ausstehender Neustart): später erneut versuchen, kein Fehlversuch.
        Preflight-Felder aus dem Tierheim-Framework: requireACPower, requireNoPendingReboot.
    #>
    param($Package, $Facts)
    $req = Get-SWDistProperty $Package 'requirements'
    if (-not $req) { return $null }
    $fail = { param($r, $t) [pscustomobject]@{ Reason = $r; Transient = [bool]$t } }
    $minBuild = Get-SWDistProperty $req 'minOsBuild'
    if ($minBuild -and [int]$Facts.OsBuild -lt [int]$minBuild) { return (& $fail "OS-Build $($Facts.OsBuild) < $minBuild" $false) }
    $arch = @(ConvertTo-SWDistArray (Get-SWDistProperty $req 'architecture'))
    if ($arch.Count -gt 0) {
        $mine = if ($Facts.Is64Bit) { 'x64' } else { 'x86' }
        if ($arch -notcontains $mine) { return (& $fail "Architektur $mine nicht unterstützt" $false) }
    }
    $freeMB = Get-SWDistProperty $req 'freeDiskMB'
    if ($freeMB) {
        $drive = Get-CimInstance Win32_LogicalDisk -Filter "DeviceID='$($env:SystemDrive)'"
        if ($drive -and ($drive.FreeSpace / 1MB) -lt [double]$freeMB) { return (& $fail "Zu wenig Speicher auf $($env:SystemDrive)" $false) }
    }
    if ([bool](Get-SWDistProperty $req 'requireACPower' $false) -and -not (Test-SWDistOnACPower)) {
        return (& $fail 'Gerät läuft auf Akku' $true)
    }
    if ([bool](Get-SWDistProperty $req 'requireNoPendingReboot' $false) -and (Test-SWDistPendingReboot)) {
        return (& $fail 'Neustart ausstehend' $true)
    }
    return $null
}

function Get-SWDistPackageCache {
    <#
        Kopiert package.zip in den lokalen Cache, prüft SHA-256 und entpackt. Rückgabe: Pfad des entpackten Pakets.
        Verweist package.json auf einen zentralen PSADT-Bootstrap ("bootstrap": { id, sha256 }), wird dessen
        Inhalt (Toolkit, Assets, Config, Strings, Invoke-AppDeployToolkit.exe) ergänzt, soweit das Paket ihn nicht selbst mitbringt.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]$Package,
        [Parameter(Mandatory)][string]$RepositoryPackageDir,
        [Parameter(Mandatory)][string]$CacheRoot,
        [string]$BootstrapRoot
    )
    $key = Get-SWDistPackageKey -Version $Package.version -Revision ([int](Get-SWDistProperty $Package 'revision' 1))
    $target = Join-Path (Join-Path $CacheRoot $Package.id) $key
    $zipLocal = Join-Path $target 'package.zip'
    $extract  = Join-Path $target 'pkg'
    $expected = [string](Get-SWDistProperty $Package 'sha256' '')
    if (-not $expected -or $expected -notmatch '^[0-9a-fA-F]{64}$') { throw 'package.json enthält keinen gültigen sha256.' }

    if (-not (Test-Path -LiteralPath $zipLocal) -or (Get-FileHash -LiteralPath $zipLocal -Algorithm SHA256).Hash -ne $expected.ToUpperInvariant()) {
        if (Test-Path -LiteralPath $target) { Remove-Item -LiteralPath $target -Recurse -Force }
        New-Item -Path $target -ItemType Directory -Force | Out-Null
        Write-SWDistLog "Lade $($Package.id) $key in den Cache" -Component Download
        Copy-Item -LiteralPath (Join-Path $RepositoryPackageDir 'package.zip') -Destination $zipLocal -Force
        $hash = (Get-FileHash -LiteralPath $zipLocal -Algorithm SHA256).Hash
        if ($hash -ne $expected.ToUpperInvariant()) {
            Remove-Item -LiteralPath $target -Recurse -Force
            throw "SHA-256 stimmt nicht: erwartet $expected, erhalten $hash"
        }
    }
    if (-not (Test-Path -LiteralPath $extract)) {
        # Erst vollständig in einen Arbeitsordner, dann umbenennen: ein abgebrochener Lauf hinterlässt kein halbes Paket.
        $work = "$extract.tmp"
        if (Test-Path -LiteralPath $work) { Remove-Item -LiteralPath $work -Recurse -Force }
        Expand-Archive -LiteralPath $zipLocal -DestinationPath $work -Force
        $bootstrap = Get-SWDistProperty $Package 'bootstrap'
        if ($bootstrap) {
            if (-not $BootstrapRoot) { throw 'Paket braucht einen Bootstrap, aber kein Bootstrap-Ordner angegeben.' }
            $bootDir = Get-SWDistBootstrapCache -Bootstrap $bootstrap -BootstrapRoot $BootstrapRoot -CacheRoot $CacheRoot
            Merge-SWDistBootstrap -BootstrapDir $bootDir -PackageDir $work
        }
        Rename-Item -LiteralPath $work -NewName (Split-Path $extract -Leaf)
    }
    return $extract
}

function Get-SWDistBootstrapCache {
    <#
        Holt Repository\Bootstrap\<id>\bootstrap.zip in den Cache (Cache\_bootstrap\<id>), prüft SHA-256 gegen den Wert
        aus package.json und entpackt. Rückgabe: Pfad des entpackten Bootstraps.
    #>
    param([Parameter(Mandatory)]$Bootstrap, [Parameter(Mandatory)][string]$BootstrapRoot, [Parameter(Mandatory)][string]$CacheRoot)
    $id = [string](Get-SWDistProperty $Bootstrap 'id' '')
    $expected = [string](Get-SWDistProperty $Bootstrap 'sha256' '')
    if (-not (Test-SWDistId $id)) { throw "Bootstrap-ID '$id' ungültig." }
    if ($expected -notmatch '^[0-9a-fA-F]{64}$') { throw "Bootstrap $id ohne gültigen sha256 in package.json." }
    $target = Join-Path (Join-Path $CacheRoot '_bootstrap') $id
    $zip = Join-Path $target 'bootstrap.zip'
    $dir = Join-Path $target 'content'
    if ((Test-Path -LiteralPath $zip) -and (Get-FileHash -LiteralPath $zip -Algorithm SHA256).Hash -eq $expected.ToUpperInvariant() -and (Test-Path -LiteralPath $dir)) {
        return $dir
    }
    if (Test-Path -LiteralPath $target) { Remove-Item -LiteralPath $target -Recurse -Force }
    New-Item -Path $target -ItemType Directory -Force | Out-Null
    Write-SWDistLog "Lade Bootstrap $id in den Cache" -Component Download
    Copy-Item -LiteralPath (Join-Path (Join-Path $BootstrapRoot $id) 'bootstrap.zip') -Destination $zip -Force
    $hash = (Get-FileHash -LiteralPath $zip -Algorithm SHA256).Hash
    if ($hash -ne $expected.ToUpperInvariant()) {
        Remove-Item -LiteralPath $target -Recurse -Force
        throw "Bootstrap $id`: SHA-256 stimmt nicht (erwartet $expected, erhalten $hash)."
    }
    Expand-Archive -LiteralPath $zip -DestinationPath $dir -Force
    return $dir
}

function Merge-SWDistBootstrap {
    # Kopiert Einträge der obersten Ebene des Bootstraps ins Paket, die dort noch fehlen (Paketdateien haben Vorrang).
    param([Parameter(Mandatory)][string]$BootstrapDir, [Parameter(Mandatory)][string]$PackageDir)
    foreach ($item in (Get-ChildItem -LiteralPath $BootstrapDir -Force)) {
        $dest = Join-Path $PackageDir $item.Name
        if (Test-Path -LiteralPath $dest) { continue }
        Copy-Item -LiteralPath $item.FullName -Destination $dest -Recurse -Force
    }
}

function Invoke-SWDistPsadt {
    <#
        Startet das PSADT-v4-Paket aus dem lokalen Cache und liefert den Exit-Code.
        NoDefer setzt SWDIST_NODEFER=1 (Konvention: das Paket lässt dann kein Verschieben zu).
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$PackagePath,
        [Parameter(Mandatory)][ValidateSet('Install', 'Uninstall', 'Repair')][string]$DeploymentType,
        [Parameter(Mandatory)][ValidateSet('Auto', 'Interactive', 'NonInteractive', 'Silent')][string]$DeployMode,
        [switch]$NoDefer,
        [int]$TimeoutMinutes = 60
    )
    $exe = Join-Path $PackagePath 'Invoke-AppDeployToolkit.exe'
    $ps1 = Join-Path $PackagePath 'Invoke-AppDeployToolkit.ps1'
    $argList = @('-DeploymentType', $DeploymentType, '-DeployMode', $DeployMode)
    if (Test-Path -LiteralPath $exe) {
        $file = $exe
    } elseif (Test-Path -LiteralPath $ps1) {
        $file = "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe"
        $argList = @('-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass', '-File', "`"$ps1`"") + $argList
    } else {
        throw 'Weder Invoke-AppDeployToolkit.exe noch .ps1 im Paket gefunden.'
    }

    $oldNoDefer = [Environment]::GetEnvironmentVariable('SWDIST_NODEFER', 'Process')
    [Environment]::SetEnvironmentVariable('SWDIST_NODEFER', $(if ($NoDefer) { '1' } else { $null }), 'Process')
    try {
        Write-SWDistLog "Starte: $file $($argList -join ' ') (NoDefer=$([bool]$NoDefer))" -Component PSADT
        $proc = Start-Process -FilePath $file -ArgumentList $argList -WorkingDirectory $PackagePath -WindowStyle Hidden -PassThru
        $null = $proc.Handle  # Handle halten, sonst ist ExitCode bei PS 5.1 gelegentlich leer
        if (-not $proc.WaitForExit($TimeoutMinutes * 60 * 1000)) {
            Write-SWDistLog "Zeitlimit $TimeoutMinutes Min. überschritten, beende Prozessbaum $($proc.Id)" -Severity Error -Component PSADT
            & "$env:SystemRoot\System32\taskkill.exe" /PID $proc.Id /T /F | Out-Null
            return 1460   # ERROR_TIMEOUT
        }
        return [int]$proc.ExitCode
    } finally {
        [Environment]::SetEnvironmentVariable('SWDIST_NODEFER', $oldNoDefer, 'Process')
    }
}

#endregion

#region Neustart

function Invoke-SWDistReboot {
    # Plant einen Neustart mit Vorwarnung für angemeldete Benutzer (abbrechbar per shutdown /a durch Admins).
    param([int]$DelaySeconds = 300, [string]$Message = 'Softwareverteilung: Der Computer wird zum Abschluss einer Installation neu gestartet. Bitte Arbeit speichern.')
    $text = $Message
    if ($text.Length -gt 500) { $text = $text.Substring(0, 500) }
    & "$env:SystemRoot\System32\shutdown.exe" /r /t $DelaySeconds /d p:4:1 /c $text | Out-Null
    return ($LASTEXITCODE -eq 0)
}

#endregion

#region Queue

function Get-SWDistQueueRequests {
    <#
        Liest Self-Service-Aufträge. Der Benutzer wird aus dem Dateibesitzer ermittelt,
        nicht aus dem Inhalt. Dateien werden nach dem Lesen gelöscht.
    #>
    param([Parameter(Mandatory)][string]$QueuePath)
    if (-not (Test-Path -LiteralPath $QueuePath)) { return @() }
    $result = New-Object System.Collections.Generic.List[object]
    foreach ($f in (Get-ChildItem -LiteralPath $QueuePath -Filter '*.json' -File | Sort-Object LastWriteTime | Select-Object -First 50)) {
        $owner = 'unbekannt'
        try { $owner = (Get-Acl -LiteralPath $f.FullName).Owner } catch { Write-Verbose "Besitzer von $($f.Name) nicht lesbar: $($_.Exception.Message)" }
        $req = $null
        try {
            if ($f.Length -le 4KB) { $req = Read-SWDistJson -Path $f.FullName }
        } catch {
            Write-SWDistLog "Queue-Datei $($f.Name) ist kein gültiges JSON" -Severity Warning -Component Queue
        }
        Remove-Item -LiteralPath $f.FullName -Force -ErrorAction SilentlyContinue
        if ($req) { $result.Add([pscustomobject]@{ File = $f.Name; User = $owner; Request = $req }) }
    }
    return $result.ToArray()
}

#endregion
