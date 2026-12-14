#Requires -Version 5.1
<#
    SWDist - Targeting: Identität (Ring, Kategorien), Ring-Freigabe, Sollzustand.
    Reine Logik ohne Systemzugriff, damit Agent, Admin-Vorschau und Pester-Tests sie teilen.
#>

function Test-SWDistCategoryRule {
    <#
        Prüft eine Kategorie-Regel gegen die Fakten eines Clients.
        Facts: Hostname, Chassis (Laptop|Desktop), Manufacturer, Model, OsBuild, OsCaption, Tags (Hashtable).
        Register-Kategorien werden nicht hier, sondern über das Client-Register zugeordnet.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]$Rule,
        [Parameter(Mandatory)]$Facts
    )
    $type  = [string](Get-SWDistProperty $Rule 'type' '')
    $value = Get-SWDistProperty $Rule 'value'

    switch ($type) {
        'All'      { return $true }
        'Register' { return $false }
        'Hostname' {
            foreach ($pattern in (ConvertTo-SWDistArray $value)) {
                if ([string](Get-SWDistProperty $Facts 'Hostname' '') -like [string]$pattern) { return $true }
            }
            return $false
        }
        'Chassis'  { return ([string](Get-SWDistProperty $Facts 'Chassis' '') -eq [string]$value) }
        'Hardware' {
            # { "type": "Hardware", "property": "Model", "value": "Latitude*" }
            $prop = [string](Get-SWDistProperty $Rule 'property' 'Model')
            if ($prop -notin @('Manufacturer', 'Model')) { return $false }
            return ([string](Get-SWDistProperty $Facts $prop '') -like [string]$value)
        }
        'OS'       {
            $build = [int](Get-SWDistProperty $Facts 'OsBuild' 0)
            $min   = Get-SWDistProperty $Rule 'minBuild'
            $max   = Get-SWDistProperty $Rule 'maxBuild'
            $edition = Get-SWDistProperty $Rule 'caption'
            if ($null -ne $min -and $build -lt [int]$min) { return $false }
            if ($null -ne $max -and $build -gt [int]$max) { return $false }
            if ($edition -and ([string](Get-SWDistProperty $Facts 'OsCaption' '') -notlike [string]$edition)) { return $false }
            return $true
        }
        'Tag'      {
            $tags = Get-SWDistProperty $Facts 'Tags'
            if ($null -eq $tags) { return $false }
            $tagValue = Get-SWDistProperty $tags ([string]$value)
            return ($null -ne $tagValue -and [string]$tagValue -ne '' -and [string]$tagValue -ne '0')
        }
        default    { return $false }
    }
}

