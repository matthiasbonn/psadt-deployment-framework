#Requires -Version 5.1
<#
    SWDist - Agent-Lauf (Orchestrierung). Läuft als SYSTEM über den geplanten Task.
#>

function Get-SWDistPaths {
    param([string]$Root = (Join-Path $env:ProgramData 'SWDist'))
    [pscustomobject]@{
        Root        = $Root
        Settings    = Join-Path $Root 'agent.json'
        State       = Join-Path $Root 'State'
        StateFile   = Join-SWDistPath $Root 'State\state.json'
        Identity    = Join-SWDistPath $Root 'State\identity.json'
        CatalogView = Join-SWDistPath $Root 'State\catalog-view.json'
        ConfigCache = Join-SWDistPath $Root 'State\config-cache'
        Credential  = Join-SWDistPath $Root 'State\share.cred'
        Cache       = Join-Path $Root 'Cache'
        MetaCache   = Join-SWDistPath $Root 'Cache\_meta'
        Queue       = Join-Path $Root 'Queue'
        Logs        = Join-Path $Root 'Logs'
        LogFile     = Join-SWDistPath $Root 'Logs\SWDistAgent.log'
    }
}

function Get-SWDistConfig {
    <#
        Lädt die Config vom Share und cached sie. Ist eine Datei ungültig oder der Share offline,
        wird die letzte gültige Config aus dem Cache verwendet.
        Mit Signaturprüfung (agent.json "signing") gilt eine Datei auch dann als ungültig, wenn ihre Signatur fehlt
        oder falsch ist (Enforce) oder wenn sie älter signiert ist als der zuletzt akzeptierte Stand (Rollback-Schutz).
    #>
    param([string]$SharePath, [bool]$Online, [Parameter(Mandatory)][string]$CacheDir, $Signing = $script:SWDistSigning)
    $names = @('framework', 'rings', 'categories', 'assignments', 'clients')
    $required = @{ framework = $null; rings = 'rings'; categories = 'categories'; assignments = 'assignments'; clients = 'clients' }
    $config = @{}
    $fresh = @{}
    $valid = $true
    $mode = Get-SWDistSigningMode $Signing
    $seenFile = Join-Path $CacheDir 'signatures.json'
    $seen = ConvertTo-SWDistHashtable (Read-SWDistJson -Path $seenFile)
    if (-not $seen) { $seen = @{} }
    $signedAt = @{}
    if ($Online) {
        foreach ($n in $names) {
            $path = Join-SWDistPath $SharePath "Repository\Config\$n.json"
            try {
                $read = Read-SWDistVerifiedJson -Path $path -RelativePath "Repository/Config/$n.json" -Signing $Signing
                $obj = if ($read) { $read.Object } else { $null }
                if ($null -eq $obj) { throw 'fehlt' }
                if ($read.SignedAt) {
                    $last = [datetime]::MinValue
                    $hasLast = $seen[$n] -and [datetime]::TryParseExact([string]$seen[$n], $script:SWDistSigTimeFormat, [System.Globalization.CultureInfo]::InvariantCulture,
                        ([System.Globalization.DateTimeStyles]::AdjustToUniversal -bor [System.Globalization.DateTimeStyles]::AssumeUniversal), [ref]$last)
                    if ($hasLast -and $read.SignedAt -lt $last) {
                        $msg = "älter signiert ($($read.SignedAt.ToString('s'))Z) als der zuletzt akzeptierte Stand ($($last.ToString('s'))Z)"
                        if ($mode -eq 'Enforce') { throw $msg }
                        Write-SWDistLog "Config $n.json $msg (Audit)" -Severity Warning -Component Signing
                    }
                    $signedAt[$n] = $read.SignedAt
                }
                if ($required[$n] -and $null -eq $obj.PSObject.Properties[$required[$n]]) { throw "Eigenschaft '$($required[$n])' fehlt" }
                $fresh[$n] = $obj
            } catch {
                Write-SWDistLog "Config $n.json ungültig: $($_.Exception.Message). Verwende Cache." -Severity Error -Component Config
                $valid = $false
            }
        }
    }
    if ($Online -and $valid) {
        foreach ($n in $names) {
            Write-SWDistJson -Path (Join-Path $CacheDir "$n.json") -InputObject $fresh[$n]
            $config[$n] = $fresh[$n]
            if ($signedAt[$n]) { $seen[$n] = $signedAt[$n].ToString($script:SWDistSigTimeFormat, [System.Globalization.CultureInfo]::InvariantCulture) }
        }
        if ($signedAt.Count -gt 0) { Write-SWDistJson -Path $seenFile -InputObject $seen }
        $config['source'] = 'Share'
        return $config
    }
    foreach ($n in $names) {
        $config[$n] = Read-SWDistJson -Path (Join-Path $CacheDir "$n.json")
        if ($null -eq $config[$n] -and $n -ne 'framework') { throw "Keine gültige Config für $n (weder Share noch Cache)." }
    }
    $config['source'] = 'Cache'
    return $config
}

