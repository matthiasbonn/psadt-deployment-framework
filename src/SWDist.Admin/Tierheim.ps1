#Requires -Version 5.1
<#
    SWDist.Admin - Übernahme aus dem Tierheim-Framework (psadt-deployment-framework).
    Konvertiert Tierheim-Paketordner (<Bereich>\<Paket>\<Version> mit Invoke-AppDeployToolkit.ps1, detection.ps1,
    package.json.txt) in SWDist-Staging-Pakete und den Tierheim-Katalog in Kategorien und Zuweisungen.
    Das Tierheim-Repository wird nur gelesen.
#>

$script:TierheimRingMap = @{ dev = 0; pilot = 1; broad = 2 }
$script:TierheimPlaceholders = @('Add Setup Files Here.txt', 'Add Supporting Files Here.txt')
$script:TierheimToolkitItems = @('PSAppDeployToolkit', 'PSAppDeployToolkit.Extensions', 'Assets', 'Config', 'Strings', 'Invoke-AppDeployToolkit.exe')

function ConvertTo-SWDistIdFromName {
    # "ClientConfig-ScreenLock" -> "clientconfig-screenlock", "Notepad++" -> "notepad"
    param([Parameter(Mandatory)][string]$Name)
    $id = ($Name.ToLowerInvariant() -replace '[^a-z0-9._-]', '-' -replace '-{2,}', '-').Trim('-', '.', '_')
    if ($id.Length -gt 64) { $id = $id.Substring(0, 64) }
    if (-not (Test-SWDistId $id)) { throw "Aus '$Name' lässt sich keine gültige Paket-ID bilden." }
    return $id
}

function Read-SWDistTierheimMetadata {
    <#
        Liest package.json.txt eines Tierheim-Paketordners und leitet SWDist-Id und -Version ab.
        Version: SoftwareVersion, wenn sie mit einer Ziffer beginnt; sonst ("Current") die Tierheim-PackageVersion.
    #>
    param([Parameter(Mandatory)][string]$Path)
    $warnings = New-Object System.Collections.Generic.List[string]
    $metaFile = Join-Path $Path 'package.json.txt'
    $meta = $null
    if (Test-Path -LiteralPath $metaFile) { $meta = Read-SWDistJson -Path $metaFile }
    $leaf = Split-Path $Path -Leaf
    $name = Split-Path (Split-Path $Path -Parent) -Leaf
    if (-not $meta) {
        $warnings.Add('package.json.txt fehlt: Name und Version aus dem Ordnerpfad abgeleitet')
        $meta = [pscustomobject]@{ PackageName = $name; PackageVersion = $leaf; SoftwareVersion = $leaf }
    }
    $pkgName = [string](Get-SWDistProperty $meta 'PackageName' $name)
    $softwareVersion = [string](Get-SWDistProperty $meta 'SoftwareVersion' '')
    $packageVersion = [string](Get-SWDistProperty $meta 'PackageVersion' $leaf)
    $version = $softwareVersion
    if ($version -notmatch '^\d') {
        $version = $packageVersion
        $warnings.Add("SoftwareVersion '$softwareVersion' ist keine feste Version: SWDist-Version = Paketversion $packageVersion. Für saubere Updates feste Installer-Versionen verwenden")
    }
    [pscustomobject]@{
        Id = ConvertTo-SWDistIdFromName $pkgName; Name = $pkgName; Version = $version; PackageVersion = $packageVersion
        Meta = $meta; Warnings = $warnings
    }
}

