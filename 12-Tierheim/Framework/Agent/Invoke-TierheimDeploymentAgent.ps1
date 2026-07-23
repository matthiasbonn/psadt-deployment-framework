[CmdletBinding()]
param
(
    [Parameter(Mandatory = $false)]
    [string]$ShareRoot,

    [Parameter(Mandatory = $false)]
    [string]$ClientConfigPath = "$env:ProgramData\TierheimDeployment\client.json",

    [Parameter(Mandatory = $false)]
    [switch]$WhatIfOnly
)

Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Stop'

function New-Directory
{
    param([Parameter(Mandatory = $true)][string]$Path)

    if (-not (Test-Path -LiteralPath $Path -PathType Container))
    {
        New-Item -ItemType Directory -Path $Path -Force | Out-Null
    }
}

function Read-JsonFile
{
    param([Parameter(Mandatory = $true)][string]$Path)

    if (-not (Test-Path -LiteralPath $Path -PathType Leaf))
    {
        throw "JSON file not found: $Path"
    }

    Get-Content -LiteralPath $Path -Raw | ConvertFrom-Json
}

function Write-JsonFile
{
    param(
        [Parameter(Mandatory = $true)]$InputObject,
        [Parameter(Mandatory = $true)][string]$Path
    )

    New-Directory -Path (Split-Path -Parent $Path)
    $InputObject | ConvertTo-Json -Depth 20 | Set-Content -LiteralPath $Path -Encoding UTF8
}

function Write-AgentLog
{
    param(
        [Parameter(Mandatory = $true)][string]$Message,
        [ValidateSet('INFO', 'WARN', 'ERROR')]
        [string]$Level = 'INFO'
    )

    $timestamp = Get-Date -Format 'yyyy-MM-dd HH:mm:ss'
    $line = "[$timestamp][$Level] $Message"
    Write-Host $line
    Add-Content -LiteralPath $script:LogPath -Value $line -Encoding UTF8
}

function Get-PropertyValue
{
    param(
        [Parameter(Mandatory = $true)]$Object,
        [Parameter(Mandatory = $true)][string]$Name,
        $Default = $null
    )

    if ($null -ne $Object -and $Object.PSObject.Properties.Name -contains $Name)
    {
        return $Object.$Name
    }

    return $Default
}

function ConvertTo-StringArray
{
    param($Value)

    if ($null -eq $Value)
    {
        return @()
    }

    @($Value) | ForEach-Object { [string]$_ }
}

function Get-EffectivePackageValue
{
    param(
        [Parameter(Mandatory = $true)]$Catalog,
        [Parameter(Mandatory = $true)]$Package,
        [Parameter(Mandatory = $true)][string]$Name,
        $Default = $null
    )

    $packageValue = Get-PropertyValue -Object $Package -Name $Name -Default $null
    if ($null -ne $packageValue)
    {
        return $packageValue
    }

    $defaultValue = Get-PropertyValue -Object $Catalog.defaults -Name $Name -Default $null
    if ($null -ne $defaultValue)
    {
        return $defaultValue
    }

    return $Default
}

function Get-SystemFeatures
{
    $features = New-Object System.Collections.Generic.List[string]
    $features.Add('windows')

    if ([Environment]::Is64BitOperatingSystem)
    {
        $features.Add('x64')
    }
    else
    {
        $features.Add('x86')
    }

    $caption = (Get-CimInstance -ClassName Win32_OperatingSystem).Caption
    if ($caption -match 'Windows 11')
    {
        $features.Add('windows11')
    }
    elseif ($caption -match 'Windows 10')
    {
        $features.Add('windows10')
    }

    $features | Select-Object -Unique
}

function Get-ClientInventory
{
    $os = Get-CimInstance -ClassName Win32_OperatingSystem
    $computer = Get-CimInstance -ClassName Win32_ComputerSystem
    $systemDrive = Get-CimInstance -ClassName Win32_LogicalDisk -Filter "DeviceID='$env:SystemDrive'"

    [ordered]@{
        computerName = $env:COMPUTERNAME
        manufacturer = $computer.Manufacturer
        model = $computer.Model
        osCaption = $os.Caption
        osVersion = $os.Version
        osBuild = $os.BuildNumber
        architecture = if ([Environment]::Is64BitOperatingSystem) { 'x64' } else { 'x86' }
        lastBoot = $os.LastBootUpTime
        systemDriveFreeMb = [math]::Round($systemDrive.FreeSpace / 1MB)
        systemDriveSizeMb = [math]::Round($systemDrive.Size / 1MB)
        userName = $computer.UserName
    }
}

function Test-PendingReboot
{
    $paths = @(
        'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending',
        'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired',
        'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager'
    )

    if (Test-Path -LiteralPath $paths[0]) { return $true }
    if (Test-Path -LiteralPath $paths[1]) { return $true }

    try
    {
        $sessionManager = Get-ItemProperty -LiteralPath $paths[2] -ErrorAction Stop
        if ($sessionManager.PSObject.Properties.Name -contains 'PendingFileRenameOperations')
        {
            return $true
        }
    }
    catch
    {
        return $false
    }

    return $false
}