function Get-SWDistPackageInfo {
    <#
        Liefert package.json und Repository-Ordner einer Paketversion. Ohne Version: höchste veröffentlichte.
        Metadaten werden lokal gecacht, damit Detection und Katalog auch offline funktionieren.
    #>
    param(
        [Parameter(Mandatory)][string]$Id, $Version, [int]$Revision = 0,
        [string]$SharePath, [bool]$Online, [Parameter(Mandatory)][string]$MetaCache,
        $Signing = $script:SWDistSigning
    )
    $pkgRoot = $null
    if ($SharePath) { $pkgRoot = Join-SWDistPath $SharePath "Repository\Packages\$Id" }
    $key = $null
    if ($Version) {
        $key = Get-SWDistPackageKey -Version $Version -Revision $Revision
    } elseif ($Online -and (Test-Path -LiteralPath $pkgRoot)) {
        $best = $null
        foreach ($dir in (Get-ChildItem -LiteralPath $pkgRoot -Directory)) {
            if ($dir.Name -notmatch '^(?<v>.+)-r(?<r>\d+)$') { continue }
            if ($null -eq $best -or (Compare-SWDistVersion $Matches.v $best.v ([int]$Matches.r) ([int]$best.r)) -gt 0) {
                $best = @{ v = $Matches.v; r = [int]$Matches.r; name = $dir.Name }
            }
        }
        if ($best) { $key = $best.name }
    }
    if (-not $key) { return $null }

    $metaFile = Join-Path (Join-Path $MetaCache $Id) "$key.json"
    $pkg = $null
    $dir = $null
    if ($Online) {
        $dir = Join-Path $pkgRoot $key
        # Signaturprüfung (Enforce) wirft hier: ein manipuliertes Paket wird weder installiert noch gecacht.
        $read = Read-SWDistVerifiedJson -Path (Join-Path $dir 'package.json') -RelativePath "Repository/Packages/$Id/$key/package.json" -Signing $Signing
        if ($read) { $pkg = $read.Object }
        if ($pkg) { Write-SWDistJson -Path $metaFile -InputObject $pkg }
    }
    if (-not $pkg) { $pkg = Read-SWDistJson -Path $metaFile }
    if (-not $pkg) { return $null }
    if ([string]$pkg.id -ne $Id) { throw "package.json von $Id/$key trägt falsche id '$($pkg.id)'." }
    [pscustomobject]@{ Id = $Id; Key = $key; Package = $pkg; Dir = $dir }
}

function Get-SWDistDetectionResult {
    <#
        Führt die Detection für ein Paket aus und ergänzt die Marker-Information.
    #>
    param([Parameter(Mandatory)]$Info, [string]$Intent, [Parameter(Mandatory)]$Paths)
    $pkg = $Info.Package
    $rule = $pkg.detection
    if ($Intent -eq 'Uninstall' -and (Get-SWDistProperty $pkg 'uninstallDetection')) { $rule = $pkg.uninstallDetection }

    $scriptPath = $null
    if ([string](Get-SWDistProperty $rule 'type') -eq 'Script') {
        # "file": eigener Skriptname (z. B. detect-uninstall.ps1 für uninstallDetection), Standard detect.ps1.
        $file = [string](Get-SWDistProperty $rule 'file' 'detect.ps1')
        if ($file -notmatch '^[A-Za-z0-9][A-Za-z0-9._-]{0,63}\.ps1$') { throw "Detection-Skriptname '$file' ungültig." }
        $scriptPath = Join-Path (Join-Path (Join-Path $Paths.Cache $Info.Id) $Info.Key) $file
        $expected = [string](Get-SWDistProperty $rule 'sha256' '')
        if ($Info.Dir -and (Test-Path -LiteralPath (Join-Path $Info.Dir $file))) {
            New-Item -Path (Split-Path $scriptPath) -ItemType Directory -Force | Out-Null
            Copy-Item -LiteralPath (Join-Path $Info.Dir $file) -Destination $scriptPath -Force
        }
        if (-not (Test-Path -LiteralPath $scriptPath) -or (Get-FileHash -LiteralPath $scriptPath -Algorithm SHA256).Hash -ne $expected.ToUpperInvariant()) {
            throw "$file fehlt oder SHA-256 stimmt nicht."
        }
    }
    $installed = Test-SWDistDetection -Detection $rule -ScriptPath $scriptPath
    $marker = Get-SWDistMarker -Id $Info.Id
    [pscustomobject]@{
        Installed      = [bool]$installed
        MarkerVersion  = if ($marker) { $marker.Version } else { $null }
        MarkerRevision = if ($marker) { $marker.Revision } else { 0 }
        MarkerSource   = if ($marker) { $marker.Source } else { $null }
    }
}

