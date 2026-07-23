param([string]$PackageRoot, [string]$SupportFiles)

$configPath = Join-Path $SupportFiles 'eventlog-tempcleanup.config.json'
$config = Get-Content -LiteralPath $configPath -Raw | ConvertFrom-Json
$basePath = Split-Path -Parent $config.ReportPath
New-Item -ItemType Directory -Force -Path $basePath | Out-Null
Copy-Item -LiteralPath $configPath -Destination (Join-Path $basePath 'eventlog-tempcleanup.config.json') -Force

$eventLogResults = foreach ($log in $config.EventLogs)
{
    $maxBytes = [int64]$log.MaximumSizeMB * 1MB
    $retentionFlag = if ($log.Retention) { 'true' } else { 'false' }
    $autoBackupFlag = if ($log.AutoBackup) { 'true' } else { 'false' }
    $result = [ordered]@{
        Name = $log.Name
        MaximumSizeMB = $log.MaximumSizeMB
        Retention = [bool]$log.Retention
        AutoBackup = [bool]$log.AutoBackup
        Applied = $false
        Error = $null
    }
    try
    {
        & wevtutil.exe sl "$($log.Name)" /ms:$maxBytes /rt:$retentionFlag /ab:$autoBackupFlag
        $result.Applied = $true
    }
    catch
    {
        $result.Error = $_.Exception.Message
    }
    [pscustomobject]$result
}

$cleanupScriptPath = Join-Path $basePath 'Invoke-TempCleanup.ps1'
$cleanupScript = @'
param(
    [string]$ConfigPath = "$PSScriptRoot\eventlog-tempcleanup.config.json"
)

$config = Get-Content -LiteralPath $ConfigPath -Raw | ConvertFrom-Json
$cutoff = (Get-Date).AddDays(-[int]$config.TempCleanup.MinimumAgeDays)
$deletedFiles = 0
$deletedDirectories = 0
$errors = @()

function Resolve-CleanupPath
{
    param([string]$Path)

    if ([string]::IsNullOrWhiteSpace($Path)) { return @() }
    $expanded = [Environment]::ExpandEnvironmentVariables($Path)
    if (Test-Path -LiteralPath $expanded) { return @($expanded) }
    return @()
}

function Invoke-PathCleanup
{
    param([string]$Path)

    $excludePatterns = @($config.TempCleanup.ExcludePatterns)
    Get-ChildItem -LiteralPath $Path -Recurse -Force -ErrorAction SilentlyContinue |
        Where-Object { -not $_.PSIsContainer -and $_.LastWriteTime -lt $cutoff } |
        ForEach-Object {
            $skip = $false
            foreach ($pattern in $excludePatterns)
            {
                if ($_.Name -like $pattern) { $skip = $true }
            }
            if (-not $skip)
            {
                $currentPath = $_.FullName
                try
                {
                    Remove-Item -LiteralPath $currentPath -Force -ErrorAction Stop
                    $script:deletedFiles++
                }
                catch
                {
                    $script:errors += [pscustomobject]@{ Path = $currentPath; Error = $_.Exception.Message }
                }
            }
        }

    if ($config.TempCleanup.DeleteEmptyDirectories)
    {
        Get-ChildItem -LiteralPath $Path -Recurse -Directory -Force -ErrorAction SilentlyContinue |
            Sort-Object FullName -Descending |
            ForEach-Object {
                $currentPath = $_.FullName
                try
                {
                    if (-not (Get-ChildItem -LiteralPath $currentPath -Force -ErrorAction SilentlyContinue))
                    {
                        Remove-Item -LiteralPath $currentPath -Force -ErrorAction Stop
                        $script:deletedDirectories++
                    }
                }
                catch
                {
                    $script:errors += [pscustomobject]@{ Path = $currentPath; Error = $_.Exception.Message }
                }
            }
    }
}

$cleanupPaths = @()
foreach ($path in $config.TempCleanup.Paths)
{
    $cleanupPaths += Resolve-CleanupPath -Path $path
}

$profileRoot = Join-Path $env:SystemDrive 'Users'
if (Test-Path -LiteralPath $profileRoot)
{
    foreach ($profile in Get-ChildItem -LiteralPath $profileRoot -Directory -Force -ErrorAction SilentlyContinue)
    {
        foreach ($relativePath in $config.TempCleanup.PerUserTempPaths)
        {
            $candidate = Join-Path $profile.FullName $relativePath
            if (Test-Path -LiteralPath $candidate) { $cleanupPaths += $candidate }
        }
    }
}

$cleanupPaths = $cleanupPaths | Sort-Object -Unique
foreach ($path in $cleanupPaths)
{
    Invoke-PathCleanup -Path $path
}

$report = [ordered]@{
    ComputerName = $env:COMPUTERNAME
    RanOn = Get-Date -Format s
    Cutoff = $cutoff.ToString('s')
    Paths = @($cleanupPaths)
    DeletedFiles = $deletedFiles
    DeletedDirectories = $deletedDirectories
    Errors = @($errors)
}
$report | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath $config.ReportPath -Encoding UTF8
'@
$cleanupScript | Set-Content -LiteralPath $cleanupScriptPath -Encoding UTF8

if ($config.TempCleanup.RunImmediately)
{
    & $cleanupScriptPath -ConfigPath (Join-Path $basePath 'eventlog-tempcleanup.config.json')
}

if ($config.TempCleanup.CreateScheduledTask)
{
    $trigger = New-ScheduledTaskTrigger -Daily -At ([datetime]::Parse($config.TempCleanup.DailyAt))
    $action = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument "-NoProfile -ExecutionPolicy Bypass -File `"$cleanupScriptPath`" -ConfigPath `"$basePath\eventlog-tempcleanup.config.json`""
    Register-ScheduledTask -TaskName $config.TempCleanup.TaskName -Action $action -Trigger $trigger -Description 'Baseline.IT event log sizing and temp cleanup task.' -Force | Out-Null
}

$eventLogResults | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath (Join-Path $basePath 'eventlog-sizing-results.json') -Encoding UTF8