function ConvertFrom-SWDistTierheimPackage {
    <#
    .SYNOPSIS
        Übernimmt einen Tierheim-Paketordner als SWDist-Paket nach Admin\Staging\<id>\<version>.
    .DESCRIPTION
        - Source\ = Invoke-AppDeployToolkit.ps1, Files\, SupportFiles\ (ohne Platzhalterdateien)
        - detect.ps1 = detection.ps1 (Detection-Typ Script, exit 0 = installiert)
        - package.json aus package.json.txt (DeployMode Silent wie im Tierheim-Framework)
        - mit -Bootstrap verweist das Paket auf einen zentralen PSADT-Bootstrap (Publish-SWDistBootstrap)
        Danach prüfen und mit Publish-SWDistPackage veröffentlichen.
    .EXAMPLE
        ConvertFrom-SWDistTierheimPackage -Path C:\Repo\12-Tierheim\GIMP\1.0.0 -Bootstrap psadt-4.1.7
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param(
        [Parameter(Mandatory, ValueFromPipelineByPropertyName)][Alias('FullName')][string]$Path,
        [string]$Bootstrap,
        [switch]$Force,
        [string]$Share
    )
    process {
        $s = Get-SWDistSharePath $Share
        if (-not (Test-Path -LiteralPath (Join-Path $Path 'Invoke-AppDeployToolkit.ps1'))) { throw "$Path enthält kein Invoke-AppDeployToolkit.ps1." }
        if (-not (Test-Path -LiteralPath (Join-Path $Path 'detection.ps1'))) { throw "$Path enthält kein detection.ps1." }
        $info = Read-SWDistTierheimMetadata -Path $Path
        $warnings = $info.Warnings
        $meta = $info.Meta

        $dir = Join-Path (Join-Path (Join-SWDistPath $s 'Admin\Staging') $info.Id) $info.Version
        if (Test-Path -LiteralPath $dir) {
            if (-not $Force) { throw "$dir existiert bereits (-Force zum Überschreiben)." }
            if ($PSCmdlet.ShouldProcess($dir, 'Staging ersetzen')) { Remove-Item -LiteralPath $dir -Recurse -Force }
        }
        if (-not $PSCmdlet.ShouldProcess($dir, "Tierheim-Paket $($info.Name) übernehmen")) { return }
        $source = Join-Path $dir 'Source'
        New-Item -Path $source -ItemType Directory -Force | Out-Null

        $hasToolkit = $false
        foreach ($item in (Get-ChildItem -LiteralPath $Path -Force)) {
            if ($item.Name -in @('package.json.txt', 'package-manifest.json', 'detection.ps1')) { continue }
            if ($item.Name -like '* - Kopie*' -or $item.Name -like '*- Copy*') { $warnings.Add("Streukopie '$($item.Name)' nicht übernommen"); continue }
            if ($item.Name -eq 'PSAppDeployToolkit') { $hasToolkit = $true }
            if ($item.PSIsContainer -and $item.Name -in @('Files', 'SupportFiles')) {
                $destDir = Join-Path $source $item.Name
                New-Item -Path $destDir -ItemType Directory -Force | Out-Null
                foreach ($f in (Get-ChildItem -LiteralPath $item.FullName -Force)) {
                    if ($f.Name -in $script:TierheimPlaceholders) { continue }
                    Copy-Item -LiteralPath $f.FullName -Destination $destDir -Recurse -Force
                }
                continue
            }
            Copy-Item -LiteralPath $item.FullName -Destination $source -Recurse -Force
        }
        Copy-Item -LiteralPath (Join-Path $Path 'detection.ps1') -Destination (Join-Path $dir 'detect.ps1') -Force

        # Plausibilitätsprüfungen
        $installer = [string](Get-SWDistProperty $meta 'InstallerFile' '')
        if ($installer -and -not (Test-Path -LiteralPath (Join-Path (Join-Path $Path 'Files') $installer))) {
            $present = @(Get-ChildItem -LiteralPath (Join-Path $Path 'Files') -File -ErrorAction SilentlyContinue | Where-Object { $_.Name -notin $script:TierheimPlaceholders } | ForEach-Object Name)
            if ($present.Count) { $warnings.Add("Installer '$installer' laut package.json.txt fehlt, in Files liegt: $($present -join ', ')") }
            else { $warnings.Add("Installer '$installer' fehlt in Files (nicht in Git, vom Deployment-Share holen)") }
        }
        $detText = [System.IO.File]::ReadAllText((Resolve-SWDistFsPath (Join-Path $Path 'detection.ps1')))
        $m = [regex]::Match($detText, "minimumVersion\s*=\s*\[version\]\s*'([^']+)'")
        if ($m.Success -and $info.Version -match '^\d' -and (Compare-SWDistVersion $m.Groups[1].Value $info.Version) -ne 0) {
            $warnings.Add("detection.ps1 erwartet Version $($m.Groups[1].Value), package.json.txt nennt $($info.Version)")
        }
        $installerType = [string](Get-SWDistProperty $meta 'InstallerType' '')
        $isConfig = ($installerType -eq 'Configuration')
        if ($info.Name -like 'Role-*') { $warnings.Add('Rollen-Bündel: in SWDist besser als Kategorie mit eigenen Zuweisungen abbilden') }

        $deps = New-Object System.Collections.Generic.List[string]
        foreach ($d in (ConvertTo-SWDistArray (Get-SWDistProperty $meta 'Dependencies'))) {
            $leafName = ([string]$d -split '[\\/]')[-1]
            if ($leafName) { $deps.Add((ConvertTo-SWDistIdFromName $leafName)) }
        }
        $area = Split-Path (Split-Path (Split-Path $Path -Parent) -Parent) -Leaf
        $catalogCategory = ($area -replace '^\d+-', '')
        if (-not $catalogCategory) { $catalogCategory = 'Sonstiges' }
        $sizeMB = [int](Get-SWDistProperty $meta 'EstimatedSizeMB' 0)

        $pkg = [ordered]@{
            schemaVersion = 1
            id = $info.Id; name = $info.Name; publisher = ''; version = $info.Version; revision = 1
            description = [string](Get-SWDistProperty $meta 'Description' '')
            architecture = 'x64'; psadtVersion = $null
            install   = [ordered]@{ deploymentType = 'Install'; deployMode = 'Silent' }
            uninstall = [ordered]@{ deploymentType = 'Uninstall'; deployMode = 'Silent' }
            repair    = [ordered]@{ deploymentType = 'Repair'; deployMode = 'Silent' }
            detection = [ordered]@{ type = 'Script' }
            requirements = [ordered]@{ minOsBuild = 19045; freeDiskMB = [Math]::Max(200, $sizeMB * 2); architecture = @('x64') }
            dependencies = $deps.ToArray()
            supersedes = @()
            maxRuntimeMinutes = 60
            catalog = [ordered]@{ visible = (-not $isConfig -and $info.Name -notlike 'Role-*'); category = $catalogCategory; icon = $null }
            origin = [ordered]@{
                framework = 'Tierheim'; path = $Path; packageVersion = $info.PackageVersion; installerType = $installerType
                installerFile = $installer; sourceUrl = [string](Get-SWDistProperty $meta 'SourceUrl' ''); convertedAt = (Get-Date).ToString('s')
            }
        }
        if ($Bootstrap) { $pkg.bootstrap = [ordered]@{ id = $Bootstrap } }
        elseif (-not $hasToolkit) { $warnings.Add('Paket ohne eigenes PSAppDeployToolkit: beim Veröffentlichen -Bootstrap angeben') }
        Write-SWDistJson -Path (Join-Path $dir 'package.json') -InputObject $pkg

        foreach ($w in $warnings) { Write-Warning "$($info.Id): $w" }
        [pscustomobject]@{ Id = $info.Id; Name = $info.Name; Version = $info.Version; Path = $dir; Warnings = @($warnings) }
    }
}

