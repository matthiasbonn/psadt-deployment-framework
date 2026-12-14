#Requires -Version 5.1
<#
    SWDist - Planung: Aktionsliste, Wartungsfenster, Wiederholungen, Self-Service-Prüfung,
    Abhängigkeiten, Katalogansicht. Reine Logik ohne Systemzugriff.

    Begriffe:
      Detection  Hashtable Id -> @{ Installed = bool (Zielversion erkannt);
                                    MarkerVersion; MarkerRevision; MarkerSource }
      State      Hashtable aus state.json: @{ packages = @{ <id> = @{...} }; selfService = @( @{user; at} ) }
#>

function Get-SWDistExitCodeResult {
    <#
        Bewertet PSADT-Exit-Codes.
        Success | SuccessReboot | Deferred (Benutzer hat verschoben) | Retry (später erneut) | Failed
    #>
    param([int]$ExitCode, [int[]]$SuccessCodes = @(0), [int[]]$RebootCodes = @(3010, 1641))
    if ($SuccessCodes -contains $ExitCode) { return 'Success' }
    if ($RebootCodes -contains $ExitCode)  { return 'SuccessReboot' }
    switch ($ExitCode) {
        1602 { return 'Deferred' }   # PSADT: Benutzer hat verschoben/abgebrochen
        1618 { return 'Retry' }      # andere Installation läuft bzw. Timeout im Schließen-Dialog
        default { return 'Failed' }
    }
}

function Test-SWDistMaintenanceWindow {
    <#
        $true, wenn $Now in einem Wartungsfenster liegt oder keine Fenster definiert sind.
        Fenster: @{ days = @('Monday',...); start = 'HH:mm'; end = 'HH:mm' }.
        end < start bedeutet Mitternachtsübergang (z. B. 22:00-06:00): days gilt dann für den Starttag,
        der Teil nach Mitternacht gehört zum Vortag.
    #>
    param($Windows, [Parameter(Mandatory)][datetime]$Now)
    $list = @(ConvertTo-SWDistArray $Windows)
    if ($list.Count -eq 0) { return $true }
    $time = $Now.ToString('HH:mm', [System.Globalization.CultureInfo]::InvariantCulture)
    $today = $Now.DayOfWeek.ToString()
    $yesterday = $Now.AddDays(-1).DayOfWeek.ToString()
    foreach ($w in $list) {
        $days  = @(ConvertTo-SWDistArray (Get-SWDistProperty $w 'days'))
        $start = [string](Get-SWDistProperty $w 'start' '00:00')
        $end   = [string](Get-SWDistProperty $w 'end' '23:59')
        if ($end -ge $start) {
            if ($days.Count -gt 0 -and ($days -notcontains $today)) { continue }
            if ($time -ge $start -and $time -le $end) { return $true }
        } else {
            # Mitternachtsübergang: Abendteil am Starttag, Morgenteil am Folgetag.
            if ($time -ge $start -and ($days.Count -eq 0 -or $days -contains $today)) { return $true }
            if ($time -le $end -and ($days.Count -eq 0 -or $days -contains $yesterday)) { return $true }
        }
    }
    return $false
}

function Get-SWDistRetryGate {
    <#
        Prüft, ob ein Paket nach früheren Fehlern jetzt wieder versucht werden darf.
        Rückgabe: $null = erlaubt, sonst Grund (MaxAttemptsReached | RetryPending).
    #>
    param($State, [string]$Id, [string]$Key, [datetime]$Now, [int]$MaxAttempts = 5)
    $pkgState = $null
    if ($State -and $State['packages'] -and $State['packages'].ContainsKey($Id)) { $pkgState = $State['packages'][$Id] }
    if ($null -eq $pkgState -or [string]$pkgState['key'] -ne $Key) { return $null }
    if ([string]$pkgState['status'] -eq 'Failed' -and [int]$pkgState['attempts'] -ge $MaxAttempts) { return 'MaxAttemptsReached' }
    $next = ConvertTo-SWDistDate $pkgState['nextAttempt']
    if ($null -ne $next -and $Now -lt $next) { return 'RetryPending' }
    return $null
}