function Resolve-SWDistIdentity {
    <#
        Ermittelt Ring und Kategorien eines Clients.
        Ring: Client-Register > lokaler Tag "Ring" > clients.defaults.ring > rings.defaultRing.
        Kategorien: Register (bzw. defaults.categories bei unbekannten Clients) + regelbasierte Kategorien.
        Strikter Modus: unbekannter Client und defaults.categories leer => keine Kategorien.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]$Facts,
        [Parameter(Mandatory)]$Clients,
        [Parameter(Mandatory)]$Categories,
        [Parameter(Mandatory)]$Rings
    )
    $clientId = [string](Get-SWDistProperty $Facts 'ClientId' '')
    $entry = $null
    foreach ($c in (ConvertTo-SWDistArray (Get-SWDistProperty $Clients 'clients'))) {
        if ($clientId -and ([string](Get-SWDistProperty $c 'clientId' '')) -eq $clientId) { $entry = $c; break }
    }
    $defaults = Get-SWDistProperty $Clients 'defaults'
    $reasons  = New-Object System.Collections.Generic.List[string]

    # Ring
    $ring = $null
    if ($entry -and $null -ne (Get-SWDistProperty $entry 'ring')) {
        $ring = [int](Get-SWDistProperty $entry 'ring'); $reasons.Add("Ring $ring aus Client-Register")
    } else {
        $tagRing = Get-SWDistProperty (Get-SWDistProperty $Facts 'Tags') 'Ring'
        if ($null -ne $tagRing -and [string]$tagRing -match '^\d+$') {
            $ring = [int]$tagRing; $reasons.Add("Ring $ring aus lokalem Tag")
        } elseif ($null -ne (Get-SWDistProperty $defaults 'ring')) {
            $ring = [int](Get-SWDistProperty $defaults 'ring'); $reasons.Add("Ring $ring aus clients.defaults")
        } else {
            $ring = [int](Get-SWDistProperty $Rings 'defaultRing' 2); $reasons.Add("Ring $ring aus rings.defaultRing")
        }
    }

    # Kategorien
    $known = New-Object System.Collections.Generic.List[string]
    $categoryDefs = @(ConvertTo-SWDistArray (Get-SWDistProperty $Categories 'categories'))
    foreach ($def in $categoryDefs) { $known.Add([string](Get-SWDistProperty $def 'id')) }

    $result = New-Object System.Collections.Generic.List[string]
    if ($entry) {
        $registerCats = @(ConvertTo-SWDistArray (Get-SWDistProperty $entry 'categories'))
    } else {
        $registerCats = @(ConvertTo-SWDistArray (Get-SWDistProperty $defaults 'categories'))
        $reasons.Add('Client nicht im Register: Standardkategorien')
    }
    $strict = (-not $entry) -and ($registerCats.Count -eq 0) -and ($null -ne $defaults) -and ($null -ne (Get-SWDistProperty $defaults 'categories'))

    if (-not $strict) {
        foreach ($cat in $registerCats) {
            if ($known -contains [string]$cat) {
                if (-not $result.Contains([string]$cat)) { $result.Add([string]$cat) }
            } else {
                $reasons.Add("Unbekannte Kategorie '$cat' im Register ignoriert")
            }
        }
        foreach ($def in $categoryDefs) {
            $id = [string](Get-SWDistProperty $def 'id')
            if ($result.Contains($id)) { continue }
            if (Test-SWDistCategoryRule -Rule (Get-SWDistProperty $def 'rule') -Facts $Facts) { $result.Add($id) }
        }
    } else {
        $reasons.Add('Strikter Modus: nicht freigegebener Client erhält keine Kategorien')
    }

    # Client-Pins und Blocklisten (aus dem Tierheim-Framework übernommen), nur über das Register.
    $pins = @{}
    $blocked = @()
    if ($entry) {
        $pinObj = Get-SWDistProperty $entry 'pins'
        if ($pinObj -is [System.Collections.IDictionary]) { foreach ($k in $pinObj.Keys) { $pins[[string]$k] = [string]$pinObj[$k] } }
        elseif ($pinObj) { foreach ($p in $pinObj.PSObject.Properties) { $pins[$p.Name] = [string]$p.Value } }
        $blocked = @(ConvertTo-SWDistArray (Get-SWDistProperty $entry 'blockedPackages') | ForEach-Object { [string]$_ })
        if ($pins.Count) { $reasons.Add("Pins: $(($pins.Keys | Sort-Object | ForEach-Object { "$_=$($pins[$_])" }) -join ', ')") }
        if ($blocked.Count) { $reasons.Add("Blockiert: $($blocked -join ', ')") }
    }

    [pscustomobject]@{
        ClientId   = $clientId
        Hostname   = [string](Get-SWDistProperty $Facts 'Hostname' '')
        Registered = [bool]$entry
        Ring       = $ring
        Categories = @($result)
        Pins       = $pins
        Blocked    = $blocked
        AutomaticReboot = $(if ($entry -and $null -ne (Get-SWDistProperty $entry 'automaticReboot')) { [bool](Get-SWDistProperty $entry 'automaticReboot') } else { $null })
        Reasons    = @($reasons)
    }
}