function ConvertFrom-SWDistTierheimRepository {
    <#
    .SYNOPSIS
        Übernimmt alle Paketordner eines Tierheim-Repositories (<Bereich>\<Paket>\<Version>) nach Admin\Staging.
    .EXAMPLE
        ConvertFrom-SWDistTierheimRepository -RepositoryRoot C:\Repo -Bootstrap psadt-4.1.7 | Format-Table Id, Version, Warnings
    .EXAMPLE
        ConvertFrom-SWDistTierheimRepository -RepositoryRoot C:\Repo -Area '12-Tierheim' -WhatIf
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param(
        [Parameter(Mandatory)][string]$RepositoryRoot,
        [string[]]$Area = @('*'),
        [string]$Bootstrap,
        [switch]$Force,
        [string]$Share
    )
    $s = Get-SWDistSharePath $Share
    foreach ($areaDir in (Get-ChildItem -LiteralPath $RepositoryRoot -Directory | Where-Object { $_.Name -match '^\d+-' })) {
        if (-not ($Area | Where-Object { $areaDir.Name -like $_ })) { continue }
        foreach ($pkgDir in (Get-ChildItem -LiteralPath $areaDir.FullName -Directory | Where-Object Name -ne 'Framework')) {
            foreach ($verDir in (Get-ChildItem -LiteralPath $pkgDir.FullName -Directory)) {
                if (-not (Test-Path -LiteralPath (Join-Path $verDir.FullName 'Invoke-AppDeployToolkit.ps1'))) { continue }
                try {
                    ConvertFrom-SWDistTierheimPackage -Path $verDir.FullName -Bootstrap $Bootstrap -Force:$Force -Share $s
                } catch {
                    Write-Warning "$($verDir.FullName): $($_.Exception.Message)"
                    [pscustomobject]@{ Id = $null; Name = $pkgDir.Name; Version = $verDir.Name; Path = $verDir.FullName; Warnings = @("FEHLER: $($_.Exception.Message)") }
                }
            }
        }
    }
}

