#Requires -Version 5.1
<#
    SWDist.Admin - Paketversionen aus dem Repo-Bestand ableiten (packages/<id>/<version>) und Veröffentlichungsreife prüfen.
#>

function Test-SWDistPackageReadiness {
    <#
    .SYNOPSIS
        Prüft einen Paketordner auf Dinge, die erst auf dem Client auffallen würden. Rückgabe: Liste der Probleme (leer = bereit).
    .DESCRIPTION
        - "AppVersion = 'Current'" im PSADT-Skript: SWDist erkennt dann keine Updates.
        - detect.ps1 ohne Mindestversion (Marke SWDIST:MINIMUMVERSION mit $null): Detection prüft nur Vorhandensein.
        - der in package.json (origin.installerFile) genannte Installer fehlt in Source\Files.
    .EXAMPLE
        Get-ChildItem .\packages\*\* -Directory | ForEach-Object { [pscustomobject]@{ Paket = $_.FullName; Probleme = (Test-SWDistPackageReadiness -Path $_.FullName) -join '; ' } }
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Path, $Package)
    if (-not $Package) { $Package = Read-SWDistJson -Path (Join-Path $Path 'package.json') }
    $problems = New-Object System.Collections.Generic.List[string]
    $script = Join-SWDistPath $Path 'Source\Invoke-AppDeployToolkit.ps1'
    if (Test-Path -LiteralPath $script) {
        if ([System.IO.File]::ReadAllText((Resolve-SWDistFsPath $script)) -match "AppVersion\s*=\s*'Current'") {
            $problems.Add("Invoke-AppDeployToolkit.ps1 hat AppVersion 'Current'. Feste Version anlegen: New-SWDistPackageVersion -Path '$Path' -InstallerPath <Installer>")
        }
    }
    $detect = Join-Path $Path 'detect.ps1'
    if ((Test-Path -LiteralPath $detect) -and ([System.IO.File]::ReadAllText((Resolve-SWDistFsPath $detect)) -match '\$minimumVersion\s*=\s*\$null\s*#\s*SWDIST:MINIMUMVERSION')) {
        $problems.Add('detect.ps1 prüft keine Mindestversion (SWDIST:MINIMUMVERSION ist $null).')
    }
    $installer = [string](Get-SWDistProperty (Get-SWDistProperty $Package 'origin') 'installerFile' '')
    if ($installer -and -not (Test-Path -LiteralPath (Join-Path (Join-SWDistPath $Path 'Source\Files') $installer))) {
        $problems.Add("Installer Source\Files\$installer fehlt (Git enthält keine Installer: Datei ablegen).")
    }
    return $problems.ToArray()
}

function Get-SWDistInstallerVersion {
    <#
    .SYNOPSIS
        Liest die Version eines Installers: MSI = ProductVersion, EXE = Produkt-/Dateiversion, MSIX = Identity-Version. Nur Windows.
    .EXAMPLE
        Get-SWDistInstallerVersion -Path C:\Downloads\npp.8.8.8.Installer.x64.exe
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Path)
    $full = (Resolve-Path -LiteralPath $Path).ProviderPath
    switch -Regex ([System.IO.Path]::GetExtension($full).ToLowerInvariant()) {
        '^\.msi$' {
            $installer = New-Object -ComObject WindowsInstaller.Installer
            $db = $installer.GetType().InvokeMember('OpenDatabase', 'InvokeMethod', $null, $installer, @($full, 0))
            $view = $db.GetType().InvokeMember('OpenView', 'InvokeMethod', $null, $db, @("SELECT Value FROM Property WHERE Property='ProductVersion'"))
            $view.GetType().InvokeMember('Execute', 'InvokeMethod', $null, $view, $null) | Out-Null
            $rec = $view.GetType().InvokeMember('Fetch', 'InvokeMethod', $null, $view, $null)
            $v = $rec.GetType().InvokeMember('StringData', 'GetProperty', $null, $rec, 1)
            $view.GetType().InvokeMember('Close', 'InvokeMethod', $null, $view, $null) | Out-Null
            [System.Runtime.InteropServices.Marshal]::ReleaseComObject($installer) | Out-Null
            return [string]$v
        }
        '^\.exe$' {
            $vi = [System.Diagnostics.FileVersionInfo]::GetVersionInfo($full)
            $v = if ($vi.ProductVersion -match '^\d+(\.\d+)+') { $Matches[0] } elseif ($vi.FileVersion -match '^\d+(\.\d+)+') { $Matches[0] } else { $null }
            if (-not $v) { throw "Keine Versionsinformation in $full. -Version angeben." }
            return $v
        }
        '^\.(msix|msixbundle|appx|appxbundle)$' {
            Add-Type -AssemblyName System.IO.Compression.FileSystem
            $zip = [System.IO.Compression.ZipFile]::OpenRead($full)
            try {
                $entry = $zip.Entries | Where-Object { $_.FullName -in @('AppxManifest.xml', 'AppxMetadata/AppxBundleManifest.xml') } | Select-Object -First 1
                if (-not $entry) { throw "Kein Manifest in $full." }
                $reader = New-Object System.IO.StreamReader($entry.Open())
                try { [xml]$xml = $reader.ReadToEnd() } finally { $reader.Dispose() }
                return [string]$xml.DocumentElement.Identity.Version
            } finally { $zip.Dispose() }
        }
        default { throw "Version aus $full nicht lesbar. -Version angeben." }
    }
}