function Get-IdleTimeSeconds
{
    $source = @'
using System;
using System.Runtime.InteropServices;

public static class IdleTimeHelper
{
    [StructLayout(LayoutKind.Sequential)]
    public struct LASTINPUTINFO
    {
        public uint cbSize;
        public uint dwTime;
    }

    [DllImport("user32.dll")]
    public static extern bool GetLastInputInfo(ref LASTINPUTINFO plii);

    public static uint GetIdleMilliseconds()
    {
        LASTINPUTINFO lastInput = new LASTINPUTINFO();
        lastInput.cbSize = (uint)System.Runtime.InteropServices.Marshal.SizeOf(lastInput);
        GetLastInputInfo(ref lastInput);
        return ((uint)Environment.TickCount - lastInput.dwTime);
    }
}
'@

    if (-not ('IdleTimeHelper' -as [type]))
    {
        Add-Type -TypeDefinition $source
    }

    [int]([IdleTimeHelper]::GetIdleMilliseconds() / 1000)
}

function Test-Preflight
{
    param(
        [Parameter(Mandatory = $true)]$Package,
        [Parameter(Mandatory = $true)]$Catalog,
        [Parameter(Mandatory = $true)]$Client,
        [Parameter(Mandatory = $true)]$Inventory
    )

    $preflight = Get-EffectivePackageValue -Catalog $Catalog -Package $Package -Name 'preflight' -Default ([pscustomobject]@{})
    $reasons = New-Object System.Collections.Generic.List[string]

    $minimumDiskSpaceMb = [int](Get-PropertyValue -Object $preflight -Name 'minimumDiskSpaceMb' -Default 0)
    if ($minimumDiskSpaceMb -gt 0 -and [int]$Inventory.systemDriveFreeMb -lt $minimumDiskSpaceMb)
    {
        $reasons.Add("free disk below ${minimumDiskSpaceMb}MB")
    }

    $requireNoPendingReboot = [bool](Get-PropertyValue -Object $preflight -Name 'requireNoPendingReboot' -Default $false)
    if ($requireNoPendingReboot -and (Test-PendingReboot))
    {
        $reasons.Add('pending reboot')
    }

    $requireIdleSeconds = [int](Get-PropertyValue -Object $preflight -Name 'requireIdleSeconds' -Default 0)
    $idleSeconds = 0
    if ($requireIdleSeconds -gt 0)
    {
        try
        {
            $idleSeconds = Get-IdleTimeSeconds
            if ($idleSeconds -lt $requireIdleSeconds)
            {
                $reasons.Add("idle time below ${requireIdleSeconds}s")
            }
        }
        catch
        {
            $reasons.Add('idle time unavailable')
        }
    }

    $requireACPower = [bool](Get-PropertyValue -Object $preflight -Name 'requireACPower' -Default $false)
    if ($requireACPower)
    {
        $battery = @(Get-CimInstance -ClassName Win32_Battery -ErrorAction SilentlyContinue)
        if ($battery.Count -gt 0 -and @($battery | Where-Object { $_.BatteryStatus -eq 2 }).Count -eq 0)
        {
            $reasons.Add('not on AC power')
        }
    }

    [ordered]@{
        passed = ($reasons.Count -eq 0)
        reasons = @($reasons)
        idleSeconds = $idleSeconds
        pendingReboot = Test-PendingReboot
    }
}

function Test-AnyMatch
{
    param(
        [string[]]$Required,
        [string[]]$Actual
    )

    if (-not $Required -or $Required.Count -eq 0 -or $Required -contains 'all')
    {
        return $true
    }

    foreach ($item in $Required)
    {
        if ($Actual -contains $item)
        {
            return $true
        }
    }

    return $false
}

function Test-AllMatch
{
    param(
        [string[]]$Required,
        [string[]]$Actual
    )

    if (-not $Required -or $Required.Count -eq 0)
    {
        return $true
    }

    foreach ($item in $Required)
    {
        if ($Actual -notcontains $item)
        {
            return $false
        }
    }

    return $true
}

function Test-MaintenanceWindow
{
    param($Windows)

    if ($null -eq $Windows -or @($Windows).Count -eq 0)
    {
        return $true
    }

    $now = Get-Date
    $nowMinutes = ($now.Hour * 60) + $now.Minute

    foreach ($window in @($Windows))
    {
        $days = ConvertTo-StringArray -Value (Get-PropertyValue -Object $window -Name 'days' -Default @())
        if ($days.Count -gt 0 -and $days -notcontains $now.DayOfWeek.ToString())
        {
            continue
        }

        $start = [TimeSpan]::Parse((Get-PropertyValue -Object $window -Name 'start' -Default '00:00'))
        $end = [TimeSpan]::Parse((Get-PropertyValue -Object $window -Name 'end' -Default '23:59'))
        $startMinutes = [int]$start.TotalMinutes
        $endMinutes = [int]$end.TotalMinutes

        if ($startMinutes -le $endMinutes)
        {
            if ($nowMinutes -ge $startMinutes -and $nowMinutes -le $endMinutes)
            {
                return $true
            }
        }
        else
        {
            if ($nowMinutes -ge $startMinutes -or $nowMinutes -le $endMinutes)
            {
                return $true
            }
        }
    }

    return $false
}

function Invoke-DetectionScript
{
    param(
        [Parameter(Mandatory = $true)][string]$PackagePath,
        [Parameter(Mandatory = $true)][string]$DetectionScript
    )

    $scriptPath = Join-Path -Path $PackagePath -ChildPath $DetectionScript
    if (-not (Test-Path -LiteralPath $scriptPath -PathType Leaf))
    {
        Write-AgentLog -Level 'WARN' -Message "Detection script missing: $scriptPath"
        return $false
    }

    $process = Start-Process -FilePath 'powershell.exe' -ArgumentList @(
        '-NoProfile',
        '-ExecutionPolicy',
        'Bypass',
        '-File',
        $scriptPath
    ) -Wait -PassThru -WindowStyle Hidden

    return ($process.ExitCode -eq 0)
}