function Import-SWDistTierheimCatalog {
    <#
    .SYNOPSIS
        Übernimmt den Tierheim-Katalog (catalog.json) als Kategorien und Zuweisungen.
    .DESCRIPTION
        - Deployment Groups werden Register-Kategorien (Zuordnung je Client mit Approve-/Set-SWDistClient)
        - Ringe: dev = 0, pilot = 1, broad = 2. Jede Ring-Version wird eine Required-Zuweisung ohne publishedAt,
          freigegeben nur über ringOverrides für genau diese Ringe. Das entspricht dem Tierheim-Modell
          "Version je Ring, manuell hochschieben". Später kann auf die Zeitstaffel (publishedAt + delayDays) umgestellt werden.
        - enabled = false oder blockedVersions => Zuweisung angehalten (halted)
        Nicht veröffentlichte Pakete werden übersprungen (erst konvertieren und veröffentlichen).
    .EXAMPLE
        Import-SWDistTierheimCatalog -CatalogPath C:\Repo\12-Tierheim\Framework\Config\catalog.json -WhatIf
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param(
        [Parameter(Mandatory)][string]$CatalogPath,
        # Ordner, auf den die "folder"-Angaben des Katalogs relativ zeigen (Standard: zwei Ebenen über catalog.json)
        [string]$PackageRoot,
        [string]$Share
    )
    $s = Get-SWDistSharePath $Share
    $catalog = Read-SWDistJson -Path $CatalogPath
    if (-not $catalog) { throw "$CatalogPath fehlt oder ist leer." }
    if (-not $PackageRoot) { $PackageRoot = Split-Path (Split-Path (Split-Path $CatalogPath -Parent) -Parent) -Parent }
    $notes = New-Object System.Collections.Generic.List[string]
    $today = (Get-Date).Date.ToString('s')

    $categories = Get-SWDistConfigFile -Name categories -Share $s
    $catList = New-Object System.Collections.Generic.List[object]
    foreach ($c in (ConvertTo-SWDistArray $categories.categories)) { $catList.Add($c) }
    $assignments = Get-SWDistConfigFile -Name assignments -Share $s
    $asgList = New-Object System.Collections.Generic.List[object]
    foreach ($a in (ConvertTo-SWDistArray $assignments.assignments)) { $asgList.Add($a) }
    $newCats = 0; $newAsg = 0

    foreach ($p in (ConvertTo-SWDistArray $catalog.packages)) {
        $folder = [string](Get-SWDistProperty $p 'folder' (Get-SWDistProperty $p 'id'))
        $targets = Get-SWDistProperty $p 'targets'
        $groups = @(ConvertTo-SWDistArray (Get-SWDistProperty $targets 'groups'))
        foreach ($f in (ConvertTo-SWDistArray (Get-SWDistProperty $targets 'features'))) {
            if ($f -in @('windows', 'x64', 'x86')) { continue }
            if ($f -eq 'windows11') { $notes.Add("$folder`: Feature windows11 als requirements.minOsBuild 22000 oder Kategorie Win11 abbilden"); continue }
            $notes.Add("$folder`: Feature '$f' als Kategorie mit Tag-Regel abbilden")
        }
        $enabled = [bool](Get-SWDistProperty $p 'enabled' $true)
        $blockedVersions = @(ConvertTo-SWDistArray (Get-SWDistProperty $p 'blockedVersions') | ForEach-Object { [string]$_ })

        # Ring-Versionen gruppieren: Paketversion -> Ringnummern
        $byVersion = [ordered]@{}
        $ringsObj = Get-SWDistProperty $p 'rings'
        if ($ringsObj) {
            foreach ($r in $ringsObj.PSObject.Properties) {
                if (-not $script:TierheimRingMap.ContainsKey($r.Name)) { $notes.Add("$folder`: unbekannter Ring '$($r.Name)' übersprungen"); continue }
                $v = [string]$r.Value
                if (-not $v) { continue }
                if (-not $byVersion.Contains($v)) { $byVersion[$v] = New-Object System.Collections.Generic.List[int] }
                $byVersion[$v].Add($script:TierheimRingMap[$r.Name])
            }
        }
        foreach ($pkgVersion in $byVersion.Keys) {
            $srcDir = Join-Path (Join-Path $PackageRoot $folder) $pkgVersion
            try { $info = Read-SWDistTierheimMetadata -Path $srcDir } catch { $notes.Add("$folder $pkgVersion`: $($_.Exception.Message)"); continue }
            $key = Get-SWDistPackageKey -Version $info.Version -Revision 1
            if (-not (Test-Path -LiteralPath (Join-SWDistPath $s "Repository\Packages\$($info.Id)\$key\package.json"))) {
                $notes.Add("$($info.Id) $key ist nicht veröffentlicht: Zuweisung übersprungen")
                continue
            }
            foreach ($g in $groups) {
                if (-not ($catList | Where-Object { $_.id -eq $g })) {
                    $catList.Add([pscustomobject]@{ id = $g; rule = [pscustomobject]@{ type = 'Register' } }); $newCats++
                }
                $exists = $asgList | Where-Object { $_.package -eq $info.Id -and $_.category -eq $g -and [string](Get-SWDistProperty $_ 'version' '') -eq $info.Version }
                if ($exists) { $notes.Add("$($info.Id) $($info.Version) für $g existiert bereits"); continue }
                $ro = [ordered]@{}
                foreach ($ring in ($byVersion[$pkgVersion] | Sort-Object)) { $ro[[string]$ring] = $today }
                $asgList.Add([pscustomobject][ordered]@{
                    package = $info.Id; category = $g; intent = 'Required'; version = $info.Version; revision = 1
                    ringOverrides = [pscustomobject]$ro
                    halted = ((-not $enabled) -or ($blockedVersions -contains $pkgVersion))
                    origin = 'Tierheim-Katalog'
                })
                $newAsg++
            }
        }
    }
    if ($PSCmdlet.ShouldProcess($s, "$newCats Kategorie(n) und $newAsg Zuweisung(en) übernehmen")) {
        if ($newCats) { $categories.categories = $catList.ToArray(); Save-SWDistConfigFile -Name categories -InputObject $categories -Share $s }
        if ($newAsg) { $assignments.assignments = $asgList.ToArray(); Save-SWDistConfigFile -Name assignments -InputObject $assignments -Share $s }
    }
    foreach ($n in $notes) { Write-Warning $n }
    [pscustomobject]@{ NewCategories = $newCats; NewAssignments = $newAsg; Notes = @($notes) }
}