function Get-SWDistRingReleaseDate {
    <#
        Freigabezeitpunkt einer Zuweisung für einen Ring, $null = nie (nur manuell).
        ringOverrides["<ring>"] gewinnt, sonst publishedAt + delayDays des Rings.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]$Assignment,
        [Parameter(Mandatory)][int]$Ring,
        [Parameter(Mandatory)]$Rings
    )
    $overrides = Get-SWDistProperty $Assignment 'ringOverrides'
    $override  = Get-SWDistProperty $overrides ([string]$Ring)
    if ($null -ne $override) { return (ConvertTo-SWDistDate $override) }

    $published = ConvertTo-SWDistDate (Get-SWDistProperty $Assignment 'publishedAt')
    if ($null -eq $published) { return $null }

    $ringDef = $null
    foreach ($r in (ConvertTo-SWDistArray (Get-SWDistProperty $Rings 'rings'))) {
        if ([int](Get-SWDistProperty $r 'id' -1) -eq $Ring) { $ringDef = $r; break }
    }
    if ($null -eq $ringDef) { return $null }
    $delay = Get-SWDistProperty $ringDef 'delayDays'
    if ($null -eq $delay) { return $null }
    return $published.Date.AddDays([double]$delay)
}

function Test-SWDistAssignmentReleased {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]$Assignment,
        [Parameter(Mandatory)][int]$Ring,
        [Parameter(Mandatory)]$Rings,
        [Parameter(Mandatory)][datetime]$Now
    )
    if ([bool](Get-SWDistProperty $Assignment 'halted' $false)) { return $false }
    $release = Get-SWDistRingReleaseDate -Assignment $Assignment -Ring $Ring -Rings $Rings
    return ($null -ne $release -and $Now -ge $release)
}