function Copy-PackageToCache
{
    param(
        [Parameter(Mandatory = $true)][string]$SourcePath,
        [Parameter(Mandatory = $true)][string]$TargetPath
    )

    New-Directory -Path $TargetPath
    Get-ChildItem -LiteralPath $SourcePath -Force | Copy-Item -Destination $TargetPath -Recurse -Force
}

function Copy-BootstrapScaffold
{
    param(
        [Parameter(Mandatory = $true)][string]$ShareRoot,
        [Parameter(Mandatory = $true)][string]$PackagePath,
        [Parameter(Mandatory = $true)][string]$BootstrapPath,
        [Parameter(Mandatory = $false)][string]$RepositoryRoot = ''
    )

    $scaffoldPath = Resolve-BootstrapScaffoldPath -ShareRoot $ShareRoot -BootstrapPath $BootstrapPath -RepositoryRoot $RepositoryRoot
    if (-not (Test-Path -LiteralPath $scaffoldPath -PathType Container))
    {
        throw "Bootstrap scaffold not found: $scaffoldPath"
    }

    foreach ($item in Get-ChildItem -LiteralPath $scaffoldPath -Force)
    {
        $targetPath = Join-Path -Path $PackagePath -ChildPath $item.Name
        if (Test-Path -LiteralPath $targetPath)
        {
            continue
        }

        Copy-Item -LiteralPath $item.FullName -Destination $targetPath -Recurse -Force
    }
}

function Resolve-BootstrapScaffoldPath
{
    param(
        [Parameter(Mandatory = $true)][string]$ShareRoot,
        [Parameter(Mandatory = $true)][string]$BootstrapPath,
        [Parameter(Mandatory = $false)][string]$RepositoryRoot = ''
    )

    if ([System.IO.Path]::IsPathRooted($BootstrapPath))
    {
        return $BootstrapPath
    }

    $candidates = New-Object System.Collections.Generic.List[string]
    $candidates.Add((Join-Path -Path $ShareRoot -ChildPath $BootstrapPath))

    if (-not [string]::IsNullOrWhiteSpace($RepositoryRoot))
    {
        $candidates.Add((Join-Path -Path $RepositoryRoot -ChildPath $BootstrapPath))
    }

    $parentOfShareRoot = Split-Path -Parent $ShareRoot
    if (-not [string]::IsNullOrWhiteSpace($parentOfShareRoot))
    {
        $candidates.Add((Join-Path -Path $parentOfShareRoot -ChildPath $BootstrapPath))
    }

    foreach ($candidate in $candidates)
    {
        if (Test-Path -LiteralPath $candidate -PathType Container)
        {
            return (Resolve-Path -LiteralPath $candidate).Path
        }
    }

    return $candidates[0]
}

function Test-PackageManifest
{
    param(
        [Parameter(Mandatory = $true)][string]$PackagePath,
        [Parameter(Mandatory = $true)][string]$ManifestFile
    )

    $manifestPath = Join-Path -Path $PackagePath -ChildPath $ManifestFile
    if (-not (Test-Path -LiteralPath $manifestPath -PathType Leaf))
    {
        Write-AgentLog -Level 'WARN' -Message "Hash manifest missing: $manifestPath"
        return $false
    }

    $manifest = Read-JsonFile -Path $manifestPath
    foreach ($file in @($manifest.files))
    {
        $relativePath = [string]$file.path
        $filePath = Join-Path -Path $PackagePath -ChildPath $relativePath
        if (-not (Test-Path -LiteralPath $filePath -PathType Leaf))
        {
            Write-AgentLog -Level 'ERROR' -Message "Manifest file missing: $relativePath"
            return $false
        }

        $actualHash = (Get-FileHash -LiteralPath $filePath -Algorithm SHA256).Hash.ToLowerInvariant()
        $expectedHash = ([string]$file.sha256).ToLowerInvariant()
        if ($actualHash -ne $expectedHash)
        {
            Write-AgentLog -Level 'ERROR' -Message "Hash mismatch: $relativePath"
            return $false
        }

        if ($file.PSObject.Properties.Name -contains 'length')
        {
            $actualLength = (Get-Item -LiteralPath $filePath).Length
            if ([int64]$file.length -ne $actualLength)
            {
                Write-AgentLog -Level 'ERROR' -Message "Length mismatch: $relativePath"
                return $false
            }
        }
    }

    return $true
}

function Invoke-PsadtPackage
{
    param(
        [Parameter(Mandatory = $true)][string]$PackagePath,
        [Parameter(Mandatory = $true)][string]$EntryPoint,
        [Parameter(Mandatory = $true)][string]$Arguments
    )

    $entryPath = Join-Path -Path $PackagePath -ChildPath $EntryPoint
    if (-not (Test-Path -LiteralPath $entryPath -PathType Leaf))
    {
        throw "PSADT entry point not found: $entryPath"
    }

    $process = Start-Process -FilePath $entryPath -ArgumentList $Arguments -WorkingDirectory $PackagePath -Wait -PassThru
    return $process.ExitCode
}

function Resolve-PackageVersion
{
    param(
        [Parameter(Mandatory = $true)]$Package,
        [Parameter(Mandatory = $true)][string]$Ring
    )

    Get-PropertyValue -Object $Package.rings -Name $Ring -Default $null
}

function Get-CatalogPackage
{
    param(
        [Parameter(Mandatory = $true)]$Catalog,
        [Parameter(Mandatory = $true)][string]$PackageId
    )

    @($Catalog.packages) | Where-Object { [string]$_.id -eq $PackageId } | Select-Object -First 1
}

