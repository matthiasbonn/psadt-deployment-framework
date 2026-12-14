#Requires -Version 5.1
<#
    SWDist.Admin - Einstellungen ohne JSON-Handarbeit: Kategorien (categories.json), Wartungsfenster
    (framework.json) und Ringe (rings.json). Jeder Schreibvorgang geht über Save-SWDistConfigFile:
    Sicherung nach Admin\History, atomar geschrieben, automatisch signiert.
#>

#region Hilfen

$script:SWDistCategoryIdPattern = '^[A-Za-z0-9][A-Za-z0-9_-]{0,39}$'
$script:SWDistDayNames = @('Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday')
$script:SWDistDayAliases = @{
    'Montag' = @('Monday'); 'Dienstag' = @('Tuesday'); 'Mittwoch' = @('Wednesday'); 'Donnerstag' = @('Thursday')
    'Freitag' = @('Friday'); 'Samstag' = @('Saturday'); 'Sonntag' = @('Sunday')
    'Werktage' = @('Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday'); 'Werktags' = @('Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday')
    'Wochenende' = @('Saturday', 'Sunday'); 'Täglich' = $script:SWDistDayNames; 'Taeglich' = $script:SWDistDayNames; 'Daily' = $script:SWDistDayNames
}
$script:SWDistDayGerman = @{
    Monday = 'Mo'; Tuesday = 'Di'; Wednesday = 'Mi'; Thursday = 'Do'; Friday = 'Fr'; Saturday = 'Sa'; Sunday = 'So'
}

function ConvertTo-SWDistDayList {
    <#
        Wandelt Tagesangaben (englisch, deutsch oder Gruppen wie Werktage/Wochenende/Täglich) in die
        englischen Namen um, die der Agent erwartet. Reihenfolge Montag bis Sonntag, ohne Doppelte.
    #>
    param([Parameter(Mandatory)][string[]]$Days)
    $set = New-Object System.Collections.Generic.HashSet[string]
    foreach ($d in $Days) {
        foreach ($part in ([string]$d -split '\s*,\s*')) {
            if (-not $part) { continue }
            $hit = $script:SWDistDayNames | Where-Object { $_ -eq $part }
            if ($hit) { [void]$set.Add($hit); continue }
            $alias = $script:SWDistDayAliases.Keys | Where-Object { $_ -eq $part } | Select-Object -First 1
            if (-not $alias) { throw "Unbekannter Tag '$part'. Erlaubt: Montag … Sonntag, Monday … Sunday, Werktage, Wochenende, Täglich." }
            foreach ($x in $script:SWDistDayAliases[$alias]) { [void]$set.Add($x) }
        }
    }
    return @($script:SWDistDayNames | Where-Object { $set.Contains($_) })
}

function Assert-SWDistTime {
    param([Parameter(Mandatory)][string]$Value, [Parameter(Mandatory)][string]$Name)
    # Der Agent vergleicht Uhrzeiten als Text: nur zweistellige Stunden und Minuten funktionieren.
    if ($Value -notmatch '^([01]\d|2[0-3]):[0-5]\d$') { throw "$Name '$Value' ist keine Uhrzeit im Format HH:mm (z. B. 07:30, 18:00, 23:59)." }
}

function Get-SWDistCategoryUsage {
    <#
        Wo wird eine Kategorie verwendet? Zuweisungen, Client-Register, Standardkategorien neuer Clients.
    #>
    param([Parameter(Mandatory)][string]$Id, [Parameter(Mandatory)][string]$Share)
    $use = New-Object System.Collections.Generic.List[string]
    foreach ($a in (ConvertTo-SWDistArray (Get-SWDistConfigFile -Name assignments -Share $Share).assignments)) {
        if ([string]$a.category -eq $Id) { $use.Add("Zuweisung $($a.package) $(Get-SWDistProperty $a 'version' '') ($($a.intent))".Replace('  ', ' ')) }
    }
    $clients = Get-SWDistConfigFile -Name clients -Share $Share
    foreach ($c in (ConvertTo-SWDistArray $clients.clients)) {
        if (@(ConvertTo-SWDistArray $c.categories) -contains $Id) { $use.Add("Client $($c.hostname)") }
    }
    $defaults = Get-SWDistProperty $clients 'defaults'
    if (@(ConvertTo-SWDistArray (Get-SWDistProperty $defaults 'categories')) -contains $Id) { $use.Add('Standardkategorie neuer Clients (clients.json defaults)') }
    return $use.ToArray()
}