function New-SWDistAction {
    param(
        [string]$Id, [ValidateSet('Install', 'Uninstall', 'Repair')][string]$Action,
        [string]$Kind, $Version, [int]$Revision, [string]$Trigger = 'Assignment',
        [bool]$NoDefer = $false, [string]$User = $null, [string]$Reason = ''
    )
    [pscustomobject]@{
        Id = $Id; Action = $Action; Kind = $Kind; Version = $Version; Revision = $Revision
        Trigger = $Trigger; NoDefer = $NoDefer; User = $User; Reason = $Reason; Blocked = $null
    }
}

function Get-SWDistActionPlan {
    <#
        Leitet aus Soll- und Istzustand die Aktionen dieses Laufs ab (ohne Self-Service).
        Rückgabe: @{ Actions = [list]; Skipped = [list] } - Skipped enthält Id und Grund.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][AllowEmptyCollection()]$Desired,
        [Parameter(Mandatory)][hashtable]$Detection,
        [hashtable]$State = @{},
        [Parameter(Mandatory)][datetime]$Now,
        $MaintenanceWindows = @(),
        [int]$MaxAttempts = 5
    )
    $actions = New-Object System.Collections.Generic.List[object]
    $skipped = New-Object System.Collections.Generic.List[object]
    $inWindow = Test-SWDistMaintenanceWindow -Windows $MaintenanceWindows -Now $Now

    foreach ($d in $Desired) {
        $det = $Detection[$d.Id]
        if ($null -eq $det) { $skipped.Add([pscustomobject]@{ Id = $d.Id; Reason = 'NoDetection' }); continue }
        $key = $null
        if ($d.Version) { $key = Get-SWDistPackageKey -Version $d.Version -Revision $d.Revision }

        switch ($d.Intent) {
            'Excluded' { continue }
            'Uninstall' {
                if (-not $det.Installed) { continue }
                $gate = Get-SWDistRetryGate -State $State -Id $d.Id -Key ("uninstall:" + $key) -Now $Now -MaxAttempts $MaxAttempts
                if ($gate) { $skipped.Add([pscustomobject]@{ Id = $d.Id; Reason = $gate }); continue }
                if (-not $inWindow) { $skipped.Add([pscustomobject]@{ Id = $d.Id; Reason = 'OutsideMaintenanceWindow' }); continue }
                $actions.Add((New-SWDistAction -Id $d.Id -Action Uninstall -Kind 'Uninstall' -Version $d.Version -Revision $d.Revision -Reason $d.Reason))
            }
            { $_ -in @('Required', 'Available') } {
                if ($det.Installed) { continue }
                $hasOlder = $false
                if ($det.MarkerVersion) {
                    $hasOlder = (Compare-SWDistVersion $det.MarkerVersion $d.Version ([int]$det.MarkerRevision) ([int]$d.Revision)) -lt 0
                }
                # Available: nur bereits (über das Framework) installierte Pakete automatisch aktualisieren.
                if ($d.Intent -eq 'Available' -and -not $hasOlder) { continue }

                $gate = Get-SWDistRetryGate -State $State -Id $d.Id -Key $key -Now $Now -MaxAttempts $MaxAttempts
                if ($gate) { $skipped.Add([pscustomobject]@{ Id = $d.Id; Reason = $gate }); continue }

                $deadlinePassed = ($null -ne $d.Deadline -and $Now -ge $d.Deadline)
                if (-not $inWindow -and -not $deadlinePassed) {
                    $skipped.Add([pscustomobject]@{ Id = $d.Id; Reason = 'OutsideMaintenanceWindow' }); continue
                }
                $kind = 'Install'
                if ($hasOlder) { $kind = 'Update' }
                $actions.Add((New-SWDistAction -Id $d.Id -Action Install -Kind $kind -Version $d.Version -Revision $d.Revision -NoDefer $deadlinePassed -Reason $d.Reason))
            }
        }
    }
    return @{ Actions = $actions; Skipped = $skipped }
}