function Test-DependencyDetected
{
    param(
        [Parameter(Mandatory = $true)]$Catalog,
        [Parameter(Mandatory = $true)][string]$ShareRoot,
        [Parameter(Mandatory = $true)][string]$Ring,
        [Parameter(Mandatory = $true)][string]$DependencyId
    )

    $dependency = Get-CatalogPackage -Catalog $Catalog -PackageId $DependencyId
    if ($null -eq $dependency)
    {
        Write-AgentLog -Level 'ERROR' -Message "Dependency not found in catalog: $DependencyId"
        return $false
    }

    $dependencyVersion = Resolve-PackageVersion -Package $dependency -Ring $Ring
    if ([string]::IsNullOrWhiteSpace($dependencyVersion))
    {
        Write-AgentLog -Level 'ERROR' -Message "Dependency $DependencyId has no version for ring $Ring."
        return $false
    }

    $dependencyFolder = Get-PropertyValue -Object $dependency -Name 'folder' -Default $DependencyId
    $dependencyPath = Join-Path -Path $ShareRoot -ChildPath (Join-Path -Path $dependencyFolder -ChildPath $dependencyVersion)
    $dependencyDetection = Get-EffectivePackageValue -Catalog $Catalog -Package $dependency -Name 'detectionScript' -Default 'detection.ps1'

    if (-not (Test-Path -LiteralPath $dependencyPath -PathType Container))
    {
        Write-AgentLog -Level 'ERROR' -Message "Dependency path missing: $dependencyPath"
        return $false
    }

    Invoke-DetectionScript -PackagePath $dependencyPath -DetectionScript $dependencyDetection
}

function Invoke-Supersedence
{
    param(
        [Parameter(Mandatory = $true)]$Catalog,
        [Parameter(Mandatory = $true)]$Package,
        [Parameter(Mandatory = $true)][string]$ShareRoot,
        [Parameter(Mandatory = $true)][string]$LocalRoot,
        [Parameter(Mandatory = $true)][string]$Ring,
        [Parameter(Mandatory = $true)][bool]$WhatIfOnly
    )

    $supersedes = @(Get-PropertyValue -Object $Package -Name 'supersedes' -Default @())
    foreach ($item in $supersedes)
    {
        $oldId = [string](Get-PropertyValue -Object $item -Name 'id' -Default '')
        if ([string]::IsNullOrWhiteSpace($oldId))
        {
            continue
        }

        $oldPackage = Get-CatalogPackage -Catalog $Catalog -PackageId $oldId
        if ($null -eq $oldPackage)
        {
            Write-AgentLog -Level 'WARN' -Message "Superseded package not found in catalog: $oldId"
            continue
        }

        $oldVersion = [string](Get-PropertyValue -Object $item -Name 'version' -Default (Resolve-PackageVersion -Package $oldPackage -Ring $Ring))
        $oldFolder = Get-PropertyValue -Object $oldPackage -Name 'folder' -Default $oldId
        $oldPath = Join-Path -Path $ShareRoot -ChildPath (Join-Path -Path $oldFolder -ChildPath $oldVersion)
        if (-not (Test-Path -LiteralPath $oldPath -PathType Container))
        {
            Write-AgentLog -Level 'WARN' -Message "Superseded package path missing: $oldPath"
            continue
        }

        $oldDetection = Get-EffectivePackageValue -Catalog $Catalog -Package $oldPackage -Name 'detectionScript' -Default 'detection.ps1'
        if (-not (Invoke-DetectionScript -PackagePath $oldPath -DetectionScript $oldDetection))
        {
            continue
        }

        $uninstallArguments = [string](Get-PropertyValue -Object $item -Name 'uninstallArguments' -Default '-DeploymentType Uninstall -DeployMode Silent -SuppressRebootPassThru')
        $entryPoint = Get-EffectivePackageValue -Catalog $Catalog -Package $oldPackage -Name 'entryPoint' -Default 'Invoke-AppDeployToolkit.exe'
        $oldRunPath = $oldPath
        $oldUsesBootstrap = [bool](Get-EffectivePackageValue -Catalog $Catalog -Package $oldPackage -Name 'useBootstrap' -Default $false)
        $repositoryRoot = Get-EffectivePackageValue -Catalog $Catalog -Package $oldPackage -Name 'repositoryRoot' -Default (Split-Path -Parent $ShareRoot)
        if ($oldUsesBootstrap)
        {
            $oldRunPath = Join-Path -Path (Join-Path $LocalRoot 'Cache') -ChildPath (Join-Path -Path '_superseded' -ChildPath (Join-Path -Path $oldId -ChildPath $oldVersion))
            Copy-PackageToCache -SourcePath $oldPath -TargetPath $oldRunPath
            Copy-BootstrapScaffold -ShareRoot $ShareRoot -PackagePath $oldRunPath -BootstrapPath (Get-EffectivePackageValue -Catalog $Catalog -Package $oldPackage -Name 'bootstrapPath' -Default 'Framework\Bootstrap\PackageScaffold') -RepositoryRoot $repositoryRoot
        }

        Write-AgentLog -Message "Uninstalling superseded package $oldId $oldVersion."
        if (-not $WhatIfOnly)
        {
            [void](Invoke-PsadtPackage -PackagePath $oldRunPath -EntryPoint $entryPoint -Arguments $uninstallArguments)
        }
    }
}

function Register-PendingReboot
{
    param(
        [Parameter(Mandatory = $true)][string]$LocalRoot,
        [Parameter(Mandatory = $true)][string]$PackageId,
        [Parameter(Mandatory = $true)][string]$Version,
        [Parameter(Mandatory = $true)][int]$ExitCode
    )

    $rebootState = [ordered]@{
        pendingReboot = $true
        packageId = $PackageId
        version = $Version
        exitCode = $ExitCode
        createdAt = (Get-Date).ToString('o')
    }

    Write-JsonFile -InputObject $rebootState -Path (Join-Path -Path (Join-Path $LocalRoot 'State') -ChildPath 'pending-reboot.json')
}