function Invoke-SWDistAction {
    <#
        Führt eine geplante Aktion aus: Anforderungen, Cache, ggf. Vorversion entfernen, PSADT, Detection.
        Rückgabe: @{ Result; ExitCode; Error }
    #>
    param([Parameter(Mandatory)]$Action, [Parameter(Mandatory)]$Info, [Parameter(Mandatory)]$Facts,
          [Parameter(Mandatory)]$Paths, [string]$SharePath)
    $pkg = $Info.Package
    $bootRoot = $null
    if ($SharePath) { $bootRoot = Join-SWDistPath $SharePath 'Repository\Bootstrap' }
    try {
        if ($Action.Action -eq 'Install') {
            $why = Test-SWDistRequirements -Package $pkg -Facts $Facts
            if ($why) {
                if ($why.Transient) {
                    Write-SWDistLog "$($Info.Id): Preflight nicht erfüllt ($($why.Reason)), später erneut" -Component Action
                    return @{ Result = 'Retry'; ExitCode = -1; Error = "Preflight: $($why.Reason)" }
                }
                return @{ Result = 'Failed'; ExitCode = -1; Error = "Anforderung nicht erfüllt: $($why.Reason)" }
            }
        }

        # Supersedence: Vorversion desselben Pakets vorher deinstallieren, wenn package.json das verlangt.
        if ($Action.Kind -eq 'Update') {
            $marker = Get-SWDistMarker -Id $Info.Id
            $rule = ConvertTo-SWDistArray (Get-SWDistProperty $pkg 'supersedes') |
                Where-Object { (Get-SWDistProperty $_ 'id') -eq $Info.Id -and (Get-SWDistProperty $_ 'action') -eq 'Uninstall' } |
                Select-Object -First 1
            # versionBelow begrenzt die Regel auf ältere Versionen (fehlt es, gilt die Regel für jede Vorversion).
            if ($rule -and $marker) {
                $below = Get-SWDistProperty $rule 'versionBelow'
                if ($below -and (Compare-SWDistVersion $marker.Version $below) -ge 0) { $rule = $null }
            }
            if ($rule -and $marker) {
                $old = Get-SWDistPackageInfo -Id $Info.Id -Version $marker.Version -Revision $marker.Revision -SharePath $SharePath -Online $true -MetaCache $Paths.MetaCache
                if ($old -and $old.Dir) {
                    Write-SWDistLog "Supersedence: entferne $($Info.Id) $($old.Key) vor dem Update" -Component Action
                    $oldPath = Get-SWDistPackageCache -Package $old.Package -RepositoryPackageDir $old.Dir -CacheRoot $Paths.Cache -BootstrapRoot $bootRoot
                    $oldExit = Invoke-SWDistPsadt -PackagePath $oldPath -DeploymentType Uninstall -DeployMode Silent -TimeoutMinutes ([int](Get-SWDistProperty $old.Package 'maxRuntimeMinutes' 60))
                    $oldResult = Get-SWDistExitCodeResult -ExitCode $oldExit
                    if ($oldResult -notin @('Success', 'SuccessReboot')) {
                        return @{ Result = 'Failed'; ExitCode = $oldExit; Error = "Deinstallation der Vorversion fehlgeschlagen ($oldExit)" }
                    }
                } else {
                    Write-SWDistLog "Supersedence: Vorversion $($marker.Version) nicht mehr im Repository, Update ohne Deinstallation" -Severity Warning -Component Action
                }
            }
        }

        $path = Get-SWDistPackageCache -Package $pkg -RepositoryPackageDir $Info.Dir -CacheRoot $Paths.Cache -BootstrapRoot $bootRoot
        $mode = Resolve-SWDistDeployMode -Package $pkg -Action $Action.Action -Trigger $Action.Trigger
        $exit = Invoke-SWDistPsadt -PackagePath $path -DeploymentType $Action.Action -DeployMode $mode -NoDefer:([bool]$Action.NoDefer) `
            -TimeoutMinutes ([int](Get-SWDistProperty $pkg 'maxRuntimeMinutes' 60))
        $successCodes = @(0) + @(ConvertTo-SWDistArray (Get-SWDistProperty $pkg 'successExitCodes') | ForEach-Object { [int]$_ })
        $result = Get-SWDistExitCodeResult -ExitCode $exit -SuccessCodes $successCodes
        Write-SWDistLog "$($Info.Id) $($Action.Action): Exit-Code $exit => $result" -Component Action

        if ($result -in @('Success', 'SuccessReboot')) {
            $intentForDetection = if ($Action.Action -eq 'Uninstall') { 'Uninstall' } else { 'Required' }
            $det = Get-SWDistDetectionResult -Info $Info -Intent $intentForDetection -Paths $Paths
            $expectInstalled = ($Action.Action -ne 'Uninstall')
            if ($det.Installed -ne $expectInstalled) {
                Write-SWDistLog "$($Info.Id): DetectionMismatch nach $($Action.Action) (erkannt=$($det.Installed))" -Severity Error -Component Action
                return @{ Result = 'DetectionMismatch'; ExitCode = $exit; Error = 'DetectionMismatch' }
            }
            if ($Action.Action -eq 'Uninstall') {
                Remove-SWDistMarker -Id $Info.Id
            } else {
                $source = 'Assignment'
                $existing = Get-SWDistMarker -Id $Info.Id
                if ($Action.Trigger -eq 'SelfService') { $source = 'SelfService' }
                elseif ($existing -and $existing.Source -eq 'SelfService') { $source = 'SelfService' }
                Set-SWDistMarker -Id $Info.Id -Version $pkg.version -Revision ([int](Get-SWDistProperty $pkg 'revision' 1)) -Source $source
            }
        }
        return @{ Result = $result; ExitCode = $exit; Error = $null }
    } catch {
        Write-SWDistLog "$($Info.Id) $($Action.Action) Ausnahme: $($_.Exception.Message)" -Severity Error -Component Action
        return @{ Result = 'Failed'; ExitCode = -1; Error = $_.Exception.Message }
    }
}

function Send-SWDistReport {
    <#
        Schreibt Status, Registrierung und neue Logs in die Inbox. Die Inbox ist nur Anzeige, nie Steuerung.
    #>
    param($SharePath, $Facts, $Identity, $Desired, $Detection, $State, $Paths, [datetime]$RunStart, [string]$RunResult, [bool]$PendingReboot, [string]$AgentVersion,
          [bool]$UploadLogs = $true)
    $packages = foreach ($d in $Desired) {
        $s = $null
        if ($State['packages']) { $s = $State['packages'][$d.Id] }
        $det = $Detection[$d.Id]
        $stateText = 'NotApplicable'
        if ($d.Intent -eq 'Excluded') { $stateText = 'Excluded' }
        elseif ($det -and $d.Intent -eq 'Uninstall') { $stateText = if ($det.Installed) { 'PendingUninstall' } else { 'Removed' } }
        elseif ($det -and $det.Installed) { $stateText = 'Installed' }
        elseif ($s -and $s['status'] -in @('Failed', 'Deferred', 'Pending')) { $stateText = [string]$s['status'] }
        elseif ($d.Intent -eq 'Required') { $stateText = 'Pending' }
        elseif ($d.Intent -eq 'Available') { $stateText = 'Available' }
        [pscustomobject]@{
            id = $d.Id; version = $d.Version; revision = $d.Revision; intent = $d.Intent; state = $stateText
            exitCode = if ($s) { $s['lastExitCode'] } else { $null }
            attempts = if ($s) { $s['attempts'] } else { 0 }
            lastError = if ($s) { $s['lastError'] } else { $null }
            lastAction = if ($s) { $s['lastAttempt'] } else { $null }
        }
    }
    $status = [pscustomobject]@{
        clientId = $Identity.ClientId; hostname = $Facts.Hostname; agentVersion = $AgentVersion
        lastRun = $RunStart.ToString('o'); lastRunResult = $RunResult
        ring = $Identity.Ring; categories = $Identity.Categories; registered = $Identity.Registered
        os = @{ caption = $Facts.OsCaption; build = $Facts.OsBuild }
        pendingReboot = $PendingReboot
        packages = @($packages)
    }
    $inbox = Join-Path $SharePath 'Inbox'
    try {
        Write-SWDistJson -Path (Join-SWDistPath $inbox "status\$($Identity.ClientId).json") -InputObject $status -NoAtomic
    } catch {
        Write-SWDistLog "Status konnte nicht gemeldet werden: $($_.Exception.Message)" -Severity Warning -Component Report
    }

    if (-not $Identity.Registered) {
        $last = ConvertTo-SWDistDate $State['registerSentAt']
        if ($null -eq $last -or $last -lt (Get-Date).AddDays(-1)) {
            $serial = ''
            try { $serial = [string](Get-CimInstance Win32_BIOS).SerialNumber } catch { Write-Verbose "Seriennummer nicht lesbar: $($_.Exception.Message)" }
            $reg = [pscustomobject]@{
                clientId = $Identity.ClientId; hostname = $Facts.Hostname; serialNumber = $serial
                manufacturer = $Facts.Manufacturer; model = $Facts.Model; chassis = $Facts.Chassis
                os = @{ caption = $Facts.OsCaption; build = $Facts.OsBuild }; tags = $Facts.Tags
                registeredAt = (Get-Date).ToString('o')
            }
            try {
                Write-SWDistJson -Path (Join-SWDistPath $inbox "register\$($Identity.ClientId).json") -InputObject $reg -NoAtomic
                $State['registerSentAt'] = (Get-Date).ToString('s')
            } catch {
                Write-SWDistLog "Registrierung fehlgeschlagen: $($_.Exception.Message)" -Severity Warning -Component Report
            }
        }
    }

    # Logs: alles, was seit Laufbeginn geändert wurde (Agent-Log + PSADT-Logs), flach in Inbox\logs.
    # Nur nach Aktionen oder Fehlern: ein Lauf ohne Änderung soll nicht alle 2 h das ganze Agent-Log übertragen.
    if (-not $UploadLogs) { return }
    $prefix = '{0}_{1}_' -f $Facts.Hostname, $Identity.ClientId.Substring(0, 8)
    foreach ($log in (Get-ChildItem -LiteralPath $Paths.Logs -Recurse -File -ErrorAction SilentlyContinue | Where-Object { $_.LastWriteTime -ge $RunStart.AddMinutes(-1) })) {
        try {
            $bytes = [System.IO.File]::ReadAllBytes($log.FullName)
            [System.IO.File]::WriteAllBytes((Join-Path $inbox ("logs\" + $prefix + $log.Name)), $bytes)
        } catch {
            Write-SWDistLog "Log $($log.Name) nicht hochgeladen: $($_.Exception.Message)" -Severity Warning -Component Report
        }
    }
}

function Invoke-SWDistAgent {
    <#
    .SYNOPSIS
        Ein vollständiger Agent-Lauf: Config laden, Sollzustand berechnen, Differenz abarbeiten, melden.
    .PARAMETER PlanOnly
        Nur berechnen und anzeigen, nichts installieren (für Tests durch den Admin).
    #>
    [CmdletBinding()]
    param(
        [string]$Root = (Join-Path $env:ProgramData 'SWDist'),
        [switch]$PlanOnly
    )
    $paths = Get-SWDistPaths -Root $Root
    Set-SWDistLogFile -Path $paths.LogFile
    $agentVersion = [string]$MyInvocation.MyCommand.Module.Version
    $runStart = Get-Date
    $runResult = 'Success'

    $mutex = New-Object System.Threading.Mutex($false, 'Global\SWDist.Agent')
    $hasLock = $false
    try { $hasLock = $mutex.WaitOne(0) } catch [System.Threading.AbandonedMutexException] { $hasLock = $true }
    if (-not $hasLock) {
        Write-SWDistLog 'Ein anderer Agent-Lauf ist aktiv. Beende.' -Severity Warning
        $mutex.Dispose()
        return
    }

    $sharePath = $null
    $online = $false
    try {
        Write-SWDistLog "===== Agent $agentVersion startet (PlanOnly=$([bool]$PlanOnly)) ====="
        $settings = Read-SWDistJson -Path $paths.Settings
        if (-not $settings) { throw "Einstellungen $($paths.Settings) fehlen. Agent nicht eingerichtet?" }
        $sharePath = [string]$settings.sharePath
        $script:SWDistSigning = Get-SWDistProperty $settings 'signing'
        $sigMode = Get-SWDistSigningMode $script:SWDistSigning
        if ($sigMode -eq 'Off') { Write-SWDistLog 'Signaturprüfung ist aus (agent.json "signing"). Für den Produktivbetrieb Enforce einschalten.' -Severity Warning -Component Signing }
        else { Write-SWDistLog "Signaturprüfung: $sigMode" -Component Signing }

        $online = Connect-SWDistShare -SharePath $sharePath -CredentialFile $paths.Credential
        Write-SWDistLog "Share $sharePath erreichbar: $online"

        $config = Get-SWDistConfig -SharePath $sharePath -Online $online -CacheDir $paths.ConfigCache
        $framework = $config['framework']
        $maxAttempts = [int](Get-SWDistProperty $framework 'maxAttempts' 5)
        $retryHours  = @(ConvertTo-SWDistArray (Get-SWDistProperty $framework 'retryHours' @(2, 8, 24, 24)) | ForEach-Object { [int]$_ })
        $windows     = Get-SWDistProperty $framework 'maintenanceWindows' @()
        $maxPerHour  = [int](Get-SWDistProperty $framework 'selfServiceRequestsPerHour' 10)

        $facts = Get-SWDistFacts
        if (-not $facts.ClientId) { throw 'Keine ClientId in HKLM:\SOFTWARE\SWDist. Onboarding ausführen.' }
        $identity = Resolve-SWDistIdentity -Facts $facts -Clients $config['clients'] -Categories $config['categories'] -Rings $config['rings']
        Write-SWDistLog "Identität: Ring $($identity.Ring), Kategorien $($identity.Categories -join ', ') | $($identity.Reasons -join '; ')" -Component Targeting
        Write-SWDistJson -Path $paths.Identity -InputObject $identity

        $now = Get-Date
        $desired = @(Get-SWDistDesiredState -Assignments $config['assignments'] -Identity $identity -Rings $config['rings'] -Now $now)
        foreach ($d in $desired) { Write-SWDistLog "Soll: $($d.Id) $($d.Version) r$($d.Revision) $($d.Intent) ($($d.Reason))" -Component Targeting }

        $state = ConvertTo-SWDistHashtable (Read-SWDistJson -Path $paths.StateFile)
        if (-not $state) { $state = @{} }
        if (-not $state['packages']) { $state['packages'] = @{} }

        # Neustart erledigt? Dann Pending Reboot zurücksetzen.
        $pendingSince = ConvertTo-SWDistDate $state['pendingRebootSince']
        if ($pendingSince) {
            $boot = (Get-CimInstance Win32_OperatingSystem).LastBootUpTime
            if ($boot -gt $pendingSince) { $state['pendingRebootSince'] = $null; $state['rebootScheduledAt'] = $null }
        }

        # Paketinfos und Detection
        $infos = @{}
        $detection = @{}
        foreach ($d in $desired) {
            if ($d.Intent -eq 'Excluded') { continue }
            try {
                $info = Get-SWDistPackageInfo -Id $d.Id -Version $d.Version -Revision $d.Revision -SharePath $sharePath -Online $online -MetaCache $paths.MetaCache
                if (-not $info) { Write-SWDistLog "$($d.Id): package.json nicht gefunden" -Severity Error -Component Detection; continue }
                $infos[$d.Id] = $info
                $detection[$d.Id] = Get-SWDistDetectionResult -Info $info -Intent $d.Intent -Paths $paths
                Write-SWDistLog "Ist: $($d.Id) installiert=$($detection[$d.Id].Installed) Marker=$($detection[$d.Id].MarkerVersion)" -Component Detection
            } catch {
                Write-SWDistLog "$($d.Id): Detection fehlgeschlagen: $($_.Exception.Message)" -Severity Error -Component Detection
                $runResult = 'PartialFailure'
            }
        }

        $catalog = $null
        if ($online) {
            try {
                $read = Read-SWDistVerifiedJson -Path (Join-SWDistPath $sharePath 'Repository\Catalog\catalog.json') -RelativePath 'Repository/Catalog/catalog.json'
                if ($read) { $catalog = $read.Object }
            } catch {
                Write-SWDistLog "Katalog: $($_.Exception.Message). Verwende Cache." -Severity Error -Component Signing
            }
            if ($catalog) { Write-SWDistJson -Path (Join-Path $paths.ConfigCache 'catalog.json') -InputObject $catalog }
        }
        if (-not $catalog) { $catalog = Read-SWDistJson -Path (Join-Path $paths.ConfigCache 'catalog.json') }

        # Katalogsicht vorab schreiben, damit die Self-Service-App sofort aktuelle Daten hat.
        $view = Get-SWDistCatalogView -Desired $desired -Detection $detection -State $state -Catalog $catalog -Now $now
        Write-SWDistJson -Path $paths.CatalogView -InputObject $view

        $executedCount = 0
        $plannedOnce = $false
        $planOutput = New-Object System.Collections.Generic.List[object]
        for ($round = 1; $round -le 3; $round++) {
            $actions = New-Object System.Collections.Generic.List[object]
            if (-not $plannedOnce) {
                $plan = Get-SWDistActionPlan -Desired $desired -Detection $detection -State $state -Now (Get-Date) -MaintenanceWindows $windows -MaxAttempts $maxAttempts
                foreach ($s in $plan.Skipped) { Write-SWDistLog "Übersprungen: $($s.Id) - $($s.Reason)" -Component Plan }
                foreach ($a in $plan.Actions) { $actions.Add($a) }
                $plannedOnce = $true
            }

            # Self-Service-Aufträge
            if (-not $PlanOnly) {
                foreach ($q in (Get-SWDistQueueRequests -QueuePath $paths.Queue)) {
                    $check = Test-SWDistQueueRequest -Request $q.Request -User $q.User -Desired $desired -Detection $detection -State $state -Now (Get-Date) -MaxPerHour $maxPerHour
                    if (-not $state['selfService']) { $state['selfService'] = @() }
                    $state['selfService'] = @(@($state['selfService']) + @(@{ user = $q.User; at = (Get-Date).ToString('s') }) |
                        Where-Object { (ConvertTo-SWDistDate $_['at']) -gt (Get-Date).AddHours(-2) })
                    if ($check.Accepted) {
                        Write-SWDistLog "Self-Service angenommen: $($check.Action.Action) $($check.Action.Id) für $($q.User)" -Component Queue
                        if (-not ($actions | Where-Object { $_.Id -eq $check.Action.Id })) { $actions.Add($check.Action) }
                    } else {
                        Write-SWDistLog "Self-Service abgelehnt ($($check.Reason)): $($q.File) von $($q.User)" -Severity Warning -Component Queue
                    }
                }
            }

            $deps = @{}
            foreach ($id in $infos.Keys) { $deps[$id] = @(ConvertTo-SWDistArray (Get-SWDistProperty $infos[$id].Package 'dependencies')) }
            $installedIds = @($detection.Keys | Where-Object { $detection[$_].Installed })
            $sorted = @(Sort-SWDistActions -Actions $actions.ToArray() -Dependencies $deps -InstalledIds $installedIds)
            if ($sorted.Count -eq 0) { break }

            foreach ($a in $sorted) {
                $planOutput.Add($a)
                if ($PlanOnly) { continue }
                if ($a.Blocked) { Write-SWDistLog "$($a.Id) blockiert: $($a.Blocked)" -Severity Warning -Component Plan; continue }
                if (-not $online) { Write-SWDistLog "$($a.Id): Share offline, Aktion verschoben" -Severity Warning -Component Plan; continue }
                $info = $infos[$a.Id]
                if (-not $info -or -not $info.Dir) { Write-SWDistLog "$($a.Id): Paket nicht verfügbar" -Severity Error -Component Plan; continue }

                $r = Invoke-SWDistAction -Action $a -Info $info -Facts $facts -Paths $paths -SharePath $sharePath
                $executedCount++
                $key = Get-SWDistPackageKey -Version $info.Package.version -Revision ([int](Get-SWDistProperty $info.Package 'revision' 1))
                if ($a.Action -eq 'Uninstall' -and $a.Trigger -ne 'SelfService') {
                    $d = $desired | Where-Object { $_.Id -eq $a.Id } | Select-Object -First 1
                    $key = 'uninstall:'
                    if ($d.Version) { $key = 'uninstall:' + (Get-SWDistPackageKey -Version $d.Version -Revision $d.Revision) }
                }
                Update-SWDistPackageState -State $state -Id $a.Id -Key $key -Result $r.Result -ExitCode $r.ExitCode -ErrorText $r.Error `
                    -Now (Get-Date) -RetryHours $retryHours -Action $a.Action | Out-Null
                if ($r.Result -eq 'SuccessReboot') { $state['pendingRebootSince'] = (Get-Date).ToString('s') }
                if ($r.Result -in @('Failed', 'DetectionMismatch')) { $runResult = 'PartialFailure' }
                try { $detection[$a.Id] = Get-SWDistDetectionResult -Info $info -Intent ($desired | Where-Object { $_.Id -eq $a.Id } | Select-Object -First 1).Intent -Paths $paths } catch { Write-SWDistLog "Detection nach Aktion fehlgeschlagen: $($_.Exception.Message)" -Severity Warning -Component Detection }
            }
            if ($PlanOnly) { break }
            # Weitere Runde nur, wenn während des Laufs neue Self-Service-Aufträge eingegangen sind.
            if (-not (Get-ChildItem -LiteralPath $paths.Queue -Filter '*.json' -File -ErrorAction SilentlyContinue)) { break }
        }

        $view = Get-SWDistCatalogView -Desired $desired -Detection $detection -State $state -Catalog $catalog -Now (Get-Date)
        Write-SWDistJson -Path $paths.CatalogView -InputObject $view

        if ($PlanOnly) {
            Write-SWDistLog "PlanOnly: $($planOutput.Count) Aktion(en) geplant"
            return [pscustomobject]@{ Identity = $identity; Desired = $desired; Detection = $detection; Actions = $planOutput.ToArray() }
        }

        # Automatischer Neustart (framework.json "reboot", je Client übersteuerbar mit "automaticReboot").
        $rebootPolicy = Get-SWDistProperty $framework 'reboot'
        $decision = Get-SWDistRebootDecision -Policy $rebootPolicy -ClientOverride $identity.AutomaticReboot `
            -PendingSince $state['pendingRebootSince'] -ScheduledAt $state['rebootScheduledAt'] `
            -InMaintenanceWindow (Test-SWDistMaintenanceWindow -Windows $windows -Now (Get-Date))
        if ($state['pendingRebootSince']) { Write-SWDistLog "Neustart ausstehend: $($decision.Reason)" -Component Reboot }

        Write-SWDistJson -Path $paths.StateFile -InputObject $state
        if ($online) {
            Send-SWDistReport -SharePath $sharePath -Facts $facts -Identity $identity -Desired $desired -Detection $detection -State $state `
                -Paths $paths -RunStart $runStart -RunResult $runResult -PendingReboot ([bool]$state['pendingRebootSince']) -AgentVersion $agentVersion `
                -UploadLogs (($executedCount -gt 0) -or ($runResult -ne 'Success'))
            Write-SWDistJson -Path $paths.StateFile -InputObject $state
        }
        if ($decision.Reboot) {
            $msg = [string](Get-SWDistProperty $rebootPolicy 'message' '')
            $ok = if ($msg) { Invoke-SWDistReboot -DelaySeconds $decision.DelaySeconds -Message $msg } else { Invoke-SWDistReboot -DelaySeconds $decision.DelaySeconds }
            if ($ok) {
                $state['rebootScheduledAt'] = (Get-Date).ToString('s')
                Write-SWDistJson -Path $paths.StateFile -InputObject $state
                Write-SWDistLog "Neustart in $($decision.DelaySeconds) s geplant" -Severity Warning -Component Reboot
            } else {
                Write-SWDistLog 'Neustart konnte nicht geplant werden (shutdown.exe)' -Severity Error -Component Reboot
            }
        }
        Write-SWDistLog "===== Agent-Lauf beendet: $runResult ====="
    } catch {
        Write-SWDistLog "Agent-Lauf abgebrochen: $($_.Exception.Message)" -Severity Error
        throw
    } finally {
        if ($online -and $sharePath) { Disconnect-SWDistShare -SharePath $sharePath }
        $mutex.ReleaseMutex()
        $mutex.Dispose()
    }
}