function New-SWDistCategoryRule {
    param(
        [Parameter(Mandatory)][string]$Type,
        [string[]]$Value,
        [ValidateSet('Manufacturer', 'Model')][string]$Property = 'Model',
        [int]$MinBuild = -1,
        [int]$MaxBuild = -1,
        [string]$Caption
    )
    $rule = [ordered]@{ type = $Type }
    switch ($Type) {
        'All' { }
        'Register' { }
        'Hostname' {
            if (-not $Value) { throw 'Typ Hostname braucht -Value mit einem Namensmuster, z. B. KIOSK-*.' }
            if ($Value.Count -eq 1) { $rule.value = $Value[0] } else { $rule.value = @($Value) }
        }
        'Chassis' {
            if (-not $Value -or $Value.Count -ne 1 -or $Value[0] -notin @('Laptop', 'Desktop')) { throw 'Typ Chassis braucht -Value Laptop oder -Value Desktop.' }
            $rule.value = $Value[0]
        }
        'Hardware' {
            if (-not $Value -or $Value.Count -ne 1) { throw 'Typ Hardware braucht -Value mit einem Muster, z. B. Latitude* (und optional -Property Manufacturer).' }
            $rule.property = $Property; $rule.value = $Value[0]
        }
        'OS' {
            if ($MinBuild -lt 0 -and $MaxBuild -lt 0 -and -not $Caption) { throw 'Typ OS braucht -MinBuild, -MaxBuild oder -Caption.' }
            if ($MinBuild -ge 0) { $rule.minBuild = $MinBuild }
            if ($MaxBuild -ge 0) { $rule.maxBuild = $MaxBuild }
            if ($Caption) { $rule.caption = $Caption }
        }
        'Tag' {
            if (-not $Value -or $Value.Count -ne 1) { throw 'Typ Tag braucht -Value mit dem Namen des Tags (wie bei Install-SWDistAgent -Tags).' }
            $rule.value = $Value[0]
        }
    }
    return [pscustomobject]$rule
}

function Format-SWDistCategoryRule {
    param($Rule)
    $type = [string](Get-SWDistProperty $Rule 'type' '')
    $value = @(ConvertTo-SWDistArray (Get-SWDistProperty $Rule 'value')) -join ', '
    switch ($type) {
        'All'      { 'jeder Client' }
        'Register' { 'von Hand zugeordnet (Approve-/Set-SWDistClient)' }
        'Hostname' { "PC-Name wie $value" }
        'Chassis'  { "Bauform $value" }
        'Hardware' { "$(Get-SWDistProperty $Rule 'property' 'Model') wie $value" }
        'OS'       {
            $p = @()
            if ($null -ne (Get-SWDistProperty $Rule 'minBuild')) { $p += "Build ab $(Get-SWDistProperty $Rule 'minBuild')" }
            if ($null -ne (Get-SWDistProperty $Rule 'maxBuild')) { $p += "Build bis $(Get-SWDistProperty $Rule 'maxBuild')" }
            if (Get-SWDistProperty $Rule 'caption') { $p += "Edition wie $(Get-SWDistProperty $Rule 'caption')" }
            "Windows: $($p -join ', ')"
        }
        'Tag'      { "Tag $value gesetzt" }
        default    { "unbekannter Typ '$type'" }
    }
}

#endregion

#region Kategorien