function Test-SWDistQueueRequest {
    <#
        Prüft einen Self-Service-Auftrag. Der Auftrag gilt als nicht vertrauenswürdig:
        Nur Paket-ID und Aktion werden verwendet, alles andere wird ignoriert.
        Rückgabe: @{ Accepted = bool; Reason = string; Action = <Aktion oder $null> }
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]$Request,
        [string]$User = 'unbekannt',
        [Parameter(Mandatory)][AllowEmptyCollection()]$Desired,
        [Parameter(Mandatory)][hashtable]$Detection,
        [hashtable]$State = @{},
        [Parameter(Mandatory)][datetime]$Now,
        [int]$MaxPerHour = 10
    )
    $reject = { param($r) return @{ Accepted = $false; Reason = $r; Action = $null } }

    $id = [string](Get-SWDistProperty $Request 'package' '')
    $actionText = [string](Get-SWDistProperty $Request 'action' '')
    if (-not (Test-SWDistId $id)) { return (& $reject 'InvalidPackageId') }
    $action = @('Install', 'Uninstall', 'Repair') | Where-Object { $_ -eq $actionText } | Select-Object -First 1
    if (-not $action) { return (& $reject 'InvalidAction') }

    # Rate-Limit je Benutzer und Stunde
    $recent = 0
    foreach ($e in (ConvertTo-SWDistArray $State['selfService'])) {
        $at = ConvertTo-SWDistDate $e['at']
        if ([string]$e['user'] -eq $User -and $null -ne $at -and $at -gt $Now.AddHours(-1)) { $recent++ }
    }
    if ($recent -ge $MaxPerHour) { return (& $reject 'RateLimit') }

    $d = $Desired | Where-Object { $_.Id -eq $id } | Select-Object -First 1
    if ($null -eq $d) { return (& $reject 'NotAssigned') }
    $det = $Detection[$id]
    $installed = ($det -and $det.Installed)

    switch ($action) {
        'Install' {
            if ($d.Intent -ne 'Available') { return (& $reject "NotAvailable($($d.Intent))") }
            if ($installed) { return (& $reject 'AlreadyInstalled') }
            $kind = 'Install'
            if ($det -and $det.MarkerVersion) { $kind = 'Update' }
            $a = New-SWDistAction -Id $id -Action Install -Kind $kind -Version $d.Version -Revision $d.Revision -Trigger SelfService -User $User -Reason "Self-Service durch $User"
        }
        'Repair' {
            if ($d.Intent -notin @('Available', 'Required')) { return (& $reject "NotAvailable($($d.Intent))") }
            if (-not $installed) { return (& $reject 'NotInstalled') }
            $a = New-SWDistAction -Id $id -Action Repair -Kind 'Repair' -Version $d.Version -Revision $d.Revision -Trigger SelfService -User $User -Reason "Self-Service-Reparatur durch $User"
        }
        'Uninstall' {
            if ($d.Intent -ne 'Available') { return (& $reject "NotAvailable($($d.Intent))") }
            if (-not $det -or [string]$det.MarkerSource -ne 'SelfService') { return (& $reject 'NotInstalledBySelfService') }
            $a = New-SWDistAction -Id $id -Action Uninstall -Kind 'Uninstall' -Version $d.Version -Revision $d.Revision -Trigger SelfService -User $User -Reason "Self-Service-Deinstallation durch $User"
        }
    }
    return @{ Accepted = $true; Reason = 'OK'; Action = $a }
}

