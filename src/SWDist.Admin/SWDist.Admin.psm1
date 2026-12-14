#Requires -Version 5.1
<#
    SWDist.Admin - Verwaltung von Repository, Paketen, Zuweisungen, Client-Register und Reporting.
    Nutzt die reine Logik aus SWDist.Agent (Targeting/Planung), damit Vorschau und Agent identisch rechnen.
    Kein Admin bearbeitet JSON auf dem Share von Hand (Kategorien, Wartungsfenster, Ringe: Settings.ps1): alle Schreibzugriffe sind atomar und versioniert.
#>

$agentPrivate = Join-Path (Split-Path $PSScriptRoot -Parent) 'SWDist.Agent\Private'
foreach ($f in @('Common.ps1', 'Targeting.ps1', 'Planning.ps1', 'Signing.ps1')) { . (Join-Path $agentPrivate $f) }
. (Join-Path $PSScriptRoot 'Tierheim.ps1')
. (Join-Path $PSScriptRoot 'Signing.ps1')
. (Join-Path $PSScriptRoot 'PackageVersion.ps1')
. (Join-Path $PSScriptRoot 'Settings.ps1')

$script:SWDistShare = $null

#region Grundlagen

function Set-SWDistShare {
    <#
    .SYNOPSIS
        Legt den Share für alle weiteren Admin-Befehle dieser Sitzung fest (z. B. \\fs01\SWDist$).
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Path)
    if (-not (Test-Path -LiteralPath (Join-Path $Path 'Repository'))) { throw "Unter $Path liegt kein SWDist-Repository. Initialize-SWDistRepository ausführen." }
    $script:SWDistShare = $Path
}

function Get-SWDistSharePath {
    param([string]$Share)
    if ($Share) { return $Share }
    if ($script:SWDistShare) { return $script:SWDistShare }
    throw 'Kein Share gesetzt. Set-SWDistShare -Path \\server\SWDist$ ausführen oder -Share angeben.'
}

function Get-SWDistConfigFile {
    param([Parameter(Mandatory)][string]$Name, [string]$Share)
    $s = Get-SWDistSharePath $Share
    $path = Join-SWDistPath $s "Repository\Config\$Name.json"
    $obj = Read-SWDistJson -Path $path
    if ($null -eq $obj) { throw "$path fehlt." }
    return $obj
}

function Save-SWDistConfigFile {
    <#
        Sichert die bisherige Datei nach Admin\History und schreibt die neue atomar.
    #>
    param([Parameter(Mandatory)][string]$Name, [Parameter(Mandatory)]$InputObject, [string]$Share)
    $s = Get-SWDistSharePath $Share
    $path = Join-SWDistPath $s "Repository\Config\$Name.json"
    if (Test-Path -LiteralPath $path) {
        $hist = Join-SWDistPath $s 'Admin\History'
        if (-not (Test-Path -LiteralPath $hist)) { New-Item -Path $hist -ItemType Directory -Force | Out-Null }
        Copy-Item -LiteralPath $path -Destination (Join-Path $hist ('{0}_{1}.json' -f $Name, (Get-Date).ToString('yyyyMMdd-HHmmss-fff'))) -Force
    }
    Write-SWDistSignedJson -Path $path -RelativePath "Repository/Config/$Name.json" -InputObject $InputObject -Share $s
}

function Initialize-SWDistRepository {
    <#
    .SYNOPSIS
        Legt die Ordnerstruktur und Standard-Config auf dem Share an (überschreibt nichts).
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param(
        [Parameter(Mandatory)][string]$Path,
        [string]$TemplatePath = (Join-Path (Split-Path (Split-Path $PSScriptRoot -Parent) -Parent) 'share-template')
    )
    if (-not (Test-Path -LiteralPath $TemplatePath)) { throw "Vorlage $TemplatePath nicht gefunden." }
    foreach ($item in (Get-ChildItem -LiteralPath $TemplatePath -Recurse)) {
        $rel = $item.FullName.Substring($TemplatePath.TrimEnd('\', '/').Length).TrimStart('\', '/')
        $dest = Join-Path $Path $rel
        if ($item.PSIsContainer) {
            if (-not (Test-Path -LiteralPath $dest)) { New-Item -Path $dest -ItemType Directory -Force | Out-Null }
        } elseif ($item.Name -ne '.gitkeep' -and -not (Test-Path -LiteralPath $dest)) {
            if ($PSCmdlet.ShouldProcess($dest, 'Datei anlegen')) { Copy-Item -LiteralPath $item.FullName -Destination $dest }
        }
    }
    $script:SWDistShare = $Path
    Write-Verbose "Repository unter $Path bereit."
}

#endregion

#region Pakete

function New-SWDistPackage {
    <#
    .SYNOPSIS
        Legt ein neues Paket in Admin\Staging an: PSADT-v4-Template (New-ADTTemplate) + package.json.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][ValidatePattern('^[a-z0-9][a-z0-9._-]{0,63}$')][string]$Id,
        [Parameter(Mandatory)][string]$Version,
        [string]$Name = $Id,
        [string]$Publisher = '',
        [string]$Description = '',
        [string]$CatalogCategory = 'Sonstiges',
        [string]$Share,
        [switch]$SkipTemplate
    )
    $s = Get-SWDistSharePath $Share
    $dir = Join-Path (Join-Path (Join-SWDistPath $s 'Admin\Staging') $Id) $Version
    if (Test-Path -LiteralPath (Join-Path $dir 'package.json')) { throw "$dir existiert bereits." }
    New-Item -Path $dir -ItemType Directory -Force | Out-Null

    $psadtVersion = $null
    if (-not $SkipTemplate) {
        $mod = Get-Module -ListAvailable PSAppDeployToolkit | Sort-Object Version -Descending | Select-Object -First 1
        if (-not $mod) { throw 'PSAppDeployToolkit-Modul nicht gefunden: Install-Module PSAppDeployToolkit -Scope CurrentUser (oder -SkipTemplate).' }
        Import-Module $mod.Path -Force
        New-ADTTemplate -Destination $dir -Name 'Source' | Out-Null
        $psadtVersion = $mod.Version.ToString()
        # PSADT-Logs an einen festen Ort, damit der Agent sie einsammelt und in die Inbox lädt.
        $cfgFile = Join-Path $dir 'Source\Config\config.psd1'
        if (Test-Path -LiteralPath $cfgFile) { Set-SWDistPsadtLogPath -ConfigFile $cfgFile | Out-Null }
        Write-Warning "Konvention für Deadlines: in Install-ADTDeployment nach `$saiwParams einfügen: if (`$env:SWDIST_NODEFER -eq '1') { `$saiwParams.Remove('AllowDefer'); `$saiwParams.Remove('DeferTimes') }"
    } else {
        New-Item -Path (Join-Path $dir 'Source') -ItemType Directory -Force | Out-Null
    }

    $pkg = [ordered]@{
        schemaVersion = 1
        id = $Id; name = $Name; publisher = $Publisher; version = $Version; revision = 1
        description = $Description; architecture = 'x64'; psadtVersion = $psadtVersion
        install   = [ordered]@{ deploymentType = 'Install'; deployMode = 'Auto' }
        uninstall = [ordered]@{ deploymentType = 'Uninstall'; deployMode = 'Silent' }
        repair    = [ordered]@{ deploymentType = 'Repair'; deployMode = 'Silent' }
        detection = [ordered]@{ type = 'UninstallEntry'; displayName = "$Name*"; minVersion = $Version }
        # Für Uninstall-Zuweisungen: jede Version zählt als vorhanden (auch ältere als die Mindestversion).
        uninstallDetection = [ordered]@{ type = 'UninstallEntry'; displayName = "$Name*" }
        requirements = [ordered]@{ minOsBuild = 19045; freeDiskMB = 200; architecture = @('x64') }
        dependencies = @()
        supersedes = @([ordered]@{ id = $Id; versionBelow = $Version; action = 'Upgrade' })
        maxRuntimeMinutes = 60
        catalog = [ordered]@{ visible = $true; category = $CatalogCategory; icon = $null }
    }
    Write-SWDistJson -Path (Join-Path $dir 'package.json') -InputObject $pkg
    Get-Item -LiteralPath $dir
}