function Get-SWDistCategory {
    <#
    .SYNOPSIS
        Zeigt die Kategorien mit ihrer Regel in Klartext und wie oft sie verwendet werden.
    .EXAMPLE
        Get-SWDistCategory | Format-Table Id, Type, Description, Clients, Assignments
    #>
    [CmdletBinding()]
    param([string]$Id = '*', [string]$Share)
    $s = Get-SWDistSharePath $Share
    $assignments = @(ConvertTo-SWDistArray (Get-SWDistConfigFile -Name assignments -Share $s).assignments)
    $clients = @(ConvertTo-SWDistArray (Get-SWDistConfigFile -Name clients -Share $s).clients)
    foreach ($c in (ConvertTo-SWDistArray (Get-SWDistConfigFile -Name categories -Share $s).categories)) {
        if ([string]$c.id -notlike $Id) { continue }
        [pscustomobject]@{
            Id          = [string]$c.id
            Type        = [string](Get-SWDistProperty $c.rule 'type' '')
            Description = Format-SWDistCategoryRule $c.rule
            Clients     = @($clients | Where-Object { @(ConvertTo-SWDistArray $_.categories) -contains [string]$c.id }).Count
            Assignments = @($assignments | Where-Object { [string]$_.category -eq [string]$c.id }).Count
            Rule        = $c.rule
        }
    }
}

function Add-SWDistCategory {
    <#
    .SYNOPSIS
        Legt eine Kategorie an. Ohne -Type: Register (PCs werden von Hand zugeordnet).
    .DESCRIPTION
        Typen: Register (von Hand), All (jeder PC), Hostname (Namensmuster), Chassis (Laptop/Desktop),
        Hardware (Hersteller/Modell), OS (Windows-Build/Edition), Tag (lokaler Tag aus Install-SWDistAgent -Tags).
        Die Id ohne Leerzeichen und Umlaute, z. B. Tierpflege, Buero, Empfang.
    .EXAMPLE
        Add-SWDistCategory -Id Tierpflege
    .EXAMPLE
        Add-SWDistCategory -Id Kiosk -Type Hostname -Value 'KIOSK-*'
    .EXAMPLE
        Add-SWDistCategory -Id Notebooks -Type Chassis -Value Laptop
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param(
        [Parameter(Mandatory)][string]$Id,
        [ValidateSet('Register', 'All', 'Hostname', 'Chassis', 'Hardware', 'OS', 'Tag')][string]$Type = 'Register',
        [string[]]$Value,
        [ValidateSet('Manufacturer', 'Model')][string]$Property = 'Model',
        [int]$MinBuild = -1,
        [int]$MaxBuild = -1,
        [string]$Caption,
        [string]$Share
    )
    if ($Id -notmatch $script:SWDistCategoryIdPattern) { throw "Kategorie-Id '$Id' ungültig: nur Buchstaben A-Z, Ziffern, - und _, ohne Leerzeichen und Umlaute, höchstens 40 Zeichen." }
    $s = Get-SWDistSharePath $Share
    $cfg = Get-SWDistConfigFile -Name categories -Share $s
    $list = @(ConvertTo-SWDistArray $cfg.categories)
    if ($list | Where-Object { [string]$_.id -eq $Id }) { throw "Kategorie '$Id' existiert bereits. Ändern mit Set-SWDistCategory." }
    $rule = New-SWDistCategoryRule -Type $Type -Value $Value -Property $Property -MinBuild $MinBuild -MaxBuild $MaxBuild -Caption $Caption
    $entry = [pscustomobject][ordered]@{ id = $Id; rule = $rule }
    if ($PSCmdlet.ShouldProcess($Id, 'Kategorie anlegen')) {
        $cfg.categories = @($list + $entry)
        Save-SWDistConfigFile -Name categories -InputObject $cfg -Share $s
        Get-SWDistCategory -Id $Id -Share $s
    }
}