function Invoke-ManagedReboot
{
    param(
        [Parameter(Mandatory = $true)]$Client,
        [Parameter(Mandatory = $true)][bool]$InsideMaintenanceWindow
    )

    $rebootPolicy = Get-PropertyValue -Object $Client -Name 'rebootPolicy' -Default ([pscustomobject]@{})
    $allowReboot = [bool](Get-PropertyValue -Object $rebootPolicy -Name 'allowAutomaticReboot' -Default $false)
    $onlyInWindow = [bool](Get-PropertyValue -Object $rebootPolicy -Name 'onlyInMaintenanceWindow' -Default $true)
    $delaySeconds = [int](Get-PropertyValue -Object $rebootPolicy -Name 'delaySeconds' -Default 300)

    if (-not $allowReboot)
    {
        Write-AgentLog -Message 'Automatic reboot is disabled by client policy.'
        return
    }

    if ($onlyInWindow -and -not $InsideMaintenanceWindow)
    {
        Write-AgentLog -Message 'Automatic reboot deferred: outside maintenance window.'
        return
    }

    Write-AgentLog -Level 'WARN' -Message "Restarting computer in $delaySeconds seconds due to package reboot request."
    shutdown.exe /r /t $delaySeconds /c "Tierheim deployment requires a reboot."
}

function Get-PackageRetryKey
{
    param(
        [Parameter(Mandatory = $true)][string]$PackageId,
        [Parameter(Mandatory = $true)][string]$Version
    )

    "$PackageId@$Version"
}

function Get-RetryRecord
{
    param(
        [Parameter(Mandatory = $true)]$RetryState,
        [Parameter(Mandatory = $true)][string]$Key
    )

    if ($RetryState.packages.PSObject.Properties.Name -contains $Key)
    {
        return $RetryState.packages.$Key
    }

    return [ordered]@{
        attempts = 0
        lastFailure = $null
        cooldownUntil = $null
        lastExitCode = $null
    }
}

function Set-RetryRecord
{
    param(
        [Parameter(Mandatory = $true)]$RetryState,
        [Parameter(Mandatory = $true)][string]$Key,
        [Parameter(Mandatory = $true)]$Record
    )

    if ($RetryState.packages.PSObject.Properties.Name -contains $Key)
    {
        $RetryState.packages.$Key = $Record
    }
    else
    {
        $RetryState.packages | Add-Member -MemberType NoteProperty -Name $Key -Value $Record
    }
}

function Merge-ClientConfig
{
    param(
        [Parameter(Mandatory = $true)]$BaseConfig,
        [Parameter(Mandatory = $true)]$OverlayConfig
    )

    foreach ($property in $OverlayConfig.PSObject.Properties)
    {
        if ($property.Name -in @('clientId', 'shareRoot', 'localRoot'))
        {
            continue
        }

        if ($BaseConfig.PSObject.Properties.Name -contains $property.Name)
        {
            $BaseConfig.($property.Name) = $property.Value
        }
        else
        {
            $BaseConfig | Add-Member -MemberType NoteProperty -Name $property.Name -Value $property.Value
        }
    }

    $BaseConfig
}

$client = Read-JsonFile -Path $ClientConfigPath

if ([string]::IsNullOrWhiteSpace($ShareRoot))
{
    $ShareRoot = Get-PropertyValue -Object $client -Name 'shareRoot' -Default $null
}

if ([string]::IsNullOrWhiteSpace($ShareRoot))
{
    throw 'ShareRoot is missing. Set it in client.json or pass -ShareRoot.'
}

$localRoot = Get-PropertyValue -Object $client -Name 'localRoot' -Default "$env:ProgramData\TierheimDeployment"
$clientId = Get-PropertyValue -Object $client -Name 'clientId' -Default $env:COMPUTERNAME
$ring = Get-PropertyValue -Object $client -Name 'ring' -Default 'pilot'
$writeShareState = [bool](Get-PropertyValue -Object $client -Name 'writeShareState' -Default $false)

New-Directory -Path $localRoot
New-Directory -Path (Join-Path $localRoot 'Logs')
New-Directory -Path (Join-Path $localRoot 'Cache')
New-Directory -Path (Join-Path $localRoot 'State')

$script:LogPath = Join-Path -Path (Join-Path $localRoot 'Logs') -ChildPath 'agent.log'
$lockPath = Join-Path -Path $localRoot -ChildPath 'agent.lock'
$retryStatePath = Join-Path -Path (Join-Path $localRoot 'State') -ChildPath 'retry-state.json'

if (Test-Path -LiteralPath $lockPath -PathType Leaf)
{
    $lockAge = (Get-Date) - (Get-Item -LiteralPath $lockPath).LastWriteTime
    if ($lockAge.TotalHours -lt 4)
    {
        Write-AgentLog -Level 'WARN' -Message 'Another agent run appears to be active. Exiting.'
        exit 2
    }
}