function Set-SWDistPsadtLogPath {
    <#
        Setzt in der config.psd1 eines PSADT-v4-Pakets Toolkit.LogPath und MSI.LogPath auf den SWDist-Logordner.
        In 4.1 steht der MSI-Abschnitt (LogPath = '') vor dem Toolkit-Abschnitt, deshalb werden alle
        LogPath-Zeilen ersetzt, nicht nur die erste. LogPathNoAdminRights bleibt unverändert (Agent läuft als SYSTEM).
        Rückgabe: Anzahl ersetzter Zeilen.
    #>
    param(
        [Parameter(Mandatory)][string]$ConfigFile,
        [string]$LogPath = 'C:\ProgramData\SWDist\Logs\PSADT'
    )
    $file = Resolve-SWDistFsPath $ConfigFile
    $cfgText = [System.IO.File]::ReadAllText($file)
    $rx = New-Object System.Text.RegularExpressions.Regex("(?m)^(\s*)LogPath\s*=\s*'[^']*'")
    $count = $rx.Matches($cfgText).Count
    if ($count -eq 0) {
        Write-Warning "LogPath in $ConfigFile nicht gefunden. Bitte Toolkit.LogPath und MSI.LogPath manuell auf $LogPath setzen."
        return 0
    }
    $cfgText = $rx.Replace($cfgText, ('$1LogPath = ''{0}''' -f $LogPath.Replace('$', '$$')))
    [System.IO.File]::WriteAllText($file, $cfgText, (New-Object System.Text.UTF8Encoding($true)))
    return $count
}

function Test-SWDistPackageDefinition {
    <#
    .SYNOPSIS
        Prüft package.json (Schema-Light, da PS 5.1 kein Test-Json hat). Rückgabe: Liste von Fehlern.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Package)
    $errors = New-Object System.Collections.Generic.List[string]
    $id = [string](Get-SWDistProperty $Package 'id' '')
    if (-not (Test-SWDistId $id)) { $errors.Add("id '$id' ungültig (nur a-z, 0-9, . _ -)") }
    if (-not (Get-SWDistProperty $Package 'version')) { $errors.Add('version fehlt') }
    if ([int](Get-SWDistProperty $Package 'revision' 0) -lt 1) { $errors.Add('revision muss >= 1 sein') }
    $types = @{
        MsiProductCode = @('productCode'); UninstallEntry = @(); File = @('path')
        Registry = @('key', 'valueName'); Script = @('sha256')
    }
    # detection ist Pflicht, uninstallDetection optional (gilt nur für Uninstall-Zuweisungen und deren Erfolgskontrolle).
    foreach ($section in @('detection', 'uninstallDetection')) {
        $det = Get-SWDistProperty $Package $section
        if ($null -eq $det) {
            if ($section -eq 'detection') { $errors.Add('detection fehlt') }
            continue
        }
        $dt = [string](Get-SWDistProperty $det 'type' '')
        if (-not $types.ContainsKey($dt)) {
            $errors.Add("$section.type '$dt' unbekannt ($($types.Keys -join ', '))")
            continue
        }
        foreach ($f in $types[$dt]) { if (-not (Get-SWDistProperty $det $f)) { $errors.Add("$section.$f fehlt") } }
        if ($dt -eq 'UninstallEntry' -and -not (Get-SWDistProperty $det 'displayName') -and -not (Get-SWDistProperty $det 'displayNameRegex')) { $errors.Add("$section.displayName oder $section.displayNameRegex fehlt") }
        if ($dt -eq 'MsiProductCode' -and [string](Get-SWDistProperty $det 'productCode') -notmatch '^\{[0-9A-Fa-f-]{36}\}$') { $errors.Add("$section.productCode ist keine GUID in {}") }
        if ($dt -eq 'Script' -and [string](Get-SWDistProperty $det 'file' 'detect.ps1') -notmatch '^[A-Za-z0-9][A-Za-z0-9._-]{0,63}\.ps1$') { $errors.Add("$section.file ist kein gültiger Skriptname") }
    }
    foreach ($section in @('install', 'uninstall', 'repair')) {
        $mode = [string](Get-SWDistProperty (Get-SWDistProperty $Package $section) 'deployMode' 'Auto')
        if ($mode -notin @('Auto', 'Interactive', 'NonInteractive', 'Silent')) { $errors.Add("$section.deployMode '$mode' ungültig") }
    }
    foreach ($dep in (ConvertTo-SWDistArray (Get-SWDistProperty $Package 'dependencies'))) {
        if (-not (Test-SWDistId ([string]$dep))) { $errors.Add("Abhängigkeit '$dep' ungültig") }
    }
    return $errors.ToArray()
}