function Get-SWDistDesiredState {
    <#
        Berechnet den Sollzustand je Paket für einen Client.
        Konfliktregeln: Client-Block > Excluded > Uninstall > Required > Available.
        Je Intent gewinnt die höchste für den Ring freigegebene Version.
        Uninstall läuft wie Required über die Ringe (publishedAt + delayDays, ringOverrides) und die
        Notbremse (halted). "immediate": true gibt eine Deinstallation sofort für alle Ringe frei
        (Notfall, z. B. Sicherheitslücke); halted gilt auch dann. Solange keine Uninstall-Zuweisung
        für den Ring freigegeben ist, gelten die übrigen Zuweisungen weiter.
        Excluded und Client-Block wirken sofort (sie installieren und entfernen nichts).
        Client-Pin (clients.json "pins": { "<id>": "<version>" }): nur diese Version kommt in Frage,
        unabhängig von der Ring-Freigabe; die Notbremse (halted) gilt weiterhin.
        Rückgabe: Liste von Objekten (Id, Intent, Version, Revision, Deadline, Reason).
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]$Assignments,
        [Parameter(Mandatory)]$Identity,
        [Parameter(Mandatory)]$Rings,
        [Parameter(Mandatory)][datetime]$Now
    )
    $byPackage = @{}
    foreach ($a in (ConvertTo-SWDistArray (Get-SWDistProperty $Assignments 'assignments'))) {
        $pkg = [string](Get-SWDistProperty $a 'package' '')
        if (-not (Test-SWDistId $pkg)) { continue }
        if ($Identity.Categories -notcontains [string](Get-SWDistProperty $a 'category' '')) { continue }
        if (-not $byPackage.ContainsKey($pkg)) { $byPackage[$pkg] = New-Object System.Collections.Generic.List[object] }
        $byPackage[$pkg].Add($a)
    }

    $pins = Get-SWDistProperty $Identity 'Pins'
    $blockedIds = @(ConvertTo-SWDistArray (Get-SWDistProperty $Identity 'Blocked'))

    $result = New-Object System.Collections.Generic.List[object]
    foreach ($pkg in ($byPackage.Keys | Sort-Object)) {
        $list = $byPackage[$pkg]
        $intents = @($list | ForEach-Object { [string](Get-SWDistProperty $_ 'intent' '') })

        if ($blockedIds -contains $pkg) {
            $result.Add([pscustomobject]@{ Id = $pkg; Intent = 'Excluded'; Version = $null; Revision = 0; Deadline = $null; Reason = 'Für diesen Client blockiert' })
            continue
        }
        if ($intents -contains 'Excluded') {
            $result.Add([pscustomobject]@{ Id = $pkg; Intent = 'Excluded'; Version = $null; Revision = 0; Deadline = $null; Reason = 'Excluded über Kategorie' })
            continue
        }
        if ($intents -contains 'Uninstall') {
            $u = $null
            $how = $null
            foreach ($cand in @($list | Where-Object { (Get-SWDistProperty $_ 'intent') -eq 'Uninstall' })) {
                if ([bool](Get-SWDistProperty $cand 'halted' $false)) { continue }
                if ([bool](Get-SWDistProperty $cand 'immediate' $false)) { $u = $cand; $how = 'sofort (immediate)'; break }
                if (Test-SWDistAssignmentReleased -Assignment $cand -Ring $Identity.Ring -Rings $Rings -Now $Now) { $u = $cand; $how = "Ring $($Identity.Ring) freigegeben"; break }
            }
            if ($u) {
                $result.Add([pscustomobject]@{
                    Id = $pkg; Intent = 'Uninstall'
                    Version  = Get-SWDistProperty $u 'version'
                    Revision = [int](Get-SWDistProperty $u 'revision' 0)
                    Deadline = $null; Reason = "Uninstall über Kategorie $(Get-SWDistProperty $u 'category'), $how"
                })
                continue
            }
        }

        $pin = $null
        if ($pins -and $pins.ContainsKey($pkg)) { $pin = [string]$pins[$pkg] }
        $chosen = $null
        foreach ($intent in @('Required', 'Available')) {
            $best = $null
            foreach ($a in ($list | Where-Object { (Get-SWDistProperty $_ 'intent') -eq $intent })) {
                if ($pin) {
                    if ((Compare-SWDistVersion (Get-SWDistProperty $a 'version') $pin) -ne 0) { continue }
                    if ([bool](Get-SWDistProperty $a 'halted' $false)) { continue }
                } elseif (-not (Test-SWDistAssignmentReleased -Assignment $a -Ring $Identity.Ring -Rings $Rings -Now $Now)) { continue }
                if ($null -eq $best -or (Compare-SWDistVersion (Get-SWDistProperty $a 'version') (Get-SWDistProperty $best 'version') `
                        ([int](Get-SWDistProperty $a 'revision' 1)) ([int](Get-SWDistProperty $best 'revision' 1))) -gt 0) {
                    $best = $a
                }
            }
            if ($best) { $chosen = $best; break }
        }
        if ($null -eq $chosen) { continue }   # noch nicht für diesen Ring freigegeben

        $result.Add([pscustomobject]@{
            Id       = $pkg
            Intent   = [string](Get-SWDistProperty $chosen 'intent')
            Version  = [string](Get-SWDistProperty $chosen 'version')
            Revision = [int](Get-SWDistProperty $chosen 'revision' 1)
            Deadline = ConvertTo-SWDistDate (Get-SWDistProperty $chosen 'deadline')
            Reason   = if ($pin) { "$(Get-SWDistProperty $chosen 'intent') über Kategorie $(Get-SWDistProperty $chosen 'category'), Client-Pin $pin" }
                       else { "$(Get-SWDistProperty $chosen 'intent') über Kategorie $(Get-SWDistProperty $chosen 'category'), Ring $($Identity.Ring) freigegeben" }
        })
    }
    return $result.ToArray()
}