function Sort-SWDistActions {
    <#
        Ordnet Aktionen: zuerst Deinstallationen, dann Installationen in Abhängigkeitsreihenfolge.
        Fehlt eine Abhängigkeit (weder installiert noch geplant), wird die Aktion als Blocked markiert.
        Dependencies: Hashtable Id -> string[]
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][AllowEmptyCollection()]$Actions,
        [hashtable]$Dependencies = @{},
        [string[]]$InstalledIds = @()
    )
    $uninstalls = @($Actions | Where-Object { $_.Action -eq 'Uninstall' })
    $others     = @($Actions | Where-Object { $_.Action -ne 'Uninstall' })
    $planned = @{}
    foreach ($a in $others) { $planned[$a.Id] = $a }

    $ordered = New-Object System.Collections.Generic.List[object]
    $visiting = @{}
    $done = @{}

    $visit = $null
    $visit = {
        param($a)
        if ($done.ContainsKey($a.Id)) { return }
        if ($visiting.ContainsKey($a.Id)) { $a.Blocked = 'DependencyCycle'; return }
        $visiting[$a.Id] = $true
        foreach ($dep in (ConvertTo-SWDistArray $Dependencies[$a.Id])) {
            if ($InstalledIds -contains $dep) { continue }
            if ($planned.ContainsKey($dep)) {
                & $visit $planned[$dep]
                if ($planned[$dep].Blocked -and -not $a.Blocked) { $a.Blocked = "DependencyBlocked($dep)" }
            } elseif (-not $a.Blocked) {
                $a.Blocked = "DependencyMissing($dep)"
            }
        }
        $visiting.Remove($a.Id)
        $done[$a.Id] = $true
        $ordered.Add($a)
    }
    foreach ($a in $others) { & $visit $a }

    $result = New-Object System.Collections.Generic.List[object]
    foreach ($u in $uninstalls) { $result.Add($u) }
    foreach ($o in $ordered) { $result.Add($o) }
    return $result.ToArray()
}

function Update-SWDistPackageState {
    <#
        Trägt das Ergebnis einer Aktion in den State ein und berechnet den nächsten Versuch.
        Result: Success | SuccessReboot | Deferred | Retry | Failed | DetectionMismatch
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][hashtable]$State,
        [Parameter(Mandatory)][string]$Id,
        [Parameter(Mandatory)][string]$Key,
        [Parameter(Mandatory)][string]$Result,
        [int]$ExitCode = 0,
        [string]$ErrorText = $null,
        [Parameter(Mandatory)][datetime]$Now,
        [int[]]$RetryHours = @(2, 8, 24, 24),
        [string]$Action = 'Install'
    )
    if (-not $State.ContainsKey('packages') -or $null -eq $State['packages']) { $State['packages'] = @{} }
    $old = $State['packages'][$Id]
    $attempts = 0
    if ($old -and [string]$old['key'] -eq $Key) { $attempts = [int]$old['attempts'] }

    $entry = @{
        key = $Key; action = $Action; lastExitCode = $ExitCode; lastAttempt = $Now.ToString('s')
        lastError = $ErrorText; nextAttempt = $null; attempts = $attempts
    }
    switch ($Result) {
        { $_ -in @('Success', 'SuccessReboot') } {
            $entry['status'] = 'Installed'
            if ($Action -eq 'Uninstall') { $entry['status'] = 'Removed' }
            $entry['attempts'] = 0
        }
        'Deferred' {
            # Verschieben durch den Benutzer zählt nicht als Fehlversuch.
            $entry['status'] = 'Deferred'
            $entry['nextAttempt'] = $Now.AddHours(2).ToString('s')
        }
        'Retry' {
            $entry['status'] = 'Pending'
            $entry['nextAttempt'] = $Now.AddMinutes(30).ToString('s')
        }
        default {
            $attempts++
            $entry['attempts'] = $attempts
            $entry['status'] = 'Failed'
            $idx = [Math]::Min($attempts - 1, $RetryHours.Count - 1)
            if ($idx -ge 0) { $entry['nextAttempt'] = $Now.AddHours($RetryHours[$idx]).ToString('s') }
            if ($Result -eq 'DetectionMismatch') { $entry['lastError'] = 'DetectionMismatch: Exit-Code OK, Detection widerspricht' }
        }
    }
    $State['packages'][$Id] = $entry
    return $entry
}