function Publish-SWDistPackage {
    <#
    .SYNOPSIS
        Veröffentlicht ein Paket aus Admin\Staging nach Repository\Packages\<Id>\<Version>-r<Revision>.
    .DESCRIPTION
        Packt Source\ als ZIP, berechnet SHA-256, kopiert zuerst die Dateien und schreibt package.json zuletzt.
        Veröffentlichte Versionen sind unveränderlich: Korrekturen bekommen eine neue Revision.
        Legt keine Zuweisung an.
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param(
        [Parameter(Mandatory)][string]$Path,
        [int]$Revision,
        # Zentraler PSADT-Bootstrap (Publish-SWDistBootstrap). Nötig, wenn Source\ kein PSAppDeployToolkit enthält.
        [string]$Bootstrap,
        [string]$Share
    )
    $s = Get-SWDistSharePath $Share
    $pkg = Read-SWDistJson -Path (Join-Path $Path 'package.json')
    if (-not $pkg) { throw "package.json in $Path fehlt." }
    if ($Revision) { $pkg.revision = $Revision }
    # Detection-Skripte: Hash vor der Prüfung eintragen (Test-SWDistPackageDefinition verlangt sha256 bei Typ Script).
    $scriptFiles = New-Object System.Collections.Generic.List[string]
    foreach ($section in @('detection', 'uninstallDetection')) {
        $rule = Get-SWDistProperty $pkg $section
        if ([string](Get-SWDistProperty $rule 'type' '') -ne 'Script') { continue }
        $file = [string](Get-SWDistProperty $rule 'file' 'detect.ps1')
        if ($file -notmatch '^[A-Za-z0-9][A-Za-z0-9._-]{0,63}\.ps1$') { throw "$section.file '$file' ist kein gültiger Skriptname." }
        $detect = Join-Path $Path $file
        if (-not (Test-Path -LiteralPath $detect)) { throw "$file fehlt ($section)." }
        $rule | Add-Member -NotePropertyName sha256 -NotePropertyValue (Get-FileHash -LiteralPath $detect -Algorithm SHA256).Hash -Force
        if (-not $scriptFiles.Contains($file)) { $scriptFiles.Add($file) }
    }
    if ([string](Get-SWDistProperty $pkg.detection 'type' '') -eq 'Script' -and -not (Get-SWDistProperty $pkg 'uninstallDetection')) {
        Write-Warning "$($pkg.id): Script-Detection ohne uninstallDetection. Prüft detect.ps1 eine Mindestversion, bleiben ältere Versionen bei einer Uninstall-Zuweisung unerkannt."
    }
    $errors = @(Test-SWDistPackageDefinition -Package $pkg)
    if ($errors.Count) { throw ("package.json ungültig:`n - " + ($errors -join "`n - ")) }

    $source = Join-Path $Path 'Source'
    if (-not (Test-Path -LiteralPath (Join-Path $source 'Invoke-AppDeployToolkit.ps1'))) { throw "Source\Invoke-AppDeployToolkit.ps1 fehlt in $Path." }
    if (-not $Bootstrap) { $Bootstrap = [string](Get-SWDistProperty (Get-SWDistProperty $pkg 'bootstrap') 'id' '') }
    if ($Bootstrap) {
        $bj = Read-SWDistJson -Path (Join-SWDistPath $s "Repository\Bootstrap\$Bootstrap\bootstrap.json")
        if (-not $bj) { throw "Bootstrap '$Bootstrap' ist nicht veröffentlicht (Publish-SWDistBootstrap)." }
        $pkg | Add-Member -NotePropertyName bootstrap -NotePropertyValue ([pscustomobject]@{ id = $Bootstrap; sha256 = [string]$bj.sha256 }) -Force
        if ($bj.psadtVersion) { $pkg | Add-Member -NotePropertyName psadtVersion -NotePropertyValue ([string]$bj.psadtVersion) -Force }
    } elseif (-not (Test-Path -LiteralPath (Join-Path $source 'PSAppDeployToolkit'))) {
        throw "Source\ enthält kein PSAppDeployToolkit. Mit -Bootstrap einen zentralen Bootstrap angeben."
    }
    $problems = @(Test-SWDistPackageReadiness -Path $Path -Package $pkg)
    if ($problems.Count) { throw ("Paket nicht veröffentlichungsbereit:`n - " + ($problems -join "`n - ")) }
    $key = Get-SWDistPackageKey -Version $pkg.version -Revision ([int]$pkg.revision)
    $target = Join-Path (Join-Path (Join-SWDistPath $s 'Repository\Packages') $pkg.id) $key
    if (Test-Path -LiteralPath $target) { throw "$target existiert bereits. Für Korrekturen -Revision erhöhen." }
    if (-not $PSCmdlet.ShouldProcess($target, 'Paket veröffentlichen')) { return }

    $tmpZip = Join-Path ([System.IO.Path]::GetTempPath()) ("swdist_{0}.zip" -f [guid]::NewGuid().ToString('N'))
    try {
        Compress-Archive -Path (Join-Path $source '*') -DestinationPath $tmpZip -CompressionLevel Optimal
        $hash = (Get-FileHash -LiteralPath $tmpZip -Algorithm SHA256).Hash

        # Erst in einen temporären Ordner, dann umbenennen: Clients sehen nie eine halbe Version.
        $staging = "$target.publishing"
        New-Item -Path $staging -ItemType Directory -Force | Out-Null
        Copy-Item -LiteralPath $tmpZip -Destination (Join-Path $staging 'package.zip')
        if ((Get-FileHash -LiteralPath (Join-Path $staging 'package.zip') -Algorithm SHA256).Hash -ne $hash) { throw 'Hash nach dem Kopieren abweichend.' }
        [System.IO.File]::WriteAllText((Resolve-SWDistFsPath (Join-Path $staging 'package.zip.sha256')), $hash)
        foreach ($file in $scriptFiles) { Copy-Item -LiteralPath (Join-Path $Path $file) -Destination $staging }

        $pkg | Add-Member -NotePropertyName sha256 -NotePropertyValue $hash -Force
        $pkg | Add-Member -NotePropertyName publishedAt -NotePropertyValue (Get-Date).ToString('s') -Force
        # Signiert wird der Zielpfad, unter dem der Agent die Datei liest; .sig liegt vor dem Umbenennen bereit.
        Write-SWDistSignedJson -Path (Join-Path $staging 'package.json') -RelativePath "Repository/Packages/$($pkg.id)/$key/package.json" -InputObject $pkg -Share $s
        Rename-Item -LiteralPath $staging -NewName (Split-Path $target -Leaf)
    } finally {
        Remove-Item -LiteralPath $tmpZip -Force -ErrorAction SilentlyContinue
    }

    Update-SWDistCatalog -Package $pkg -IconPath (Join-Path $Path 'icon.png') -Share $s
    Write-Verbose "Veröffentlicht: $($pkg.id) $key"
    [pscustomobject]@{ Id = $pkg.id; Version = $pkg.version; Revision = $pkg.revision; Path = $target; Sha256 = $hash }
}

function Publish-SWDistBootstrap {
    <#
    .SYNOPSIS
        Veröffentlicht einen zentralen PSADT-Bootstrap nach Repository\Bootstrap\<Id> (bootstrap.zip + bootstrap.json).
    .DESCRIPTION
        Der Bootstrap enthält alles, was jedes PSADT-v4-Paket gleich hat: PSAppDeployToolkit, PSAppDeployToolkit.Extensions,
        Assets, Config, Strings, Invoke-AppDeployToolkit.exe. Pakete bringen dann nur noch ihr Invoke-AppDeployToolkit.ps1,
        Files und SupportFiles mit. Der Agent ergänzt den Bootstrap im lokalen Cache (Paketdateien haben Vorrang).
        Veröffentlichte Bootstraps sind unveränderlich: für eine neue PSADT-Version eine neue Id verwenden.
    .EXAMPLE
        Publish-SWDistBootstrap -Path C:\Repo\Framework\Bootstrap\PackageScaffold -Id psadt-4.1.8
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param(
        [Parameter(Mandatory)][string]$Path,
        [Parameter(Mandatory)][ValidatePattern('^[a-z0-9][a-z0-9._-]{0,63}$')][string]$Id,
        [string]$Share
    )
    $s = Get-SWDistSharePath $Share
    if (-not (Test-Path -LiteralPath (Join-Path $Path 'PSAppDeployToolkit'))) { throw "$Path enthält keinen Ordner PSAppDeployToolkit." }
    $target = Join-SWDistPath $s "Repository\Bootstrap\$Id"
    if (Test-Path -LiteralPath $target) { throw "Bootstrap $Id existiert bereits. Für Änderungen eine neue Id verwenden." }
    if (-not $PSCmdlet.ShouldProcess($target, 'Bootstrap veröffentlichen')) { return }

    $psadtVersion = $null
    $psd1 = Join-Path $Path 'PSAppDeployToolkit\PSAppDeployToolkit.psd1'
    if (Test-Path -LiteralPath $psd1) {
        $m = [regex]::Match([System.IO.File]::ReadAllText((Resolve-SWDistFsPath $psd1)), "ModuleVersion\s*=\s*'([^']+)'")
        if ($m.Success) { $psadtVersion = $m.Groups[1].Value }
    }
    $items = @(Get-ChildItem -LiteralPath $Path -Force | Where-Object { $_.Name -notin @('Invoke-AppDeployToolkit.ps1', 'Files', 'SupportFiles', 'bootstrap.json') })
    $tmpZip = Join-Path ([System.IO.Path]::GetTempPath()) ("swdist_boot_{0}.zip" -f [guid]::NewGuid().ToString('N'))
    try {
        Compress-Archive -Path ($items | ForEach-Object { $_.FullName }) -DestinationPath $tmpZip -CompressionLevel Optimal
        $hash = (Get-FileHash -LiteralPath $tmpZip -Algorithm SHA256).Hash
        $staging = "$target.publishing"
        New-Item -Path $staging -ItemType Directory -Force | Out-Null
        Copy-Item -LiteralPath $tmpZip -Destination (Join-Path $staging 'bootstrap.zip')
        if ((Get-FileHash -LiteralPath (Join-Path $staging 'bootstrap.zip') -Algorithm SHA256).Hash -ne $hash) { throw 'Hash nach dem Kopieren abweichend.' }
        $info = [pscustomobject]@{ schemaVersion = 1; id = $Id; psadtVersion = $psadtVersion; sha256 = $hash; publishedAt = (Get-Date).ToString('s')
            contents = @($items | ForEach-Object { $_.Name }) }
        Write-SWDistJson -Path (Join-Path $staging 'bootstrap.json') -InputObject $info
        Rename-Item -LiteralPath $staging -NewName (Split-Path $target -Leaf)
    } finally {
        Remove-Item -LiteralPath $tmpZip -Force -ErrorAction SilentlyContinue
    }
    $info
}