function New-SWDistPackageVersion {
    <#
    .SYNOPSIS
        Legt aus einem vorhandenen Paketordner eine neue, feste Version an (packages\<id>\<version>).
    .DESCRIPTION
        Kopiert den Ordner (ohne Installer), setzt Version in package.json, AppVersion im PSADT-Skript und die Mindestversion in
        detect.ps1, und legt den Installer unter dem Namen ab, den das Skript erwartet (origin.installerFile).
        Ohne -Version wird die Version aus dem Installer gelesen (Windows). Der Quellordner bleibt unverändert.
    .EXAMPLE
        New-SWDistPackageVersion -Path .\packages\notepadplusplus\1.0.0 -InstallerPath C:\Downloads\npp.8.8.8.Installer.x64.exe
    .EXAMPLE
        New-SWDistPackageVersion -Path .\packages\sysinternalssuite\1.0.0 -InstallerPath C:\Downloads\SysinternalsSuite.zip -Version 2026.12.01
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param(
        [Parameter(Mandatory)][string]$Path,
        [string]$InstallerPath,
        [ValidatePattern('^\d+(\.\d+){1,3}$')][string]$Version
    )
    $src = (Resolve-Path -LiteralPath $Path).ProviderPath
    $pkg = Read-SWDistJson -Path (Join-Path $src 'package.json')
    if (-not $pkg) { throw "package.json in $src fehlt." }
    if (-not $Version) {
        if (-not $InstallerPath) { throw '-Version oder -InstallerPath angeben.' }
        $Version = Get-SWDistInstallerVersion -Path $InstallerPath
        if ($Version -notmatch '^\d+(\.\d+){1,3}$') { throw "Gelesene Version '$Version' ist ungültig. -Version angeben." }
    }
    $dest = Join-Path (Split-Path $src -Parent) $Version
    if (Test-Path -LiteralPath $dest) { throw "$dest existiert bereits." }
    if (-not $PSCmdlet.ShouldProcess($dest, "Version $Version anlegen")) { return }

    # Kopieren ohne Installer-Binaries (Files: nur .gitkeep)
    Copy-Item -LiteralPath $src -Destination $dest -Recurse
    $files = Join-SWDistPath $dest 'Source\Files'
    if (Test-Path -LiteralPath $files) {
        Get-ChildItem -LiteralPath $files -Force | Where-Object { $_.Name -ne '.gitkeep' } | Remove-Item -Recurse -Force
    } else {
        New-Item -Path $files -ItemType Directory -Force | Out-Null
    }

    $pkg.version = $Version
    $pkg.revision = 1
    foreach ($p in @('sha256', 'publishedAt')) { if ($pkg.PSObject.Properties[$p]) { $pkg.PSObject.Properties.Remove($p) } }
    $installerName = [string](Get-SWDistProperty (Get-SWDistProperty $pkg 'origin') 'installerFile' '')
    if ($InstallerPath) {
        if (-not $installerName) { $installerName = Split-Path $InstallerPath -Leaf }
        Copy-Item -LiteralPath $InstallerPath -Destination (Join-Path $files $installerName)
        if ($pkg.PSObject.Properties['origin']) {
            $pkg.origin | Add-Member -NotePropertyName installerSha256 -NotePropertyValue (Get-FileHash -LiteralPath $InstallerPath -Algorithm SHA256).Hash -Force
            $pkg.origin | Add-Member -NotePropertyName installerOriginalName -NotePropertyValue (Split-Path $InstallerPath -Leaf) -Force
        }
    }
    Write-SWDistJson -Path (Join-Path $dest 'package.json') -InputObject $pkg

    $edit = {
        param([string]$File, [string]$Pattern, [string]$Replacement)
        if (-not (Test-Path -LiteralPath $File)) { return $false }
        $full = Resolve-SWDistFsPath $File
        $text = [System.IO.File]::ReadAllText($full)
        if ($text -notmatch $Pattern) { return $false }
        $bom = ([System.IO.File]::ReadAllBytes($full) | Select-Object -First 3) -join ',' -eq '239,187,191'
        [System.IO.File]::WriteAllText($full, ([regex]::Replace($text, $Pattern, $Replacement)), (New-Object System.Text.UTF8Encoding($bom)))
        return $true
    }
    $script = Join-SWDistPath $dest 'Source\Invoke-AppDeployToolkit.ps1'
    if (-not (& $edit $script "(AppVersion\s*=\s*)'[^']*'" "`${1}'$Version'")) { Write-Warning "AppVersion in $script nicht gefunden." }
    $detect = Join-Path $dest 'detect.ps1'
    $okDetect = (& $edit $detect '\$minimumVersion\s*=\s*\$null(\s*#\s*SWDIST:MINIMUMVERSION)' "`$minimumVersion = '$Version'`${1}") -or
                (& $edit $detect "\`$minimumVersion\s*=\s*(\[version\])?'[^']*'" "`$minimumVersion = [version]'$Version'")
    if (-not $okDetect -and (Test-Path -LiteralPath $detect)) { Write-Warning "Mindestversion in detect.ps1 nicht gefunden: von Hand prüfen." }

    Get-Item -LiteralPath $dest
}
