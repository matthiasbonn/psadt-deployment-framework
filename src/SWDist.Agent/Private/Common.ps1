#Requires -Version 5.1
<#
    SWDist - gemeinsame Hilfsfunktionen (JSON, Logging, Versionen, Datum).
    Wird vom Agenten und vom Admin-Modul geladen. Nur PowerShell-5.1-Syntax verwenden.
#>

$script:SWDistLogFile      = $null
$script:SWDistLogMaxSizeKB = 2048
$script:SWDistUtf8NoBom    = New-Object System.Text.UTF8Encoding($false)
$script:SWDistIdPattern    = '^[a-z0-9][a-z0-9._-]{0,63}$'

#region Logging (CMTrace-Format)

function Set-SWDistLogFile {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Path,
        [int]$MaxSizeKB = 2048
    )
    $Path = Resolve-SWDistFsPath $Path
    $dir = Split-Path -Path $Path -Parent
    if ($dir -and -not (Test-Path -LiteralPath $dir)) { New-Item -Path $dir -ItemType Directory -Force | Out-Null }
    if ((Test-Path -LiteralPath $Path) -and ((Get-Item -LiteralPath $Path).Length -gt ($MaxSizeKB * 1KB))) {
        $old = [System.IO.Path]::ChangeExtension($Path, '.lo_')
        Move-Item -LiteralPath $Path -Destination $old -Force
    }
    $script:SWDistLogFile      = $Path
    $script:SWDistLogMaxSizeKB = $MaxSizeKB
}