function Set-SWDistCategory {
    <#
    .SYNOPSIS
        Ändert die Regel einer Kategorie und/oder benennt sie um. Beim Umbenennen werden Zuweisungen,
        Client-Register und Standardkategorien mit umgestellt.
    .EXAMPLE
        Set-SWDistCategory -Id Buchhaltung -NewId Buero
    .EXAMPLE
        Set-SWDistCategory -Id Kiosk -Type Hostname -Value 'KIOSK-*', 'INFO-*'
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param(
        [Parameter(Mandatory)][string]$Id,
        [string]$NewId,
        [ValidateSet('Register', 'All', 'Hostname', 'Chassis', 'Hardware', 'OS', 'Tag')][string]$Type,
        [string[]]$Value,
        [ValidateSet('Manufacturer', 'Model')][string]$Property = 'Model',
        [int]$MinBuild = -1,
        [int]$MaxBuild = -1,
        [string]$Caption,
        [string]$Share
    )
    $s = Get-SWDistSharePath $Share
    $cfg = Get-SWDistConfigFile -Name categories -Share $s
    $list = @(ConvertTo-SWDistArray $cfg.categories)
    $entry = $list | Where-Object { [string]$_.id -eq $Id } | Select-Object -First 1
    if (-not $entry) { throw "Kategorie '$Id' existiert nicht. Vorhandene: $(($list | ForEach-Object { $_.id }) -join ', ')" }
    if (-not $NewId -and -not $Type) { throw 'Nichts zu ändern: -NewId und/oder -Type angeben.' }
    if ($NewId -eq $Id) { $NewId = $null }
    if ($NewId) {
        if ($NewId -notmatch $script:SWDistCategoryIdPattern) { throw "Kategorie-Id '$NewId' ungültig: nur Buchstaben A-Z, Ziffern, - und _, ohne Leerzeichen und Umlaute." }
        if ($list | Where-Object { [string]$_.id -eq $NewId }) { throw "Kategorie '$NewId' existiert bereits." }
    }
    $rule = $entry.rule
    if ($Type) { $rule = New-SWDistCategoryRule -Type $Type -Value $Value -Property $Property -MinBuild $MinBuild -MaxBuild $MaxBuild -Caption $Caption }
    $target = if ($NewId) { $NewId } else { $Id }
    if (-not $PSCmdlet.ShouldProcess($Id, $(if ($NewId) { "umbenennen in $NewId" } else { 'Regel ändern' }))) { return }

    if (-not $NewId) {
        $entry.rule = $rule
        Save-SWDistConfigFile -Name categories -InputObject $cfg -Share $s
        return (Get-SWDistCategory -Id $Id -Share $s)
    }

    # Umbenennen in drei Schritten, damit ein Agent zwischendurch nie eine verwendete Kategorie vermisst:
    # 1. neue Kategorie zusätzlich anlegen, 2. Verweise umstellen, 3. alte Kategorie entfernen.
    $cfg.categories = @($list + [pscustomobject][ordered]@{ id = $NewId; rule = $rule })
    Save-SWDistConfigFile -Name categories -InputObject $cfg -Share $s

    $acfg = Get-SWDistConfigFile -Name assignments -Share $s
    $changed = $false
    foreach ($a in (ConvertTo-SWDistArray $acfg.assignments)) { if ([string]$a.category -eq $Id) { $a.category = $NewId; $changed = $true } }
    if ($changed) { Save-SWDistConfigFile -Name assignments -InputObject $acfg -Share $s }

    $ccfg = Get-SWDistConfigFile -Name clients -Share $s
    $changed = $false
    foreach ($c in (ConvertTo-SWDistArray $ccfg.clients)) {
        $cats = @(ConvertTo-SWDistArray $c.categories)
        if ($cats -contains $Id) { $c.categories = @($cats | ForEach-Object { if ($_ -eq $Id) { $NewId } else { $_ } } | Select-Object -Unique); $changed = $true }
    }
    $defaults = Get-SWDistProperty $ccfg 'defaults'
    $dcats = @(ConvertTo-SWDistArray (Get-SWDistProperty $defaults 'categories'))
    if ($dcats -contains $Id) { $defaults.categories = @($dcats | ForEach-Object { if ($_ -eq $Id) { $NewId } else { $_ } } | Select-Object -Unique); $changed = $true }
    if ($changed) { Save-SWDistConfigFile -Name clients -InputObject $ccfg -Share $s }

    $cfg = Get-SWDistConfigFile -Name categories -Share $s
    $cfg.categories = @(ConvertTo-SWDistArray $cfg.categories | Where-Object { [string]$_.id -ne $Id })
    Save-SWDistConfigFile -Name categories -InputObject $cfg -Share $s
    Get-SWDistCategory -Id $target -Share $s
}