function Get-SWDistBootstrap {
    [CmdletBinding()]
    param([string]$Share)
    $s = Get-SWDistSharePath $Share
    foreach ($d in (Get-ChildItem -LiteralPath (Join-SWDistPath $s 'Repository\Bootstrap') -Directory -ErrorAction SilentlyContinue | Where-Object Name -notlike '*.publishing')) {
        Read-SWDistJson -Path (Join-Path $d.FullName 'bootstrap.json')
    }
}

function Update-SWDistCatalog {
    # Aktualisiert Catalog\catalog.json mit den Anzeigedaten eines Pakets.
    param([Parameter(Mandatory)]$Package, [string]$IconPath, [string]$Share)
    $s = Get-SWDistSharePath $Share
    $file = Join-SWDistPath $s 'Repository\Catalog\catalog.json'
    $catalog = Read-SWDistJson -Path $file
    $list = New-Object System.Collections.Generic.List[object]
    foreach ($p in (ConvertTo-SWDistArray (Get-SWDistProperty $catalog 'packages'))) { if ($p.id -ne $Package.id) { $list.Add($p) } }
    $c = Get-SWDistProperty $Package 'catalog'
    $icon = $null
    if ($IconPath -and (Test-Path -LiteralPath $IconPath)) {
        $icon = "$($Package.id).png"
        Copy-Item -LiteralPath $IconPath -Destination (Join-SWDistPath $s "Repository\Catalog\icons\$icon") -Force
    }
    $list.Add([pscustomobject]@{
        id = $Package.id; name = $Package.name; publisher = (Get-SWDistProperty $Package 'publisher' '')
        description = (Get-SWDistProperty $Package 'description' ''); category = (Get-SWDistProperty $c 'category' 'Sonstiges')
        visible = [bool](Get-SWDistProperty $c 'visible' $true); icon = $icon; latestVersion = $Package.version
    })
    $sorted = @($list | Sort-Object id)
    Write-SWDistSignedJson -Path $file -RelativePath 'Repository/Catalog/catalog.json' -InputObject ([pscustomobject]@{ schemaVersion = 1; packages = $sorted }) -Share $s
}

function Get-SWDistPackage {
    <#
    .SYNOPSIS
        Listet veröffentlichte Pakete und Versionen.
    #>
    [CmdletBinding()]
    param([string]$Id = '*', [string]$Share)
    $s = Get-SWDistSharePath $Share
    foreach ($pkgDir in (Get-ChildItem -LiteralPath (Join-SWDistPath $s 'Repository\Packages') -Directory | Where-Object Name -like $Id)) {
        foreach ($verDir in (Get-ChildItem -LiteralPath $pkgDir.FullName -Directory | Where-Object Name -notlike '*.publishing')) {
            $p = Read-SWDistJson -Path (Join-Path $verDir.FullName 'package.json')
            if ($p) { [pscustomobject]@{ Id = $p.id; Version = $p.version; Revision = $p.revision; Name = $p.name; PublishedAt = $p.publishedAt; Path = $verDir.FullName } }
        }
    }
}

#endregion

#region Zuweisungen

function Get-SWDistAssignment {
    [CmdletBinding()]
    param([string]$Package = '*', [string]$Share)
    ConvertTo-SWDistArray (Get-SWDistConfigFile -Name assignments -Share $Share).assignments | Where-Object { $_.package -like $Package }
}

function Add-SWDistAssignment {
    <#
    .SYNOPSIS
        Weist ein Paket einer Kategorie zu. publishedAt = heute startet die Ring-Uhr.
    .DESCRIPTION
        Required, Available und Uninstall laufen über die Ringe (publishedAt + delayDays) und die Notbremse
        (Suspend-SWDistAssignment). Eine Deinstallation erreicht also zuerst Ring 0 und erst nach den
        Ring-Verzögerungen alle Clients. -Immediate gibt eine Deinstallation sofort für alle Ringe frei
        (Notfall); auch dann wirkt die Notbremse. Excluded wirkt immer sofort.
    .EXAMPLE
        Add-SWDistAssignment -Package 7zip -Version 24.09 -Category Alle -Intent Required -Deadline '2026-12-29T18:00'
    .EXAMPLE
        Add-SWDistAssignment -Package winrar -Category Alle -Intent Uninstall
    .EXAMPLE
        Add-SWDistAssignment -Package winrar -Category Alle -Intent Uninstall -Immediate
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][ValidatePattern('^[a-z0-9][a-z0-9._-]{0,63}$')][string]$Package,
        [string]$Version,
        [int]$Revision = 1,
        [Parameter(Mandatory)][string]$Category,
        [Parameter(Mandatory)][ValidateSet('Required', 'Available', 'Uninstall', 'Excluded')][string]$Intent,
        [datetime]$PublishedAt = (Get-Date).Date,
        [datetime]$Deadline,
        [hashtable]$RingOverrides,
        # Nur Uninstall: sofort für alle Ringe freigeben (die Notbremse gilt weiterhin).
        [switch]$Immediate,
        [string]$Share
    )
    $s = Get-SWDistSharePath $Share
    if ($Immediate -and $Intent -ne 'Uninstall') { throw '-Immediate gibt es nur für -Intent Uninstall.' }
    $categories = Get-SWDistConfigFile -Name categories -Share $s
    if (-not (ConvertTo-SWDistArray $categories.categories | Where-Object { $_.id -eq $Category })) { throw "Kategorie '$Category' existiert nicht in categories.json." }
    if ($Intent -in @('Required', 'Available')) {
        if (-not $Version) { throw "-Version ist für $Intent nötig." }
        $key = Get-SWDistPackageKey -Version $Version -Revision $Revision
        if (-not (Test-Path -LiteralPath (Join-SWDistPath $s "Repository\Packages\$Package\$key\package.json"))) { throw "Paket $Package $key ist nicht veröffentlicht." }
    }

    $cfg = Get-SWDistConfigFile -Name assignments -Share $s
    $list = New-Object System.Collections.Generic.List[object]
    foreach ($a in (ConvertTo-SWDistArray $cfg.assignments)) {
        $same = $a.package -eq $Package -and $a.category -eq $Category -and $a.intent -eq $Intent -and
            [string](Get-SWDistProperty $a 'version' '') -eq [string]$Version -and [int](Get-SWDistProperty $a 'revision' 1) -eq $Revision
        if ($same) { throw 'Diese Zuweisung existiert bereits (Set-SWDistAssignment bzw. Suspend-SWDistAssignment verwenden).' }
        $list.Add($a)
    }
    $new = [ordered]@{ package = $Package; category = $Category; intent = $Intent }
    if ($Version) { $new.version = $Version; $new.revision = $Revision }
    # Ring-Uhr: auch Uninstall braucht publishedAt, sonst würde die Deinstallation nie freigegeben.
    if ($Version -or $Intent -eq 'Uninstall') { $new.publishedAt = $PublishedAt.ToString('yyyy-MM-dd') }
    if ($Immediate) { $new.immediate = $true }
    if ($PSBoundParameters.ContainsKey('Deadline')) { $new.deadline = $Deadline.ToString('s') }
    if ($RingOverrides) {
        $ro = [ordered]@{}
        foreach ($k in $RingOverrides.Keys) { $ro[[string]$k] = ([datetime]$RingOverrides[$k]).ToString('s') }
        $new.ringOverrides = $ro
    }
    $new.halted = $false
    $list.Add([pscustomobject]$new)
    $cfg.assignments = $list.ToArray()
    Save-SWDistConfigFile -Name assignments -InputObject $cfg -Share $s
    [pscustomobject]$new
}