function Get-SWDistTierheimClientMapping {
    <#
    .SYNOPSIS
        Übersetzt eine Tierheim-client.json in SWDist-Werte (Ring, Kategorien, Pins, Blocklisten).
    .EXAMPLE
        $m = Get-SWDistTierheimClientMapping -Path \\PC-001\c$\ProgramData\TierheimDeployment\client.json
        Approve-SWDistClient -ClientId <neue ClientId> -Ring $m.Ring -Category (@('Alle') + $m.Categories)
        Set-SWDistClient -ClientId <neue ClientId> -Pin $m.Pins -Block $m.Blocked
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Path)
    $c = Read-SWDistJson -Path $Path
    if (-not $c) { throw "$Path fehlt." }
    $ringName = [string](Get-SWDistProperty $c 'ring' 'broad')
    $ring = 2
    if ($script:TierheimRingMap.ContainsKey($ringName)) { $ring = $script:TierheimRingMap[$ringName] }
    $pins = @{}
    $pinObj = Get-SWDistProperty $c 'packagePins'
    if ($pinObj) { foreach ($p in $pinObj.PSObject.Properties) { $pins[(ConvertTo-SWDistIdFromName $p.Name)] = [string]$p.Value } }
    $features = @(ConvertTo-SWDistArray (Get-SWDistProperty $c 'features') | Where-Object { $_ -notin @('windows', 'x64', 'x86', 'windows10', 'windows11') })
    [pscustomobject]@{
        Hostname   = [string](Get-SWDistProperty $c 'clientId' '')
        Ring       = $ring
        Categories = @(ConvertTo-SWDistArray (Get-SWDistProperty $c 'deploymentGroups'))
        Pins       = $pins
        Blocked    = @(ConvertTo-SWDistArray (Get-SWDistProperty $c 'blockedPackages') | ForEach-Object { ConvertTo-SWDistIdFromName ([string]$_) })
        Tags       = $features
        Note       = 'Pins im Tierheim-Framework sind Paketversionen (z. B. 1.0.0); in SWDist die Softwareversion eintragen. Features als Tags beim Onboarding setzen (-Tags).'
    }
}