function Remove-SWDistCategory {
    <#
    .SYNOPSIS
        Entfernt eine Kategorie. Verweigert das, solange Zuweisungen, Clients oder die Standardkategorien sie verwenden.
    .EXAMPLE
        Remove-SWDistCategory -Id Marketing
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param([Parameter(Mandatory)][string]$Id, [string]$Share)
    $s = Get-SWDistSharePath $Share
    $cfg = Get-SWDistConfigFile -Name categories -Share $s
    $list = @(ConvertTo-SWDistArray $cfg.categories)
    if (-not ($list | Where-Object { [string]$_.id -eq $Id })) { throw "Kategorie '$Id' existiert nicht." }
    $use = @(Get-SWDistCategoryUsage -Id $Id -Share $s)
    if ($use.Count) {
        throw ("Kategorie '$Id' wird noch verwendet, zuerst umstellen (Remove-SWDistAssignment, Set-SWDistClient -RemoveCategory, " +
            "oder Set-SWDistCategory -Id $Id -NewId <Neu> zum Umbenennen):`n - " + ($use -join "`n - "))
    }
    if ($PSCmdlet.ShouldProcess($Id, 'Kategorie entfernen')) {
        $cfg.categories = @($list | Where-Object { [string]$_.id -ne $Id })
        Save-SWDistConfigFile -Name categories -InputObject $cfg -Share $s
    }
}

#endregion

#region Wartungsfenster

function Get-SWDistMaintenanceWindow {
    <#
    .SYNOPSIS
        Zeigt die Wartungsfenster aus framework.json mit Nummer (für Remove-SWDistMaintenanceWindow).
        -At prüft, ob ein Zeitpunkt in einem Fenster liegt.
    .EXAMPLE
        Get-SWDistMaintenanceWindow
    .EXAMPLE
        Get-SWDistMaintenanceWindow -At '2026-12-15 12:30'
    #>
    [CmdletBinding()]
    param([datetime]$At, [string]$Share)
    $s = Get-SWDistSharePath $Share
    $windows = @(ConvertTo-SWDistArray (Get-SWDistProperty (Get-SWDistConfigFile -Name framework -Share $s) 'maintenanceWindows'))
    if ($PSBoundParameters.ContainsKey('At')) {
        return [pscustomobject]@{
            At = $At
            InMaintenanceWindow = (Test-SWDistMaintenanceWindow -Windows $windows -Now $At)
            Note = $(if ($windows.Count -eq 0) { 'Keine Fenster definiert: Pflicht-Software wird jederzeit installiert.' } else { '' })
        }
    }
    $i = 0
    foreach ($w in $windows) {
        $i++
        $days = @(ConvertTo-SWDistArray (Get-SWDistProperty $w 'days'))
        $start = [string](Get-SWDistProperty $w 'start' '00:00'); $end = [string](Get-SWDistProperty $w 'end' '23:59')
        $dayText = if ($days.Count -eq 0 -or $days.Count -eq 7) { 'täglich' } else { ($days | ForEach-Object { $script:SWDistDayGerman[[string]$_] }) -join ', ' }
        [pscustomobject]@{
            Number      = $i
            Days        = $days
            Start       = $start
            End         = $end
            Description = "$dayText $start bis $end$(if ($end -lt $start) { ' (über Mitternacht)' })"
        }
    }
}