function Set-SWDistAssignment {
    <#
    .SYNOPSIS
        Ändert eine bestehende Zuweisung: Deadline, Ring-Overrides, publishedAt.
    .DESCRIPTION
        Ersetzt die Handbearbeitung von assignments.json, z. B. für Testplan B2 (Ring 2 vorziehen).
        Die Zuweisung muss über Package, Category und ggf. Version/Intent eindeutig sein.
    .EXAMPLE
        Set-SWDistAssignment -Package 7zip -Version 24.09 -Category Alle -RingOverrides @{ 2 = (Get-Date) }
    .EXAMPLE
        Set-SWDistAssignment -Package 7zip -Version 24.09 -Category Alle -ClearDeadline
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param(
        [Parameter(Mandatory)][string]$Package,
        [Parameter(Mandatory)][string]$Category,
        [string]$Version,
        [ValidateSet('Required', 'Available', 'Uninstall', 'Excluded')][string]$Intent,
        [datetime]$Deadline,
        [switch]$ClearDeadline,
        [hashtable]$RingOverrides,
        [switch]$ClearRingOverrides,
        [datetime]$PublishedAt,
        # Nur Uninstall: sofort für alle Ringe freigeben bzw. diese Freigabe zurücknehmen.
        [switch]$Immediate,
        [switch]$ClearImmediate,
        [string]$Share
    )
    $s = Get-SWDistSharePath $Share
    $cfg = Get-SWDistConfigFile -Name assignments -Share $s
    $hits = @(ConvertTo-SWDistArray $cfg.assignments | Where-Object {
        $_.package -eq $Package -and $_.category -eq $Category -and
        ((-not $Version) -or [string](Get-SWDistProperty $_ 'version' '') -eq $Version) -and
        ((-not $Intent) -or $_.intent -eq $Intent)
    })
    if ($hits.Count -eq 0) { throw 'Keine passende Zuweisung gefunden.' }
    if ($hits.Count -gt 1) { throw "$($hits.Count) Zuweisungen passen. -Version bzw. -Intent angeben." }
    $a = $hits[0]

    if ($ClearDeadline) { $a.PSObject.Properties.Remove('deadline') }
    elseif ($PSBoundParameters.ContainsKey('Deadline')) { $a | Add-Member -NotePropertyName deadline -NotePropertyValue $Deadline.ToString('s') -Force }
    if ($ClearRingOverrides) { $a.PSObject.Properties.Remove('ringOverrides') }
    elseif ($RingOverrides) {
        $ro = [ordered]@{}
        $old = Get-SWDistProperty $a 'ringOverrides'
        if ($old) { foreach ($p in $old.PSObject.Properties) { $ro[$p.Name] = $p.Value } }
        foreach ($k in $RingOverrides.Keys) { $ro[[string]$k] = ([datetime]$RingOverrides[$k]).ToString('s') }
        $a | Add-Member -NotePropertyName ringOverrides -NotePropertyValue ([pscustomobject]$ro) -Force
    }
    if ($PSBoundParameters.ContainsKey('PublishedAt')) { $a | Add-Member -NotePropertyName publishedAt -NotePropertyValue $PublishedAt.ToString('yyyy-MM-dd') -Force }
    if ($Immediate) {
        if ($a.intent -ne 'Uninstall') { throw '-Immediate gibt es nur für Uninstall-Zuweisungen.' }
        $a | Add-Member -NotePropertyName immediate -NotePropertyValue $true -Force
    } elseif ($ClearImmediate) { $a.PSObject.Properties.Remove('immediate') }

    if ($PSCmdlet.ShouldProcess("$Package/$Category", 'Zuweisung ändern')) {
        Save-SWDistConfigFile -Name assignments -InputObject $cfg -Share $s
    }
    $a
}

function Set-SWDistAssignmentHalted {
    param([string]$Package, [string]$Version, [string]$Category, [bool]$Halted, [string]$Share)
    $s = Get-SWDistSharePath $Share
    $cfg = Get-SWDistConfigFile -Name assignments -Share $s
    $hit = 0
    foreach ($a in (ConvertTo-SWDistArray $cfg.assignments)) {
        if ($a.package -ne $Package) { continue }
        if ($Version -and [string](Get-SWDistProperty $a 'version' '') -ne $Version) { continue }
        if ($Category -and $a.category -ne $Category) { continue }
        $a | Add-Member -NotePropertyName halted -NotePropertyValue $Halted -Force
        $hit++
    }
    if (-not $hit) { throw 'Keine passende Zuweisung gefunden.' }
    Save-SWDistConfigFile -Name assignments -InputObject $cfg -Share $s
    Write-Verbose "$hit Zuweisung(en) halted=$Halted"
}

function Suspend-SWDistAssignment {
    <#
    .SYNOPSIS
        Notbremse: hält den Rollout an (halted = true). Installierte Clients bleiben, alle anderen warten.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Package, [string]$Version, [string]$Category, [string]$Share)
    Set-SWDistAssignmentHalted -Package $Package -Version $Version -Category $Category -Halted $true -Share $Share
}

function Resume-SWDistAssignment {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Package, [string]$Version, [string]$Category, [string]$Share)
    Set-SWDistAssignmentHalted -Package $Package -Version $Version -Category $Category -Halted $false -Share $Share
}