try
{
    Set-Content -LiteralPath $lockPath -Value (Get-Date).ToString('o') -Encoding UTF8

    Write-AgentLog -Message "Starting Tierheim deployment agent for $clientId in ring $ring."
    $catalogPath = Join-Path -Path $ShareRoot -ChildPath 'Framework\Config\catalog.json'
    $catalog = Read-JsonFile -Path $catalogPath
    $centralClientConfigPath = Join-Path -Path $ShareRoot -ChildPath (Join-Path -Path 'Framework\Clients' -ChildPath "$clientId.json")
    if (Test-Path -LiteralPath $centralClientConfigPath -PathType Leaf)
    {
        Write-AgentLog -Message "Loading central client config: $centralClientConfigPath"
        $client = Merge-ClientConfig -BaseConfig $client -OverlayConfig (Read-JsonFile -Path $centralClientConfigPath)
        $ring = Get-PropertyValue -Object $client -Name 'ring' -Default $ring
        $writeShareState = [bool](Get-PropertyValue -Object $client -Name 'writeShareState' -Default $writeShareState)
    }

    if (Test-Path -LiteralPath $retryStatePath -PathType Leaf)
    {
        $retryState = Read-JsonFile -Path $retryStatePath
    }
    else
    {
        $retryState = [pscustomobject]@{ packages = [pscustomobject]@{} }
    }

    $systemFeatures = @(Get-SystemFeatures)
    $inventory = Get-ClientInventory
    $clientFeatures = ConvertTo-StringArray -Value (Get-PropertyValue -Object $client -Name 'features' -Default @())
    $features = @($systemFeatures + $clientFeatures) | Select-Object -Unique
    $groups = ConvertTo-StringArray -Value (Get-PropertyValue -Object $client -Name 'deploymentGroups' -Default @())
    $blockedPackages = ConvertTo-StringArray -Value (Get-PropertyValue -Object $client -Name 'blockedPackages' -Default @())
    $packagePins = Get-PropertyValue -Object $client -Name 'packagePins' -Default ([pscustomobject]@{})
    $maintenanceWindows = Get-PropertyValue -Object $client -Name 'maintenanceWindows' -Default @()
    $insideMaintenanceWindow = Test-MaintenanceWindow -Windows $maintenanceWindows

    $defaultRetryPolicy = Get-PropertyValue -Object $catalog -Name 'retryPolicy' -Default ([pscustomobject]@{})
    $maxAttempts = [int](Get-PropertyValue -Object $defaultRetryPolicy -Name 'maxAttempts' -Default 3)
    $cooldownMinutes = [int](Get-PropertyValue -Object $defaultRetryPolicy -Name 'cooldownMinutes' -Default 240)

    $state = [ordered]@{
        clientId = $clientId
        ring = $ring
        groups = $groups
        features = $features
        inventory = $inventory
        pendingReboot = Test-PendingReboot
        insideMaintenanceWindow = $insideMaintenanceWindow
        lastRun = (Get-Date).ToString('o')
        packages = @()
    }

    foreach ($package in @($catalog.packages))
    {
        $packageId = [string]$package.id
        $enabled = [bool](Get-EffectivePackageValue -Catalog $catalog -Package $package -Name 'enabled' -Default $true)
        if (-not $enabled)
        {
            Write-AgentLog -Message "Skipping disabled package $packageId."
            continue
        }

        if ($blockedPackages -contains $packageId)
        {
            Write-AgentLog -Message "Skipping ${packageId}: blocked by client config."
            $state.packages += [ordered]@{
                id = $packageId
                version = $null
                status = 'blocked-client'
                exitCode = $null
            }
            continue
        }

        $targetVersion = Get-PropertyValue -Object $package.rings -Name $ring -Default $null
        if ($packagePins.PSObject.Properties.Name -contains $packageId)
        {
            $targetVersion = [string]$packagePins.$packageId
            Write-AgentLog -Message "$packageId is pinned to version $targetVersion by client config."
        }

        if ([string]::IsNullOrWhiteSpace($targetVersion))
        {
            Write-AgentLog -Message "Skipping ${packageId}: no version assigned for ring $ring."
            continue
        }

        $blockedVersions = ConvertTo-StringArray -Value (Get-PropertyValue -Object $package -Name 'blockedVersions' -Default @())
        if ($blockedVersions -contains $targetVersion)
        {
            $rollbackVersion = [string](Get-PropertyValue -Object $package -Name 'rollbackVersion' -Default '')
            if (-not [string]::IsNullOrWhiteSpace($rollbackVersion))
            {
                Write-AgentLog -Level 'WARN' -Message "$packageId $targetVersion is blocked; using rollback version $rollbackVersion."
                $targetVersion = $rollbackVersion
            }
            else
            {
                Write-AgentLog -Level 'WARN' -Message "Skipping $packageId ${targetVersion}: version is blocked in catalog."
                $state.packages += [ordered]@{
                    id = $packageId
                    version = $targetVersion
                    status = 'blocked-catalog'
                    exitCode = $null
                }
                continue
            }
        }

        $targetGroups = ConvertTo-StringArray -Value (Get-PropertyValue -Object $package.targets -Name 'groups' -Default @())
        $targetFeatures = ConvertTo-StringArray -Value (Get-PropertyValue -Object $package.targets -Name 'features' -Default @())

        if (-not (Test-AnyMatch -Required $targetGroups -Actual $groups))
        {
            Write-AgentLog -Message "Skipping ${packageId}: group target does not match."
            continue
        }

        if (-not (Test-AllMatch -Required $targetFeatures -Actual $features))
        {
            Write-AgentLog -Message "Skipping ${packageId}: feature target does not match."
            continue
        }

        $dependencies = ConvertTo-StringArray -Value (Get-PropertyValue -Object $package -Name 'dependsOn' -Default @())
        $missingDependencies = @()
        foreach ($dependencyId in $dependencies)
        {
            if (-not (Test-DependencyDetected -Catalog $catalog -ShareRoot $ShareRoot -Ring $ring -DependencyId $dependencyId))
            {
                $missingDependencies += $dependencyId
            }
        }

        if ($missingDependencies.Count -gt 0)
        {
            Write-AgentLog -Level 'WARN' -Message "Skipping ${packageId}: missing dependencies $($missingDependencies -join ', ')."
            $state.packages += [ordered]@{
                id = $packageId
                version = $targetVersion
                status = 'deferred-dependencies'
                exitCode = $null
                missingDependencies = $missingDependencies
            }
            continue
        }

        $folder = Get-PropertyValue -Object $package -Name 'folder' -Default $packageId
        $sourcePath = Join-Path -Path $ShareRoot -ChildPath (Join-Path -Path $folder -ChildPath $targetVersion)
        if (-not (Test-Path -LiteralPath $sourcePath -PathType Container))
        {
            Write-AgentLog -Level 'ERROR' -Message "Package path not found: $sourcePath"
            $state.packages += [ordered]@{
                id = $packageId
                version = $targetVersion
                status = 'missing-source'
                exitCode = $null
            }
            continue
        }

        $detectionScript = Get-EffectivePackageValue -Catalog $catalog -Package $package -Name 'detectionScript' -Default 'detection.ps1'
        $entryPoint = Get-EffectivePackageValue -Catalog $catalog -Package $package -Name 'entryPoint' -Default 'Invoke-AppDeployToolkit.exe'
        $installArguments = Get-EffectivePackageValue -Catalog $catalog -Package $package -Name 'installArguments' -Default '-DeploymentType Install -DeployMode Silent -SuppressRebootPassThru'
        $copyToLocalCache = [bool](Get-EffectivePackageValue -Catalog $catalog -Package $package -Name 'copyToLocalCache' -Default $true)
        $requireHashManifest = [bool](Get-EffectivePackageValue -Catalog $catalog -Package $package -Name 'requireHashManifest' -Default $true)
        $manifestFile = Get-EffectivePackageValue -Catalog $catalog -Package $package -Name 'manifestFile' -Default 'package-manifest.json'
        $useBootstrap = [bool](Get-EffectivePackageValue -Catalog $catalog -Package $package -Name 'useBootstrap' -Default $false)
        $bootstrapPath = Get-EffectivePackageValue -Catalog $catalog -Package $package -Name 'bootstrapPath' -Default 'Framework\Bootstrap\PackageScaffold'
        $repositoryRoot = Get-EffectivePackageValue -Catalog $catalog -Package $package -Name 'repositoryRoot' -Default (Split-Path -Parent $ShareRoot)

        if ($useBootstrap -and -not $copyToLocalCache)
        {
            Write-AgentLog -Level 'ERROR' -Message "Skipping ${packageId}: bootstrap requires copyToLocalCache."
            $state.packages += [ordered]@{
                id = $packageId
                version = $targetVersion
                status = 'failed-bootstrap-config'
                exitCode = $null
            }
            continue
        }

        if ($requireHashManifest -and -not (Test-PackageManifest -PackagePath $sourcePath -ManifestFile $manifestFile))
        {
            $state.packages += [ordered]@{
                id = $packageId
                version = $targetVersion
                status = 'failed-source-integrity'
                exitCode = $null
            }
            continue
        }

        $runPath = $sourcePath
        if ($copyToLocalCache)
        {
            $runPath = Join-Path -Path (Join-Path $localRoot 'Cache') -ChildPath (Join-Path -Path $packageId -ChildPath $targetVersion)
        }

        $detected = $false
        if (Test-Path -LiteralPath $runPath -PathType Container)
        {
            $detected = Invoke-DetectionScript -PackagePath $runPath -DetectionScript $detectionScript
        }
        else
        {
            $detected = Invoke-DetectionScript -PackagePath $sourcePath -DetectionScript $detectionScript
        }

        if ($detected)
        {
            Write-AgentLog -Message "$packageId $targetVersion already detected."
            $state.packages += [ordered]@{
                id = $packageId
                version = $targetVersion
                status = 'detected'
                exitCode = 0
            }
            continue
        }

        if (-not $insideMaintenanceWindow)
        {
            Write-AgentLog -Message "Deferring $packageId ${targetVersion}: outside maintenance window."
            $state.packages += [ordered]@{
                id = $packageId
                version = $targetVersion
                status = 'deferred-maintenance-window'
                exitCode = $null
            }
            continue
        }

        $preflightResult = Test-Preflight -Package $package -Catalog $catalog -Client $client -Inventory $inventory
        if (-not [bool]$preflightResult.passed)
        {
            Write-AgentLog -Level 'WARN' -Message "Deferring $packageId ${targetVersion}: preflight failed ($($preflightResult.reasons -join ', '))."
            $state.packages += [ordered]@{
                id = $packageId
                version = $targetVersion
                status = 'deferred-preflight'
                exitCode = $null
                preflightReasons = $preflightResult.reasons
            }
            continue
        }

        $retryKey = Get-PackageRetryKey -PackageId $packageId -Version $targetVersion
        $retryRecord = Get-RetryRecord -RetryState $retryState -Key $retryKey
        if (-not [string]::IsNullOrWhiteSpace($retryRecord.cooldownUntil))
        {
            $cooldownUntil = [datetime]::Parse($retryRecord.cooldownUntil)
            if ((Get-Date) -lt $cooldownUntil)
            {
                Write-AgentLog -Level 'WARN' -Message "Skipping $packageId ${targetVersion}: cooldown until $($cooldownUntil.ToString('s'))."
                $state.packages += [ordered]@{
                    id = $packageId
                    version = $targetVersion
                    status = 'deferred-cooldown'
                    exitCode = $retryRecord.lastExitCode
                }
                continue
            }
        }

        if ([int]$retryRecord.attempts -ge $maxAttempts)
        {
            Write-AgentLog -Level 'WARN' -Message "Skipping $packageId ${targetVersion}: max retry attempts reached."
            $state.packages += [ordered]@{
                id = $packageId
                version = $targetVersion
                status = 'failed-max-retries'
                exitCode = $retryRecord.lastExitCode
            }
            continue
        }

        Write-AgentLog -Message "Installing $packageId $targetVersion."
        if ($WhatIfOnly)
        {
            Write-AgentLog -Message "WhatIfOnly: would install $packageId from $sourcePath."
            $state.packages += [ordered]@{
                id = $packageId
                version = $targetVersion
                status = 'planned'
                exitCode = $null
            }
            continue
        }

        if ($copyToLocalCache)
        {
            Write-AgentLog -Message "Copying $packageId $targetVersion to local cache."
            Copy-PackageToCache -SourcePath $sourcePath -TargetPath $runPath

            if ($requireHashManifest -and -not (Test-PackageManifest -PackagePath $runPath -ManifestFile $manifestFile))
            {
                $state.packages += [ordered]@{
                    id = $packageId
                    version = $targetVersion
                    status = 'failed-cache-integrity'
                    exitCode = $null
                }
                continue
            }
        }

        if ($useBootstrap)
        {
            Write-AgentLog -Message "Applying PSADT bootstrap scaffold to $packageId $targetVersion."
            Copy-BootstrapScaffold -ShareRoot $ShareRoot -PackagePath $runPath -BootstrapPath $bootstrapPath -RepositoryRoot $repositoryRoot
        }

        Invoke-Supersedence -Catalog $catalog -Package $package -ShareRoot $ShareRoot -LocalRoot $localRoot -Ring $ring -WhatIfOnly ([bool]$WhatIfOnly)

        $exitCode = Invoke-PsadtPackage -PackagePath $runPath -EntryPoint $entryPoint -Arguments $installArguments
        $successExitCodes = ConvertTo-StringArray -Value (Get-EffectivePackageValue -Catalog $catalog -Package $package -Name 'successExitCodes' -Default @(0))
        $softRebootExitCodes = ConvertTo-StringArray -Value (Get-EffectivePackageValue -Catalog $catalog -Package $package -Name 'softRebootExitCodes' -Default @(3010))
        $hardRebootExitCodes = ConvertTo-StringArray -Value (Get-EffectivePackageValue -Catalog $catalog -Package $package -Name 'hardRebootExitCodes' -Default @(1641))
        $retryExitCodes = ConvertTo-StringArray -Value (Get-EffectivePackageValue -Catalog $catalog -Package $package -Name 'retryExitCodes' -Default @(1618))

        if ($successExitCodes -contains [string]$exitCode)
        {
            $status = 'installed'
        }
        elseif ($softRebootExitCodes -contains [string]$exitCode)
        {
            $status = 'installed-reboot-required'
        }
        elseif ($hardRebootExitCodes -contains [string]$exitCode)
        {
            $status = 'installed-reboot-initiated'
        }
        elseif ($retryExitCodes -contains [string]$exitCode)
        {
            $status = 'retryable-failed'
        }
        else
        {
            $status = 'failed'
        }

        $postDetected = Invoke-DetectionScript -PackagePath $runPath -DetectionScript $detectionScript
        if (($status -ne 'failed') -and ($status -ne 'retryable-failed') -and (-not $postDetected))
        {
            $status = 'failed-detection'
        }

        if ($status -in @('installed', 'installed-reboot-required', 'installed-reboot-initiated'))
        {
            $retryRecord = [ordered]@{
                attempts = 0
                lastFailure = $null
                cooldownUntil = $null
                lastExitCode = $exitCode
            }
        }
        elseif ($status -in @('failed', 'failed-detection', 'retryable-failed'))
        {
            $retryRecord = [ordered]@{
                attempts = ([int]$retryRecord.attempts + 1)
                lastFailure = (Get-Date).ToString('o')
                cooldownUntil = (Get-Date).AddMinutes($cooldownMinutes).ToString('o')
                lastExitCode = $exitCode
            }
        }

        Set-RetryRecord -RetryState $retryState -Key $retryKey -Record $retryRecord

        if ($status -in @('installed-reboot-required', 'installed-reboot-initiated'))
        {
            Register-PendingReboot -LocalRoot $localRoot -PackageId $packageId -Version $targetVersion -ExitCode $exitCode
            Invoke-ManagedReboot -Client $client -InsideMaintenanceWindow $insideMaintenanceWindow
        }

        Write-AgentLog -Message "$packageId finished with exit code $exitCode and status $status."
        $state.packages += [ordered]@{
            id = $packageId
            version = $targetVersion
            status = $status
            exitCode = $exitCode
            attempts = $retryRecord.attempts
            cooldownUntil = $retryRecord.cooldownUntil
        }
    }

    $localStatePath = Join-Path -Path (Join-Path $localRoot 'State') -ChildPath "$clientId.json"
    Write-JsonFile -InputObject $state -Path $localStatePath
    Write-JsonFile -InputObject $retryState -Path $retryStatePath

    if ($writeShareState)
    {
        $shareStatePath = Join-Path -Path $ShareRoot -ChildPath (Join-Path -Path 'Framework\State' -ChildPath "$clientId.json")
        Write-JsonFile -InputObject $state -Path $shareStatePath
    }

    Write-AgentLog -Message 'Tierheim deployment agent finished.'
}
finally
{
    Remove-Item -LiteralPath $lockPath -Force -ErrorAction SilentlyContinue
}