function Add-SWDistMaintenanceWindow {
    <#
    .SYNOPSIS
        Fügt ein Wartungsfenster hinzu. Tage deutsch oder englisch, auch Werktage, Wochenende, Täglich.
    .DESCRIPTION
        -End vor -Start heißt: über Mitternacht (22:00 bis 06:00). -Days gilt dann für den Starttag.
    .EXAMPLE
        Add-SWDistMaintenanceWindow -Days Werktage -Start 12:00 -End 13:00
    .EXAMPLE
        Add-SWDistMaintenanceWindow -Days Montag, Donnerstag -Start 18:00 -End 23:59
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param(
        [Parameter(Mandatory)][string[]]$Days,
        [Parameter(Mandatory)][string]$Start,
        [Parameter(Mandatory)][string]$End,
        [string]$Share
    )
    Assert-SWDistTime -Value $Start -Name 'Start'
    Assert-SWDistTime -Value $End -Name 'Ende'
    if ($Start -eq $End) { throw 'Start und Ende sind gleich. Für den ganzen Tag 00:00 bis 23:59 angeben.' }
    $dayList = @(ConvertTo-SWDistDayList -Days $Days)
    $s = Get-SWDistSharePath $Share
    $cfg = Get-SWDistConfigFile -Name framework -Share $s
    $windows = @(ConvertTo-SWDistArray (Get-SWDistProperty $cfg 'maintenanceWindows'))
    foreach ($w in $windows) {
        if ((@(ConvertTo-SWDistArray $w.days) -join ',') -eq ($dayList -join ',') -and [string]$w.start -eq $Start -and [string]$w.end -eq $End) {
            throw 'Dieses Wartungsfenster gibt es schon.'
        }
    }
    $new = [pscustomobject][ordered]@{ days = $dayList; start = $Start; end = $End }
    if ($PSCmdlet.ShouldProcess("$($dayList -join ',') $Start-$End", 'Wartungsfenster hinzufügen')) {
        $cfg | Add-Member -NotePropertyName maintenanceWindows -NotePropertyValue @($windows + $new) -Force
        Save-SWDistConfigFile -Name framework -InputObject $cfg -Share $s
        Get-SWDistMaintenanceWindow -Share $s
    }
}

function Remove-SWDistMaintenanceWindow {
    <#
    .SYNOPSIS
        Entfernt Wartungsfenster über ihre Nummer aus Get-SWDistMaintenanceWindow.
    .DESCRIPTION
        Das letzte Fenster lässt sich nur mit -AllowNoWindow entfernen: ohne Fenster installiert der Agent
        Pflicht-Software zu jeder Zeit, auch mitten in der Arbeit.
    .EXAMPLE
        Remove-SWDistMaintenanceWindow -Number 2
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param(
        [Parameter(Mandatory)][int[]]$Number,
        [switch]$AllowNoWindow,
        [string]$Share
    )
    $s = Get-SWDistSharePath $Share
    $cfg = Get-SWDistConfigFile -Name framework -Share $s
    $windows = @(ConvertTo-SWDistArray (Get-SWDistProperty $cfg 'maintenanceWindows'))
    foreach ($n in $Number) { if ($n -lt 1 -or $n -gt $windows.Count) { throw "Wartungsfenster Nummer $n gibt es nicht (vorhanden: 1 bis $($windows.Count))." } }
    $keep = @(for ($i = 0; $i -lt $windows.Count; $i++) { if ($Number -notcontains ($i + 1)) { $windows[$i] } })
    if ($keep.Count -eq 0 -and -not $AllowNoWindow) {
        throw 'Danach gäbe es kein Wartungsfenster mehr, und Pflicht-Software würde jederzeit installiert. Erst ein neues Fenster anlegen oder -AllowNoWindow angeben.'
    }
    if ($PSCmdlet.ShouldProcess("Nummer $($Number -join ', ')", 'Wartungsfenster entfernen')) {
        $cfg | Add-Member -NotePropertyName maintenanceWindows -NotePropertyValue $keep -Force
        Save-SWDistConfigFile -Name framework -InputObject $cfg -Share $s
        Get-SWDistMaintenanceWindow -Share $s
    }
}

#endregion

#region Ringe