function Remove-SWDistAssignment {
    [CmdletBinding(SupportsShouldProcess)]
    param([Parameter(Mandatory)][string]$Package, [string]$Version, [Parameter(Mandatory)][string]$Category, [string]$Intent, [string]$Share)
    $s = Get-SWDistSharePath $Share
    $cfg = Get-SWDistConfigFile -Name assignments -Share $s
    $keep = @(ConvertTo-SWDistArray $cfg.assignments | Where-Object {
        -not ($_.package -eq $Package -and $_.category -eq $Category -and
              ((-not $Version) -or [string](Get-SWDistProperty $_ 'version' '') -eq $Version) -and
              ((-not $Intent) -or $_.intent -eq $Intent))
    })
    $removed = @($cfg.assignments).Count - $keep.Count
    if ($removed -and $PSCmdlet.ShouldProcess("$Package/$Category", "$removed Zuweisung(en) entfernen")) {
        $cfg.assignments = $keep
        Save-SWDistConfigFile -Name assignments -InputObject $cfg -Share $s
    }
}

#endregion

#region Client-Register

function Get-SWDistClient {
    [CmdletBinding()]
    param([string]$Hostname = '*', [string]$Share)
    ConvertTo-SWDistArray (Get-SWDistConfigFile -Name clients -Share $Share).clients | Where-Object { $_.hostname -like $Hostname }
}

function Set-SWDistClient {
    <#
    .SYNOPSIS
        Pflegt Ring und Kategorien eines Clients im Register (Schlüssel ist die ClientId).
    .EXAMPLE
        Set-SWDistClient -Hostname PC-0142 -Ring 1 -AddCategory Buchhaltung
    .EXAMPLE
        Set-SWDistClient -Hostname PC-0142 -Pin @{ gimp = '3.0.4' } -Block vlc
        Pin: nur diese Version, unabhängig vom Ring. Block: Paket kommt auf diesem Client nie.
    #>
    [CmdletBinding(DefaultParameterSetName = 'Host')]
    param(
        [Parameter(Mandatory, ParameterSetName = 'Id')][string]$ClientId,
        [Parameter(Mandatory, ParameterSetName = 'Host')][string]$Hostname,
        [ValidateRange(0, 9)][int]$Ring = -1,
        [string[]]$AddCategory = @(),
        [string[]]$RemoveCategory = @(),
        [hashtable]$Pin = @{},
        [string[]]$RemovePin = @(),
        [string[]]$Block = @(),
        [string[]]$Unblock = @(),
        # Automatischer Neustart für diesen Client: On/Off übersteuert framework.json, Default entfernt die Übersteuerung.
        [ValidateSet('On', 'Off', 'Default')][string]$AutomaticReboot,
        [string]$Share
    )
    $s = Get-SWDistSharePath $Share
    $cfg = Get-SWDistConfigFile -Name clients -Share $s
    $known = @(ConvertTo-SWDistArray (Get-SWDistConfigFile -Name categories -Share $s).categories | ForEach-Object { $_.id })
    foreach ($c in $AddCategory) { if ($known -notcontains $c) { throw "Kategorie '$c' existiert nicht." } }
    $hits = @(ConvertTo-SWDistArray $cfg.clients | Where-Object {
        ($ClientId -and $_.clientId -eq $ClientId) -or ($Hostname -and $_.hostname -eq $Hostname) })
    if ($hits.Count -eq 0) { throw 'Client nicht im Register (neue Clients: Get-SWDistPendingClient / Approve-SWDistClient).' }
    if ($hits.Count -gt 1) { throw "Hostname '$Hostname' ist mehrdeutig. -ClientId verwenden." }
    $entry = $hits[0]
    if ($Ring -ge 0) { $entry.ring = $Ring }
    $cats = New-Object System.Collections.Generic.List[string]
    foreach ($c in (ConvertTo-SWDistArray $entry.categories)) { if ($RemoveCategory -notcontains $c) { $cats.Add($c) } }
    foreach ($c in $AddCategory) { if (-not $cats.Contains($c)) { $cats.Add($c) } }
    $entry.categories = $cats.ToArray()

    if ($Pin.Count -or $RemovePin.Count) {
        $pins = [ordered]@{}
        $old = Get-SWDistProperty $entry 'pins'
        if ($old) { foreach ($p in $old.PSObject.Properties) { if ($RemovePin -notcontains $p.Name) { $pins[$p.Name] = [string]$p.Value } } }
        foreach ($k in $Pin.Keys) {
            if (-not (Test-SWDistId ([string]$k))) { throw "Paket-ID '$k' ungültig." }
            $pins[[string]$k] = [string]$Pin[$k]
        }
        if ($pins.Count) { $entry | Add-Member -NotePropertyName pins -NotePropertyValue ([pscustomobject]$pins) -Force }
        else { $entry.PSObject.Properties.Remove('pins') }
    }
    if ($Block.Count -or $Unblock.Count) {
        $bl = New-Object System.Collections.Generic.List[string]
        foreach ($b in (ConvertTo-SWDistArray (Get-SWDistProperty $entry 'blockedPackages'))) { if ($Unblock -notcontains $b) { $bl.Add([string]$b) } }
        foreach ($b in $Block) {
            if (-not (Test-SWDistId $b)) { throw "Paket-ID '$b' ungültig." }
            if (-not $bl.Contains($b)) { $bl.Add($b) }
        }
        if ($bl.Count) { $entry | Add-Member -NotePropertyName blockedPackages -NotePropertyValue $bl.ToArray() -Force }
        else { $entry.PSObject.Properties.Remove('blockedPackages') }
    }
    switch ($AutomaticReboot) {
        'On'      { $entry | Add-Member -NotePropertyName automaticReboot -NotePropertyValue $true -Force }
        'Off'     { $entry | Add-Member -NotePropertyName automaticReboot -NotePropertyValue $false -Force }
        'Default' { $entry.PSObject.Properties.Remove('automaticReboot') }
    }
    Save-SWDistConfigFile -Name clients -InputObject $cfg -Share $s
    $entry
}

function Get-SWDistPendingClient {
    <#
    .SYNOPSIS
        Zeigt Selbstanmeldungen aus Inbox\register, die noch nicht im Register stehen.
    #>
    [CmdletBinding()]
    param([string]$Share)
    $s = Get-SWDistSharePath $Share
    $registered = @(ConvertTo-SWDistArray (Get-SWDistConfigFile -Name clients -Share $s).clients | ForEach-Object { $_.clientId })
    foreach ($f in (Get-ChildItem -LiteralPath (Join-SWDistPath $s 'Inbox\register') -Filter '*.json' -File -ErrorAction SilentlyContinue)) {
        try { $r = Read-SWDistJson -Path $f.FullName } catch { Write-Warning "$($f.Name) ungültig"; continue }
        if ($registered -contains $r.clientId) { continue }
        [pscustomobject]@{ ClientId = $r.clientId; Hostname = $r.hostname; Model = $r.model; Chassis = $r.chassis; Serial = $r.serialNumber; RegisteredAt = $r.registeredAt }
    }
}