function Write-SWDistLog {
    <#
        Schreibt eine Zeile im CMTrace-Format. Severity: Info (1), Warning (2), Error (3).
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory, Position = 0)][AllowEmptyString()][string]$Message,
        [ValidateSet('Info', 'Warning', 'Error')][string]$Severity = 'Info',
        [string]$Component = 'Agent'
    )
    $type = switch ($Severity) { 'Info' { 1 } 'Warning' { 2 } 'Error' { 3 } }
    $now  = Get-Date
    $bias = [int][System.TimeZoneInfo]::Local.GetUtcOffset($now).TotalMinutes
    $biasText = if ($bias -ge 0) { '+' + $bias } else { [string]$bias }
    $line = '<![LOG[{0}]LOG]!><time="{1}{2}" date="{3}" component="{4}" context="" type="{5}" thread="{6}" file="">' -f `
        $Message, $now.ToString('HH:mm:ss.fff'), $biasText, $now.ToString('MM-dd-yyyy'), $Component, $type, $PID

    if ($script:SWDistLogFile) {
        try {
            [System.IO.File]::AppendAllText($script:SWDistLogFile, $line + [Environment]::NewLine, $script:SWDistUtf8NoBom)
        } catch {
            Write-Warning "Log konnte nicht geschrieben werden: $($_.Exception.Message)"
        }
    }
    switch ($Severity) {
        'Warning' { Write-Warning $Message }
        'Error'   { Write-Verbose "ERROR: $Message" }
        default   { Write-Verbose $Message }
    }
}

#endregion

#region JSON

function Resolve-SWDistFsPath {
    # Normalisiert Pfade für .NET-Aufrufe (relative Pfade, Trennzeichen), da .NET ein anderes Arbeitsverzeichnis hat.
    param([Parameter(Mandatory)][string]$Path)
    return $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Path)
}

function Join-SWDistPath {
    # Join-Path mit relativen Pfaden wie 'Repository\Config\x.json', plattformneutral (für Tests unter pwsh/Linux).
    param([Parameter(Mandatory, Position = 0)][string]$Path, [Parameter(Mandatory, Position = 1)][string]$ChildPath)
    $sep = [System.IO.Path]::DirectorySeparatorChar
    return (Join-Path -Path $Path -ChildPath ($ChildPath -replace '[\\/]', $sep))
}

function Read-SWDistJson {
    <#
        Liest eine JSON-Datei. Gibt $null zurück, wenn sie fehlt; wirft bei ungültigem JSON.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Path)
    $Path = Resolve-SWDistFsPath $Path
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return $null }
    $text = [System.IO.File]::ReadAllText($Path)
    if ([string]::IsNullOrWhiteSpace($text)) { return $null }
    return ($text | ConvertFrom-Json)
}

function Write-SWDistJson {
    <#
        Schreibt JSON atomar: temporäre Datei im Zielordner, dann Umbenennen.
        Mit -NoAtomic direkt schreiben (für Inbox-Ordner ohne Lese-/Löschrecht).
        Mit -Text wird der fertige JSON-Text unverändert geschrieben (für signierte Dateien: signiert wird genau dieser Text).
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Path,
        [AllowNull()]$InputObject,
        [int]$Depth = 12,
        [switch]$NoAtomic,
        [string]$Text
    )
    $Path = Resolve-SWDistFsPath $Path
    $json = if ($PSBoundParameters.ContainsKey('Text')) { $Text } else { ConvertTo-Json -InputObject $InputObject -Depth $Depth }
    $dir  = Split-Path -Path $Path -Parent
    if ($dir -and -not (Test-Path -LiteralPath $dir)) { New-Item -Path $dir -ItemType Directory -Force | Out-Null }
    if ($NoAtomic) {
        [System.IO.File]::WriteAllText($Path, $json, $script:SWDistUtf8NoBom)
        return
    }
    $tmp = Join-Path -Path $dir -ChildPath ('.{0}.{1}.tmp' -f (Split-Path -Path $Path -Leaf), [guid]::NewGuid().ToString('N'))
    [System.IO.File]::WriteAllText($tmp, $json, $script:SWDistUtf8NoBom)
    if (Test-Path -LiteralPath $Path) {
        [System.IO.File]::Replace($tmp, $Path, [NullString]::Value)
    } else {
        [System.IO.File]::Move($tmp, $Path)
    }
}

function Get-SWDistProperty {
    <#
        Liest eine Eigenschaft eines PSCustomObject oder Hashtables tolerant (fehlend = Default).
    #>
    param($Object, [Parameter(Mandatory)][string]$Name, $Default = $null)
    # Das Komma verhindert, dass leere Arrays beim Zurückgeben zu $null werden.
    if ($null -eq $Object) { return ,$Default }
    if ($Object -is [System.Collections.IDictionary]) {
        if ($Object.Contains($Name)) { return ,$Object[$Name] }
        return ,$Default
    }
    $p = $Object.PSObject.Properties[$Name]
    if ($null -eq $p) { return ,$Default }
    return ,$p.Value
}

function ConvertTo-SWDistArray {
    # Gibt die Elemente von $null, Einzelwert oder Array einzeln in die Pipeline aus (pipeline-tauglich).
    # Für Zählungen/Indexzugriff mit @(...) umschließen.
    param($Value)
    if ($null -eq $Value) { return }
    foreach ($v in @($Value)) { $v }
}

function ConvertTo-SWDistHashtable {
    <#
        Wandelt ein aus JSON gelesenes PSCustomObject rekursiv in Hashtables/Arrays um
        (Ersatz für ConvertFrom-Json -AsHashtable, das es in PS 5.1 nicht gibt).
    #>
    param($InputObject)
    if ($null -eq $InputObject) { return $null }
    if ($InputObject -is [System.Collections.IDictionary]) {
        $h = @{}
        foreach ($k in $InputObject.Keys) { $h[$k] = ConvertTo-SWDistHashtable $InputObject[$k] }
        return $h
    }
    if ($InputObject -is [System.Management.Automation.PSCustomObject]) {
        $h = @{}
        foreach ($p in $InputObject.PSObject.Properties) { $h[$p.Name] = ConvertTo-SWDistHashtable $p.Value }
        return $h
    }
    if ($InputObject -is [System.Collections.IEnumerable] -and $InputObject -isnot [string]) {
        $list = New-Object System.Collections.ArrayList
        foreach ($i in $InputObject) { [void]$list.Add((ConvertTo-SWDistHashtable $i)) }
        return ,$list.ToArray()
    }
    return $InputObject
}

#endregion

#region Versionen und Datum

function ConvertTo-SWDistVersion {
    <#
        Wandelt Versionstexte wie "24.09", "3.0.4", "2.4.1-beta" in [version] um.
        Nicht-numerische Anteile werden ignoriert, fehlende Stellen mit 0 aufgefüllt.
    #>
    param([AllowNull()][AllowEmptyString()]$Version)
    if ($Version -is [version]) { return $Version }
    $parts = @([regex]::Matches([string]$Version, '\d+') | ForEach-Object { [int]$_.Value } | Select-Object -First 4)
    while ($parts.Count -lt 4) { $parts += 0 }
    return New-Object System.Version($parts[0], $parts[1], $parts[2], $parts[3])
}

function Compare-SWDistVersion {
    <#
        Vergleicht Version + Paketrevision. Ergebnis -1, 0, 1.
    #>
    param(
        $VersionA, $VersionB,
        [int]$RevisionA = 0, [int]$RevisionB = 0
    )
    $c = (ConvertTo-SWDistVersion $VersionA).CompareTo((ConvertTo-SWDistVersion $VersionB))
    if ($c -ne 0) { return [Math]::Sign($c) }
    return [Math]::Sign($RevisionA.CompareTo($RevisionB))
}

function ConvertTo-SWDistDate {
    <#
        Akzeptiert [datetime] (pwsh 7 wandelt ISO-Strings selbst um) oder Text (PS 5.1).
        Ohne Zeitzone gilt lokale Zeit.
    #>
    param($Value)
    if ($null -eq $Value -or ($Value -is [string] -and [string]::IsNullOrWhiteSpace($Value))) { return $null }
    if ($Value -is [datetime]) { return $Value }
    return [datetime]::Parse([string]$Value, [System.Globalization.CultureInfo]::InvariantCulture,
        [System.Globalization.DateTimeStyles]::AssumeLocal)
}

function Get-SWDistPackageKey {
    param([Parameter(Mandatory)][string]$Version, [int]$Revision = 1)
    if ($Revision -lt 1) { $Revision = 1 }
    return ('{0}-r{1}' -f $Version, $Revision)
}

function Test-SWDistId {
    param([string]$Id)
    return ($null -ne $Id -and $Id -cmatch $script:SWDistIdPattern)
}

#endregion