function Get-SWDistCatalogView {
    <#
        Baut die lokale Katalogsicht für die Self-Service-App.
        Nur Pakete, die für diesen Client Available oder Required sind und im zentralen Katalog sichtbar.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][AllowEmptyCollection()]$Desired,
        [Parameter(Mandatory)][hashtable]$Detection,
        [hashtable]$State = @{},
        $Catalog,
        [datetime]$Now = (Get-Date)
    )
    $entries = New-Object System.Collections.Generic.List[object]
    $catalogPackages = @(ConvertTo-SWDistArray (Get-SWDistProperty $Catalog 'packages'))
    foreach ($d in $Desired) {
        if ($d.Intent -notin @('Available', 'Required')) { continue }
        $c = $catalogPackages | Where-Object { (Get-SWDistProperty $_ 'id') -eq $d.Id } | Select-Object -First 1
        if ($null -eq $c -or -not [bool](Get-SWDistProperty $c 'visible' $true)) { continue }
        $det = $Detection[$d.Id]
        $pkgState = $null
        if ($State['packages']) { $pkgState = $State['packages'][$d.Id] }
        $key = Get-SWDistPackageKey -Version $d.Version -Revision $d.Revision

        $status = 'NotInstalled'
        if ($det -and $det.Installed) { $status = 'Installed' }
        elseif ($pkgState -and [string]$pkgState['key'] -eq $key -and [string]$pkgState['status'] -eq 'Failed') { $status = 'Failed' }
        elseif ($det -and $det.MarkerVersion) { $status = 'UpdateAvailable' }

        $entries.Add([pscustomobject]@{
            id           = $d.Id
            name         = [string](Get-SWDistProperty $c 'name' $d.Id)
            publisher    = [string](Get-SWDistProperty $c 'publisher' '')
            description  = [string](Get-SWDistProperty $c 'description' '')
            category     = [string](Get-SWDistProperty $c 'category' 'Sonstiges')
            icon         = [string](Get-SWDistProperty $c 'icon' '')
            version      = $d.Version
            intent       = $d.Intent
            managed      = ($d.Intent -eq 'Required')
            status       = $status
            canInstall   = ($d.Intent -eq 'Available' -and $status -ne 'Installed')
            canUninstall = ($d.Intent -eq 'Available' -and $status -eq 'Installed' -and $det -and [string]$det.MarkerSource -eq 'SelfService')
            canRepair    = ($status -eq 'Installed')
        })
    }
    return [pscustomobject]@{ generatedAt = $Now.ToString('s'); packages = $entries.ToArray() }
}

function Get-SWDistRebootDecision {
    <#
        Entscheidet, ob der Agent nach dem Lauf einen Neustart auslöst.
        Policy (framework.json "reboot"): automatic (bool), onlyInMaintenanceWindow (bool, Standard true), delayMinutes.
        ClientOverride: automaticReboot aus dem Client-Register ($null = Policy gilt).
        Rückgabe: @{ Reboot = bool; Reason = string; DelaySeconds = int }
    #>
    param(
        $Policy, $ClientOverride = $null, $PendingSince, $ScheduledAt,
        [Parameter(Mandatory)][bool]$InMaintenanceWindow
    )
    $no = { param($r) @{ Reboot = $false; Reason = $r; DelaySeconds = 0 } }
    if (-not $PendingSince) { return (& $no 'KeinNeustartNoetig') }
    $automatic = [bool](Get-SWDistProperty $Policy 'automatic' $false)
    if ($null -ne $ClientOverride) { $automatic = [bool]$ClientOverride }
    if (-not $automatic) { return (& $no 'AutomatikAus') }
    if ($ScheduledAt) { return (& $no 'BereitsGeplant') }
    if ([bool](Get-SWDistProperty $Policy 'onlyInMaintenanceWindow' $true) -and -not $InMaintenanceWindow) { return (& $no 'AusserhalbWartungsfenster') }
    $delay = [int](Get-SWDistProperty $Policy 'delayMinutes' 5)
    if ($delay -lt 1) { $delay = 1 }
    return @{ Reboot = $true; Reason = 'OK'; DelaySeconds = $delay * 60 }
}

function Resolve-SWDistDeployMode {
    <#
        DeployMode für PSADT: Self-Service immer Interactive, sonst Vorgabe aus package.json.
    #>
    param($Package, [string]$Action, [string]$Trigger)
    if ($Trigger -eq 'SelfService') { return 'Interactive' }
    $section = Get-SWDistProperty $Package ($Action.ToLowerInvariant())
    $mode = [string](Get-SWDistProperty $section 'deployMode' '')
    if ($mode -in @('Auto', 'Interactive', 'NonInteractive', 'Silent')) { return $mode }
    if ($Action -eq 'Install') { return 'Auto' }
    return 'Silent'
}