function Approve-SWDistClient {
    <#
    .SYNOPSIS
        Übernimmt einen angemeldeten Client ins Register.
    .EXAMPLE
        Get-SWDistPendingClient | Approve-SWDistClient -Ring 1 -Category Alle, Buchhaltung
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory, ValueFromPipelineByPropertyName)][string]$ClientId,
        [Parameter(ValueFromPipelineByPropertyName)][string]$Hostname,
        [ValidateRange(0, 9)][int]$Ring = 2,
        [string[]]$Category = @('Alle'),
        [string]$Share
    )
    process {
        $s = Get-SWDistSharePath $Share
        if ($ClientId -notmatch '^[0-9a-fA-F-]{36}$') { throw "ClientId '$ClientId' ist keine GUID." }
        $cfg = Get-SWDistConfigFile -Name clients -Share $s
        $known = @(ConvertTo-SWDistArray (Get-SWDistConfigFile -Name categories -Share $s).categories | ForEach-Object { $_.id })
        foreach ($c in $Category) { if ($known -notcontains $c) { throw "Kategorie '$c' existiert nicht." } }
        $list = New-Object System.Collections.Generic.List[object]
        foreach ($c in (ConvertTo-SWDistArray $cfg.clients)) {
            if ($c.clientId -eq $ClientId) { throw "$ClientId steht bereits im Register." }
            $list.Add($c)
        }
        if (-not $Hostname) {
            $reg = Read-SWDistJson -Path (Join-SWDistPath $s "Inbox\register\$ClientId.json")
            if ($reg) { $Hostname = $reg.hostname }
        }
        $entry = [pscustomobject][ordered]@{ clientId = $ClientId; hostname = $Hostname; ring = $Ring; categories = @($Category) }
        $list.Add($entry)
        $cfg.clients = $list.ToArray()
        Save-SWDistConfigFile -Name clients -InputObject $cfg -Share $s
        $entry
    }
}

#endregion

#region Vorschau und Reporting

function Get-SWDistTargetPreview {
    <#
    .SYNOPSIS
        Zeigt, was ein Client zu einem Zeitpunkt bekommen würde - mit derselben Logik wie der Agent.
    .EXAMPLE
        Get-SWDistTargetPreview -Hostname PC-0142 -Date (Get-Date).AddDays(7)
    #>
    [CmdletBinding()]
    param(
        [string]$Hostname,
        [string]$ClientId,
        [datetime]$Date = (Get-Date),
        [string]$Chassis = 'Desktop',
        [int]$OsBuild = 26100,
        [hashtable]$Tags = @{},
        [string]$Share
    )
    $s = Get-SWDistSharePath $Share
    $clients = Get-SWDistConfigFile -Name clients -Share $s
    if (-not $ClientId -and $Hostname) {
        $hit = @(ConvertTo-SWDistArray $clients.clients | Where-Object { $_.hostname -eq $Hostname })
        if ($hit.Count -eq 1) { $ClientId = $hit[0].clientId }
    }
    if (-not $Hostname) { $Hostname = 'VORSCHAU' }
    # Echte Fakten des Clients verwenden, soweit er sie gemeldet hat (Status, Selbstanmeldung).
    # Explizit übergebene Parameter haben Vorrang.
    $status = $null; $reg = $null
    if ($ClientId) {
        try { $status = Read-SWDistJson -Path (Join-SWDistPath $s "Inbox\status\$ClientId.json") } catch { Write-Warning "Status von $ClientId ungültig." }
        try { $reg = Read-SWDistJson -Path (Join-SWDistPath $s "Inbox\register\$ClientId.json") } catch { Write-Warning "Registrierung von $ClientId ungültig." }
    }
    if ($status -and -not $PSBoundParameters.ContainsKey('OsBuild')) { $OsBuild = [int]$status.os.build }
    if ($reg -and -not $PSBoundParameters.ContainsKey('Chassis') -and $reg.chassis) { $Chassis = [string]$reg.chassis }
    if ($reg -and -not $PSBoundParameters.ContainsKey('Tags') -and $reg.tags) { $Tags = ConvertTo-SWDistHashtable $reg.tags }
    $manufacturer = ''; $model = ''
    if ($reg) { $manufacturer = [string]$reg.manufacturer; $model = [string]$reg.model }
    $facts = [pscustomobject]@{ ClientId = $ClientId; Hostname = $Hostname; Chassis = $Chassis; Manufacturer = $manufacturer; Model = $model
        OsCaption = ''; OsBuild = $OsBuild; Is64Bit = $true; Tags = $Tags }
    $identity = Resolve-SWDistIdentity -Facts $facts -Clients $clients -Categories (Get-SWDistConfigFile -Name categories -Share $s) -Rings (Get-SWDistConfigFile -Name rings -Share $s)
    $desired = @(Get-SWDistDesiredState -Assignments (Get-SWDistConfigFile -Name assignments -Share $s) -Identity $identity -Rings (Get-SWDistConfigFile -Name rings -Share $s) -Now $Date)
    [pscustomobject]@{ Identity = $identity; Desired = $desired }
}

function Get-SWDistClientStatus {
    <#
    .SYNOPSIS
        Gesamtsicht aller Clients aus Inbox\status.
    #>
    [CmdletBinding()]
    param([string]$Share)
    $s = Get-SWDistSharePath $Share
    foreach ($f in (Get-ChildItem -LiteralPath (Join-SWDistPath $s 'Inbox\status') -Filter '*.json' -File -ErrorAction SilentlyContinue)) {
        try { $st = Read-SWDistJson -Path $f.FullName } catch { Write-Warning "$($f.Name) ungültig"; continue }
        $pk = @(ConvertTo-SWDistArray $st.packages)
        [pscustomobject]@{
            Hostname = $st.hostname; ClientId = $st.clientId; Ring = $st.ring; Categories = ($st.categories -join ', ')
            LastRun = ConvertTo-SWDistDate $st.lastRun; Result = $st.lastRunResult; Registered = $st.registered
            Installed = @($pk | Where-Object state -eq 'Installed').Count
            Failed = @($pk | Where-Object state -eq 'Failed').Count
            Pending = @($pk | Where-Object state -in @('Pending', 'Deferred', 'PendingUninstall')).Count
            PendingReboot = $st.pendingReboot; AgentVersion = $st.agentVersion
        }
    }
}

function Get-SWDistStaleClients {
    [CmdletBinding()]
    param([int]$Days = 7, [string]$Share)
    Get-SWDistClientStatus -Share $Share | Where-Object { $_.LastRun -lt (Get-Date).AddDays(-$Days) }
}

function Get-SWDistPackageCompliance {
    <#
    .SYNOPSIS
        Stand eines Pakets je Ring: installiert, ausstehend, fehlgeschlagen.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Package, [string]$Share)
    $s = Get-SWDistSharePath $Share
    $rows = foreach ($f in (Get-ChildItem -LiteralPath (Join-SWDistPath $s 'Inbox\status') -Filter '*.json' -File -ErrorAction SilentlyContinue)) {
        $st = Read-SWDistJson -Path $f.FullName
        $p = ConvertTo-SWDistArray $st.packages | Where-Object { $_.id -eq $Package } | Select-Object -First 1
        [pscustomobject]@{ Ring = $st.ring; State = if ($p) { "$($p.state) $($p.version)" } else { 'NichtZuständig' } }
    }
    $rows | Group-Object Ring, State | Sort-Object Name | ForEach-Object {
        [pscustomobject]@{ Ring = $_.Group[0].Ring; State = $_.Group[0].State; Clients = $_.Count }
    }
}