function Get-SWDistRing {
    <#
    .SYNOPSIS
        Zeigt die Ringe mit Verzögerung und Anzahl der Clients im Register.
    #>
    [CmdletBinding()]
    param([string]$Share)
    $s = Get-SWDistSharePath $Share
    $cfg = Get-SWDistConfigFile -Name rings -Share $s
    $clients = Get-SWDistConfigFile -Name clients -Share $s
    $defaultRing = [int](Get-SWDistProperty $cfg 'defaultRing' 2)
    foreach ($r in (ConvertTo-SWDistArray $cfg.rings)) {
        $delay = Get-SWDistProperty $r 'delayDays'
        [pscustomobject]@{
            Id          = [int]$r.id
            Name        = [string]$r.name
            DelayDays   = $delay
            Description = $(if ($null -eq $delay) { 'nur nach ausdrücklicher Freigabe (RingOverrides)' } elseif ([int]$delay -eq 0) { 'sofort' } else { "$delay Tage nach dem Zuweisen" })
            Default     = ([int]$r.id -eq $defaultRing)
            Clients     = @(ConvertTo-SWDistArray $clients.clients | Where-Object { [int]$_.ring -eq [int]$r.id }).Count
        }
    }
}

function Set-SWDistRing {
    <#
    .SYNOPSIS
        Ändert Name oder Verzögerung eines Rings, oder macht ihn zum Standard für neue Clients.
    .DESCRIPTION
        Die Verzögerung gilt ab publishedAt jeder Zuweisung, also auch für bereits laufende Rollouts.
    .EXAMPLE
        Set-SWDistRing -Id 2 -DelayDays 3
    .EXAMPLE
        Set-SWDistRing -Id 3 -ManualOnly
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param(
        [Parameter(Mandatory)][ValidateRange(0, 9)][int]$Id,
        [string]$Name,
        [ValidateRange(0, 365)][int]$DelayDays = -1,
        [switch]$ManualOnly,
        [switch]$Default,
        [string]$Share
    )
    if ($DelayDays -ge 0 -and $ManualOnly) { throw '-DelayDays und -ManualOnly schließen sich aus.' }
    if (-not $Name -and $DelayDays -lt 0 -and -not $ManualOnly -and -not $Default) { throw 'Nichts zu ändern: -Name, -DelayDays, -ManualOnly oder -Default angeben.' }
    $s = Get-SWDistSharePath $Share
    $cfg = Get-SWDistConfigFile -Name rings -Share $s
    $ring = ConvertTo-SWDistArray $cfg.rings | Where-Object { [int]$_.id -eq $Id } | Select-Object -First 1
    if (-not $ring) { throw "Ring $Id existiert nicht." }
    if ($Name) { $ring.name = $Name }
    if ($DelayDays -ge 0) { $ring | Add-Member -NotePropertyName delayDays -NotePropertyValue $DelayDays -Force }
    if ($ManualOnly) { $ring | Add-Member -NotePropertyName delayDays -NotePropertyValue $null -Force }
    if ($Default) {
        if ($null -eq (Get-SWDistProperty $ring 'delayDays')) { Write-Warning "Ring $Id gibt nur manuell frei: neue Clients bekommen dann keine Updates ohne RingOverrides." }
        $cfg | Add-Member -NotePropertyName defaultRing -NotePropertyValue $Id -Force
    }
    if ($PSCmdlet.ShouldProcess("Ring $Id", 'ändern')) {
        Save-SWDistConfigFile -Name rings -InputObject $cfg -Share $s
        if ($Default) {
            # clients.json defaults.ring hat beim Agent Vorrang vor rings.defaultRing: mitziehen.
            $ccfg = Get-SWDistConfigFile -Name clients -Share $s
            $defaults = Get-SWDistProperty $ccfg 'defaults'
            if ($null -ne $defaults -and $null -ne (Get-SWDistProperty $defaults 'ring') -and [int]$defaults.ring -ne $Id) {
                $defaults.ring = $Id
                Save-SWDistConfigFile -Name clients -InputObject $ccfg -Share $s
            }
        }
        Get-SWDistRing -Share $s | Where-Object Id -eq $Id
    }
}

#endregion