function New-SWDistStatusReport {
    <#
    .SYNOPSIS
        Erzeugt einen eigenständigen HTML-Statusbericht aus Inbox\status (Clients, Pakete, Probleme).
    .EXAMPLE
        New-SWDistStatusReport -Path "$env:USERPROFILE\Desktop\SWDist-Status.html" | Invoke-Item
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Path,
        [int]$StaleDays = 7,
        [string]$Share
    )
    $s = Get-SWDistSharePath $Share
    $enc = { param($v) [System.Net.WebUtility]::HtmlEncode([string]$v) }
    $now = Get-Date
    $statuses = New-Object System.Collections.Generic.List[object]
    foreach ($f in (Get-ChildItem -LiteralPath (Join-SWDistPath $s 'Inbox\status') -Filter '*.json' -File -ErrorAction SilentlyContinue)) {
        try { $statuses.Add((Read-SWDistJson -Path $f.FullName)) } catch { Write-Warning "$($f.Name) ungültig" }
    }
    $pending = @(Get-SWDistPendingClient -Share $s)

    $clientRows = New-Object System.Text.StringBuilder
    $pkgStats = @{}
    $problems = New-Object System.Collections.Generic.List[string]
    foreach ($st in ($statuses | Sort-Object hostname)) {
        $pk = @(ConvertTo-SWDistArray $st.packages)
        $lastRun = ConvertTo-SWDistDate $st.lastRun
        $stale = ($null -eq $lastRun -or $lastRun -lt $now.AddDays(-$StaleDays))
        $failed = @($pk | Where-Object state -eq 'Failed')
        $cls = if ($stale -or $failed.Count -or $st.lastRunResult -ne 'Success') { 'warn' } else { 'ok' }
        [void]$clientRows.AppendFormat('<tr class="{0}"><td>{1}</td><td>{2}</td><td>{3}</td><td>{4}</td><td>{5}</td><td>{6}</td><td>{7}</td><td>{8}</td><td>{9}</td></tr>',
            $cls, (& $enc $st.hostname), (& $enc $st.ring), (& $enc (($st.categories) -join ', ')),
            (& $enc $(if ($lastRun) { $lastRun.ToString('dd.MM.yyyy HH:mm') } else { '-' })), (& $enc $st.lastRunResult),
            @($pk | Where-Object state -eq 'Installed').Count, $failed.Count, (& $enc $(if ($st.pendingReboot) { 'ja' } else { '' })), (& $enc $st.agentVersion))
        if ($stale) { $problems.Add("$($st.hostname): seit über $StaleDays Tagen nicht gemeldet") }
        foreach ($p in $pk) {
            if (-not $pkgStats.ContainsKey($p.id)) { $pkgStats[$p.id] = @{} }
            $state = [string]$p.state
            $pkgStats[$p.id][$state] = 1 + [int]$pkgStats[$p.id][$state]
            if ($state -eq 'Failed') { $problems.Add("$($st.hostname): $($p.id) $($p.version) fehlgeschlagen (Exit $($p.exitCode), Versuch $($p.attempts)) $($p.lastError)") }
        }
    }
    $states = @('Installed', 'Pending', 'Deferred', 'Failed', 'Available', 'PendingUninstall', 'Removed', 'Excluded')
    $pkgRows = New-Object System.Text.StringBuilder
    foreach ($id in ($pkgStats.Keys | Sort-Object)) {
        [void]$pkgRows.Append("<tr><td>$(& $enc $id)</td>")
        foreach ($stt in $states) { $n = [int]$pkgStats[$id][$stt]; [void]$pkgRows.Append($(if ($n) { "<td class=""n s-$stt"">$n</td>" } else { '<td class="n">·</td>' })) }
        [void]$pkgRows.Append('</tr>')
    }
    $problemHtml = if ($problems.Count) { '<ul>' + (($problems | ForEach-Object { "<li>$(& $enc $_)</li>" }) -join '') + '</ul>' } else { '<p>Keine Probleme.</p>' }
    $pendingHtml = if ($pending.Count) { '<p>' + $pending.Count + ' neue(r) Client(s) wartet auf Freigabe: ' + (& $enc (($pending | ForEach-Object Hostname) -join ', ')) + ' (Approve-SWDistClient)</p>' } else { '' }

    $html = @"
<!DOCTYPE html>
<html lang="de"><head><meta charset="utf-8"><title>SWDist Status</title>
<style>
body{font-family:Segoe UI,Arial,sans-serif;margin:24px;color:#222}h1{font-size:22px}h2{font-size:17px;margin-top:28px}
table{border-collapse:collapse;font-size:13px}th,td{border-bottom:1px solid #ddd;padding:5px 10px;text-align:left}th{background:#f3f3f3}
td.n{text-align:center}tr.warn td:first-child{border-left:4px solid #c0392b}tr.ok td:first-child{border-left:4px solid #27ae60}
.s-Failed{background:#f8d7da;font-weight:600}.s-Installed{background:#d4edda}.s-Pending,.s-Deferred{background:#fff3cd}.meta{color:#666;font-size:12px}
</style></head><body>
<h1>SWDist Statusbericht</h1>
<p class="meta">Erstellt $(& $enc $now.ToString('dd.MM.yyyy HH:mm')) · Share $(& $enc $s) · $($statuses.Count) Client(s)</p>
$pendingHtml
<h2>Probleme</h2>$problemHtml
<h2>Clients</h2>
<table><tr><th>Client</th><th>Ring</th><th>Kategorien</th><th>Letzter Lauf</th><th>Ergebnis</th><th>Installiert</th><th>Fehler</th><th>Neustart</th><th>Agent</th></tr>
$($clientRows.ToString())</table>
<h2>Pakete</h2>
<table><tr><th>Paket</th>$(($states | ForEach-Object { "<th>$_</th>" }) -join '')</tr>
$($pkgRows.ToString())</table>
</body></html>
"@
    [System.IO.File]::WriteAllText((Resolve-SWDistFsPath $Path), $html, (New-Object System.Text.UTF8Encoding($false)))
    Get-Item -LiteralPath $Path
}

#endregion

Export-ModuleMember -Function @(
    'Set-SWDistShare', 'Initialize-SWDistRepository',
    'New-SWDistPackage', 'Test-SWDistPackageDefinition', 'Publish-SWDistPackage', 'Get-SWDistPackage',
    'Get-SWDistAssignment', 'Add-SWDistAssignment', 'Set-SWDistAssignment', 'Suspend-SWDistAssignment', 'Resume-SWDistAssignment', 'Remove-SWDistAssignment',
    'Get-SWDistClient', 'Set-SWDistClient', 'Get-SWDistPendingClient', 'Approve-SWDistClient',
    'Get-SWDistTargetPreview', 'Get-SWDistClientStatus', 'Get-SWDistStaleClients', 'Get-SWDistPackageCompliance',
    'ConvertFrom-SWDistTierheimPackage', 'ConvertFrom-SWDistTierheimRepository', 'Import-SWDistTierheimCatalog', 'Get-SWDistTierheimClientMapping', 'Publish-SWDistBootstrap', 'Get-SWDistBootstrap', 'New-SWDistStatusReport',
    'New-SWDistSigningCertificate', 'Set-SWDistSigningCertificate', 'Enable-SWDistSigning', 'Update-SWDistSignature', 'Test-SWDistRepositorySignature',
    'New-SWDistPackageVersion', 'Get-SWDistInstallerVersion', 'Test-SWDistPackageReadiness',
    'Get-SWDistCategory', 'Add-SWDistCategory', 'Set-SWDistCategory', 'Remove-SWDistCategory', 'Get-SWDistMaintenanceWindow', 'Add-SWDistMaintenanceWindow', 'Remove-SWDistMaintenanceWindow', 'Get-SWDistRing', 'Set-SWDistRing'
)
