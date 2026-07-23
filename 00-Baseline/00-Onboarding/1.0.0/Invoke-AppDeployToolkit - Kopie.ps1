<#

.SYNOPSIS
PSAppDeployToolkit - This script performs the installation or uninstallation of an application(s).

.DESCRIPTION
- The script is provided as a template to perform an install, uninstall, or repair of an application(s).
- The script either performs an "Install", "Uninstall", or "Repair" deployment type.
- The install deployment type is broken down into 3 main sections/phases: Pre-Install, Install, and Post-Install.

The script imports the PSAppDeployToolkit module which contains the logic and functions required to install or uninstall an application.

.PARAMETER DeploymentType
The type of deployment to perform.

.PARAMETER DeployMode
Specifies whether the installation should be run in Interactive (shows dialogs), Silent (no dialogs), NonInteractive (dialogs without prompts) mode, or Auto (shows dialogs if a user is logged on, device is not in the OOBE, and there's no running apps to close).

Silent mode is automatically set if it is detected that the process is not user interactive, no users are logged on, the device is in Autopilot mode, or there's specified processes to close that are currently running.

.PARAMETER SuppressRebootPassThru
Suppresses the 3010 return code (requires restart) from being passed back to the parent process (e.g. SCCM) if detected from an installation. If 3010 is passed back to SCCM, a reboot prompt will be triggered.

.PARAMETER TerminalServerMode
Changes to "user install mode" and back to "user execute mode" for installing/uninstalling applications for Remote Desktop Session Hosts/Citrix servers.

.PARAMETER DisableLogging
Disables logging to file for the script.

.EXAMPLE
powershell.exe -File Invoke-AppDeployToolkit.ps1

.EXAMPLE
powershell.exe -File Invoke-AppDeployToolkit.ps1 -DeployMode Silent

.EXAMPLE
powershell.exe -File Invoke-AppDeployToolkit.ps1 -DeploymentType Uninstall

.EXAMPLE
Invoke-AppDeployToolkit.exe -DeploymentType Install -DeployMode Silent

.INPUTS
None. You cannot pipe objects to this script.

.OUTPUTS
None. This script does not generate any output.

.NOTES
Toolkit Exit Code Ranges:
- 60000 - 68999: Reserved for built-in exit codes in Invoke-AppDeployToolkit.ps1, and Invoke-AppDeployToolkit.exe
- 69000 - 69999: Recommended for user customized exit codes in Invoke-AppDeployToolkit.ps1
- 70000 - 79999: Recommended for user customized exit codes in PSAppDeployToolkit.Extensions module.

.LINK
https://psappdeploytoolkit.com

#>

[CmdletBinding()]
param
(
    # Default is 'Install'.
    [Parameter(Mandatory = $false)]
    [ValidateSet('Install', 'Uninstall', 'Repair')]
    [System.String]$DeploymentType,

    # Default is 'Auto'. Don't hard-code this unless required.
    [Parameter(Mandatory = $false)]
    [ValidateSet('Auto', 'Interactive', 'NonInteractive', 'Silent')]
    [System.String]$DeployMode,

    [Parameter(Mandatory = $false)]
    [System.Management.Automation.SwitchParameter]$SuppressRebootPassThru,

    [Parameter(Mandatory = $false)]
    [System.Management.Automation.SwitchParameter]$TerminalServerMode,

    [Parameter(Mandatory = $false)]
    [System.Management.Automation.SwitchParameter]$DisableLogging
)


##================================================
## MARK: Variables
##================================================

# Zero-Config MSI support is provided when "AppName" is null or empty.
# By setting the "AppName" property, Zero-Config MSI will be disabled.
$adtSession = @{
    # Pfade
    BasePath = 'C:\ProgramData\PSADTAgent'
    LogsPath = 'C:\ProgramData\PSADTAgent\Logs'
    ConfigPath = 'C:\ProgramData\PSADTAgent\Config'
    CachePath = 'C:\ProgramData\PSADTAgent\Cache'
    ScriptsPath = 'C:\ProgramData\PSADTAgent\Scripts'
    HistoryPath = 'C:\ProgramData\PSADTAgent\InstallHistory'
    TempPath = 'C:\ProgramData\PSADTAgent\Temp'
    
    # Registry
    RegistryRoot = 'HKLM:\SOFTWARE\Tierheim'
    RegistryPath = 'HKLM:\SOFTWARE\Tierheim\PSADTAgent'
    BaselineRegistryPath = 'HKLM:\SOFTWARE\Tierheim\PSADTAgent\Baseline'
    
    # Versions-Info
    AgentVersion = '1.0.0'
    BaselineVersion = '1.0'
    AppScriptVersion = '1.0.0'
    AppScriptDate = '2025-10-21'
    AppScriptAuthor = '<author name>'
    RequireAdmin = $true

    # Install Titles (Only set here to override defaults set by the toolkit).
    InstallName = ''
    InstallTitle = ''

    # Script variables.
    DeployAppScriptFriendlyName = $MyInvocation.MyCommand.Name
    DeployAppScriptParameters = $PSBoundParameters
    DeployAppScriptVersion = '4.1.7'
}

function Install-ADTDeployment
{
  [CmdletBinding()]
  param
  (
  )

  ##================================================
  ## MARK: Pre-Install
  ##================================================
  $adtSession.InstallPhase = "Pre-$($adtSession.DeploymentType)"

  ## Show Welcome Message, close processes if specified, allow up to 3 deferrals, verify there is enough disk space to complete the install, and persist the prompt.
  $saiwParams = @{
    AllowDefer = $true
    DeferTimes = 3
    CheckDiskSpace = $true
    PersistPrompt = $true
  }
  if ($adtSession.AppProcessesToClose.Count -gt 0)
  {
    $saiwParams.Add('CloseProcesses', $adtSession.AppProcessesToClose)
  }
  Show-ADTInstallationWelcome @saiwParams

  ## Show Progress Message (with the default message).
  Show-ADTInstallationProgress

  ## <Perform Pre-Installation tasks here>
  # Prüfen ob bereits installiert
  if (Test-Path $AgentConfig.RegistryPath) {
    Write-ADTLogEntry -Message "PSADT Agent Setup bereits vorhanden - wird aktualisiert" -Severity 2
    $IsUpdate = $true
  }
  else {
    Write-ADTLogEntry -Message "Neue PSADT Agent Installation" -Severity 1
    $IsUpdate = $false
  }
  

  ##================================================
  ## MARK: Install
  ##================================================
  $adtSession.InstallPhase = $adtSession.DeploymentType

  ## Handle Zero-Config MSI installations.
  if ($adtSession.UseDefaultMsi)
  {
    $ExecuteDefaultMSISplat = @{ Action = $adtSession.DeploymentType; FilePath = $adtSession.DefaultMsiFile }
    if ($adtSession.DefaultMstFile)
    {
      $ExecuteDefaultMSISplat.Add('Transforms', $adtSession.DefaultMstFile)
    }
    Start-ADTMsiProcess @ExecuteDefaultMSISplat
    if ($adtSession.DefaultMspFiles)
    {
      $adtSession.DefaultMspFiles | Start-ADTMsiProcess -Action Patch
    }
  }

  ## <Perform Installation tasks here>

  Show-ADTInstallationProgress -StatusMessage "Erstelle Verzeichnisse..."

  $Directories = @(
    $AgentConfig.BasePath,
    $AgentConfig.LogsPath,
    $AgentConfig.ConfigPath,
    $AgentConfig.CachePath,
    $AgentConfig.ScriptsPath,
    $AgentConfig.HistoryPath,
    $AgentConfig.TempPath,
    "$($AgentConfig.LogsPath)\Archive",
    "$($AgentConfig.HistoryPath)\Archive"
  )

  foreach ($Dir in $Directories) {
    if (-not (Test-Path $Dir)) {
      try {
        New-Item -Path $Dir -ItemType Directory -Force -ErrorAction Stop | Out-Null
                Write-ADTLogEntry -Message "✓ Verzeichnis erstellt: $Dir" -Severity 1
            }
            catch {
                Write-ADTLogEntry -Message "✗ Fehler beim Erstellen von $Dir : $_" -Severity 3
                Exit-ADTInvocation -ExitCode 60101
            }
        }
        else {
            Write-ADTLogEntry -Message "○ Verzeichnis existiert bereits: $Dir" -Severity 1
        }
    }
    #endregion

    #region NTFS-Berechtigungen setzen
    Write-ADTLogEntry -Message "--- Setze NTFS-Berechtigungen ---" -Severity 1
    Show-ADTInstallationProgress -StatusMessage "Konfiguriere Berechtigungen..."

    try {
        # Hauptverzeichnis: SYSTEM + Administrators = Full Control
        $Acl = Get-Acl -Path $AgentConfig.BasePath
        $Acl.SetAccessRuleProtection($true, $false) # Vererbung deaktivieren
        
        # SYSTEM
        $SystemRule = New-Object System.Security.AccessControl.FileSystemAccessRule(
            "NT AUTHORITY\SYSTEM",
            "FullControl",
            "ContainerInherit,ObjectInherit",
            "None",
            "Allow"
        )
        $Acl.AddAccessRule($SystemRule)
        
        # Administrators
        $AdminRule = New-Object System.Security.AccessControl.FileSystemAccessRule(
            "BUILTIN\Administrators",
            "FullControl",
            "ContainerInherit,ObjectInherit",
            "None",
            "Allow"
        )
        $Acl.AddAccessRule($AdminRule)
        
        # Users: Read-Only
        $UserRule = New-Object System.Security.AccessControl.FileSystemAccessRule(
            "BUILTIN\Users",
            "ReadAndExecute",
            "ContainerInherit,ObjectInherit",
            "None",
            "Allow"
        )
        $Acl.AddAccessRule($UserRule)
        
        Set-Acl -Path $AgentConfig.BasePath -AclObject $Acl
        Write-ADTLogEntry -Message "✓ NTFS-Berechtigungen gesetzt" -Severity 1
    }
    catch {
        Write-ADTLogEntry -Message "⚠ Warnung: NTFS-Berechtigungen konnten nicht gesetzt werden: $_" -Severity 2
    }
    #endregion

    #region Registry erstellen
    Write-ADTLogEntry -Message "--- Erstelle Registry-Struktur ---" -Severity 1
    Show-ADTInstallationProgress -StatusMessage "Konfiguriere Registry..."

    # Haupt-Registry-Key
    Set-ADTRegistryKey -Key $AgentConfig.RegistryRoot `
                       -Name '(Default)' `
                       -Value 'Tierheim IT Management' `
                       -Type String `
                       -ContinueOnError $true

    # Agent Registry-Key
    Set-ADTRegistryKey -Key $AgentConfig.RegistryPath `
                       -Name '(Default)' `
                       -Value 'PSADT Agent' `
                       -Type String `
                       -ContinueOnError $false

    # Installation-ID generieren (nur bei Neuinstallation)
    if (-not $IsUpdate) {
        $InstallationID = [System.Guid]::NewGuid().ToString()
        Write-ADTLogEntry -Message "✓ Neue Installation-ID: $InstallationID" -Severity 1
    }
    else {
        # Vorhandene ID beibehalten
        $InstallationID = Get-ADTRegistryKey -Key $AgentConfig.RegistryPath -Value 'InstallationID' -ContinueOnError $true
        if (-not $InstallationID) {
            $InstallationID = [System.Guid]::NewGuid().ToString()
            Write-ADTLogEntry -Message "✓ Installation-ID nachträglich erstellt: $InstallationID" -Severity 2
        }
        else {
            Write-ADTLogEntry -Message "○ Installation-ID beibehalten: $InstallationID" -Severity 1
        }
    }

    # Agent-Informationen
    $RegistryValues = @{
        'InstallationID' = @{
            Value = $InstallationID
            Type = 'String'
        }
        'Version' = @{
            Value = $AgentConfig.AgentVersion
            Type = 'String'
        }
        'InstallDate' = @{
            Value = (Get-Date -Format 'yyyy-MM-dd HH:mm:ss')
            Type = 'String'
        }
        'LastUpdate' = @{
            Value = (Get-Date -Format 'yyyy-MM-dd HH:mm:ss')
            Type = 'String'
        }
        'ComputerName' = @{
            Value = $env:COMPUTERNAME
            Type = 'String'
        }
        'AgentPath' = @{
            Value = $AgentConfig.BasePath
            Type = 'String'
        }
        'LogsPath' = @{
            Value = $AgentConfig.LogsPath
            Type = 'String'
        }
        'ConfigPath' = @{
            Value = $AgentConfig.ConfigPath
            Type = 'String'
        }
        'Enabled' = @{
            Value = 1
            Type = 'DWord'
        }
    }

    foreach ($ValueName in $RegistryValues.Keys) {
        $ValueData = $RegistryValues[$ValueName]
        Set-ADTRegistryKey -Key $AgentConfig.RegistryPath `
                           -Name $ValueName `
                           -Value $ValueData.Value `
                           -Type $ValueData.Type `
                           -ContinueOnError $false
        Write-ADTLogEntry -Message "✓ Registry-Wert gesetzt: $ValueName = $($ValueData.Value)" -Severity 1
    }
    #endregion

    #region Baseline Registry
    Write-ADTLogEntry -Message "--- Erstelle Baseline Registry ---" -Severity 1
    Show-ADTInstallationProgress -StatusMessage "Initialisiere Baseline..."

    # Baseline Registry-Key
    Set-ADTRegistryKey -Key $AgentConfig.BaselineRegistryPath `
                       -Name '(Default)' `
                       -Value 'Baseline Configuration' `
                       -Type String `
                       -ContinueOnError $false

    $BaselineValues = @{
        'BaselineVersion' = @{
            Value = $AgentConfig.BaselineVersion
            Type = 'String'
        }
        'BaselineCompliant' = @{
            Value = 0  # 0 = Nicht geprüft, 1 = Compliant, 2 = Non-Compliant
            Type = 'DWord'
        }
        'LastCheck' = @{
            Value = 'Never'
            Type = 'String'
        }
        'LastCheckDate' = @{
            Value = ''
            Type = 'String'
        }
        'MissingPackages' = @{
            Value = ''
            Type = 'String'
        }
        'NextCheckDue' = @{
            Value = (Get-Date).AddHours(1).ToString('yyyy-MM-dd HH:mm:ss')
            Type = 'String'
        }
    }

    foreach ($ValueName in $BaselineValues.Keys) {
        $ValueData = $BaselineValues[$ValueName]
        Set-ADTRegistryKey -Key $AgentConfig.BaselineRegistryPath `
                           -Name $ValueName `
                           -Value $ValueData.Value `
                           -Type $ValueData.Type `
                           -ContinueOnError $false
        Write-ADTLogEntry -Message "✓ Baseline-Wert gesetzt: $ValueName" -Severity 1
    }
    #endregion

    #region InstallHistory initialisieren
    Write-ADTLogEntry -Message "--- Initialisiere InstallHistory ---" -Severity 1
    Show-ADTInstallationProgress -StatusMessage "Erstelle InstallHistory..."

    $HistoryFile = Join-Path $AgentConfig.HistoryPath 'InstallHistory.json'

    if (-not (Test-Path $HistoryFile)) {
        $InitialHistory = @{
            'Version' = '1.0'
            'ComputerName' = $env:COMPUTERNAME
            'InstallationID' = $InstallationID
            'Created' = (Get-Date -Format 'yyyy-MM-dd HH:mm:ss')
            'LastUpdate' = (Get-Date -Format 'yyyy-MM-dd HH:mm:ss')
            'Installations' = @()
        }

        try {
            $InitialHistory | ConvertTo-Json -Depth 10 | Set-Content -Path $HistoryFile -Encoding UTF8 -Force
            Write-ADTLogEntry -Message "✓ InstallHistory.json erstellt" -Severity 1
        }
        catch {
            Write-ADTLogEntry -Message "⚠ Warnung: InstallHistory.json konnte nicht erstellt werden: $_" -Severity 2
        }
    }
    else {
        Write-ADTLogEntry -Message "○ InstallHistory.json existiert bereits" -Severity 1
    }
    #endregion

    #region Agent-Config initialisieren
    Write-ADTLogEntry -Message "--- Erstelle Agent-Config ---" -Severity 1
    Show-ADTInstallationProgress -StatusMessage "Erstelle Konfiguration..."

    $ConfigFile = Join-Path $AgentConfig.ConfigPath 'AgentConfig.json'

    if (-not (Test-Path $ConfigFile)) {
        $InitialConfig = @{
            'Version' = '1.0'
            'ComputerName' = $env:COMPUTERNAME
            'InstallationID' = $InstallationID
            'Enabled' = $true
            'RunInterval' = 900  # 15 Minuten in Sekunden
            'LogLevel' = 'Info'
            'MaxLogSizeMB' = 50
            'MaxLogAge' = 30  # Tage
            'RepositoryPath' = '\\TIERHEIM-SRV\Software\PSADT-Packages'
            'CloudRepository' = @{
                'Enabled' = $false
                'URL' = 'https://webdav.pcloud.com/Software'
                'Username' = ''
                'PasswordEncrypted' = ''
            }
            'Notifications' = @{
                'Enabled' = $false
                'SMTPServer' = ''
                'From' = ''
                'To' = ''
            }
            'Features' = @{
                'AutoUpdate' = $true
                'BaselineCheck' = $true
                'UserRequests' = $true
                'RemoteControl' = $false
            }
        }

        try {
            $InitialConfig | ConvertTo-Json -Depth 10 | Set-Content -Path $ConfigFile -Encoding UTF8 -Force
            Write-ADTLogEntry -Message "✓ AgentConfig.json erstellt" -Severity 1
        }
        catch {
            Write-ADTLogEntry -Message "⚠ Warnung: AgentConfig.json konnte nicht erstellt werden: $_" -Severity 2
        }
    }
    else {
        Write-ADTLogEntry -Message "○ AgentConfig.json existiert bereits" -Severity 1
    }
    #endregion

    #region Scheduled Task Vorbereitung
    Write-ADTLogEntry -Message "--- Vorbereitung für Scheduled Task ---" -Severity 1
    
    # Registry-Key für Task-Status
    Set-ADTRegistryKey -Key "$($AgentConfig.RegistryPath)\ScheduledTask" `
                       -Name 'TaskName' `
                       -Value 'PSADT-Agent-Runner' `
                       -Type String

    Set-ADTRegistryKey -Key "$($AgentConfig.RegistryPath)\ScheduledTask" `
                       -Name 'TaskStatus' `
                       -Value 'NotConfigured' `
                       -Type String

    Set-ADTRegistryKey -Key "$($AgentConfig.RegistryPath)\ScheduledTask" `
                       -Name 'TaskInterval' `
                       -Value 15 `
                       -Type DWord

    Write-ADTLogEntry -Message "✓ Task-Konfiguration vorbereitet (Task wird separat deployed)" -Severity 1
    #endregion

    ##================================================
    ## MARK: Post-Install
    ##================================================
    $adtSession.InstallPhase = "Post-$($adtSession.DeploymentType)"

    Write-ADTLogEntry -Message "--- Post-Installation ---" -Severity 1
    Show-ADTInstallationProgress -StatusMessage "Finalisiere Installation..."

    # Erstelle README im Hauptverzeichnis
    $ReadmeContent = @"
PSADT Agent Client Setup
========================

Installation Details:
- Installationsdatum: $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')
- Computer: $env:COMPUTERNAME
- Installation-ID: $InstallationID
- Version: $($AgentConfig.AgentVersion)

Verzeichnisse:
- Basis: $($AgentConfig.BasePath)
- Logs: $($AgentConfig.LogsPath)
- Config: $($AgentConfig.ConfigPath)
- Cache: $($AgentConfig.CachePath)
- Scripts: $($AgentConfig.ScriptsPath)
- History: $($AgentConfig.HistoryPath)

Registry:
- Hauptpfad: $($AgentConfig.RegistryPath)
- Baseline: $($AgentConfig.BaselineRegistryPath)

Nächste Schritte:
1. Agent-Script deployen (Deploy-PSADTAgent.ps1)
2. Scheduled Task konfigurieren
3. Baseline-Konfiguration festlegen

Support: it-support@tierheim.de
"@

    $ReadmeFile = Join-Path $AgentConfig.BasePath 'README.txt'
    try {
        $ReadmeContent | Set-Content -Path $ReadmeFile -Encoding UTF8 -Force
        Write-ADTLogEntry -Message "✓ README.txt erstellt" -Severity 1
    }
    catch {
        Write-ADTLogEntry -Message "⚠ Warnung: README.txt konnte nicht erstellt werden" -Severity 2
    }

    # Log-Rotation-Script erstellen
   $LogRotationScript = @'
# Log-Rotation Script
$LogPath = "C:\ProgramData\PSADTAgent\Logs"
$ArchivePath = "$LogPath\Archive"
$MaxLogAge = 30

Get-ChildItem -Path $LogPath -Filter "*.log" -File | Where-Object {
    $_.LastWriteTime -lt (Get-Date).AddDays(-$MaxLogAge)
} | ForEach-Object {
    $ArchiveFile = Join-Path $ArchivePath "$($_.BaseName)_$(Get-Date -Format 'yyyyMMdd').zip"
    Compress-Archive -Path $_.FullName -DestinationPath $ArchiveFile -Force
    Remove-Item -Path $_.FullName -Force
}
'@

    $LogRotationFile = Join-Path $AgentConfig.ScriptsPath 'Rotate-Logs.ps1'
    try {
        $LogRotationScript | Set-Content -Path $LogRotationFile -Encoding UTF8 -Force
        Write-ADTLogEntry -Message "✓ Log-Rotation-Script erstellt" -Severity 1
    }
    catch {
        Write-ADTLogEntry -Message "⚠ Warnung: Log-Rotation-Script konnte nicht erstellt werden" -Severity 2
    }

    # Installations-Log in History schreiben
    $HistoryEntry = @{
        'Timestamp' = (Get-Date -Format 'yyyy-MM-dd HH:mm:ss')
        'PackageName' = 'PSADTAgent-Setup'
        'Version' = $AgentConfig.AgentVersion
        'DeploymentType' = 'Install'
        'Status' = 'Success'
        'ExitCode' = 0
        'Duration' = '0'
        'User' = $env:USERNAME
        'Computer' = $env:COMPUTERNAME
    }

    try {
        $History = Get-Content $HistoryFile -Raw | ConvertFrom-Json
        $History.Installations += $HistoryEntry
        $History.LastUpdate = (Get-Date -Format 'yyyy-MM-dd HH:mm:ss')
        $History | ConvertTo-Json -Depth 10 | Set-Content -Path $HistoryFile -Encoding UTF8 -Force
        Write-ADTLogEntry -Message "✓ Installation in History eingetragen" -Severity 1
    }
    catch {
        Write-ADTLogEntry -Message "⚠ Warnung: History-Eintrag fehlgeschlagen: $_" -Severity 2
    }

    # Erfolgsmeldung
    Write-ADTLogEntry -Message "=== PSADT Agent Client Setup erfolgreich abgeschlossen ===" -Severity 1
    Write-ADTLogEntry -Message "Installation-ID: $InstallationID" -Severity 1
    Write-ADTLogEntry -Message "Version: $($AgentConfig.AgentVersion)" -Severity 1
    Write-ADTLogEntry -Message "Computer: $env:COMPUTERNAME" -Severity 1

    # Abschluss-Dialog
    $SuccessMessage = @"
PSADT Agent Client Setup wurde erfolgreich installiert!

Installation-ID: $InstallationID
Version: $($AgentConfig.AgentVersion)
Computer: $env:COMPUTERNAME

Folgende Komponenten wurden eingerichtet:
✓ Verzeichnisstruktur
✓ Registry-Konfiguration
✓ Baseline-Registry
✓ InstallHistory
✓ Agent-Konfiguration

Nächste Schritte:
1. Agent-Script wird automatisch deployed
2. Scheduled Task wird konfiguriert
3. Baseline-Check erfolgt beim ersten Lauf

Bei Fragen wenden Sie sich an die IT-Abteilung.
"@

    Show-ADTInstallationPrompt -Message $SuccessMessage `
                               -ButtonRightText 'OK' `
                               -Icon Information `
                               -NoWait
}

function Uninstall-ADTDeployment
{
    [CmdletBinding()]
    param()

    ##================================================
    ## MARK: Pre-Uninstall
    ##================================================
    $adtSession.InstallPhase = "Pre-$($adtSession.DeploymentType)"

    Write-ADTLogEntry -Message "=== PSADT Agent Client Setup wird deinstalliert ===" -Severity 2

    # Warning
    Show-ADTInstallationWelcome -CloseProcessesCountdown 60

    Show-ADTInstallationProgress -StatusMessage "Deinstallation wird vorbereitet..."

    ##================================================
    ## MARK: Uninstall
    ##================================================
    $adtSession.InstallPhase = $adtSession.DeploymentType

    Write-ADTLogEntry -Message "⚠ WARNUNG: Verzeichnisse und Registry werden NICHT gelöscht!" -Severity 2
    Write-ADTLogEntry -Message "⚠ Dies muss manuell erfolgen, falls gewünscht." -Severity 2

    # Registry-Marker setzen
    Set-ADTRegistryKey -Key $AgentConfig.RegistryPath `
                       -Name 'Uninstalled' `
                       -Value (Get-Date -Format 'yyyy-MM-dd HH:mm:ss') `
                       -Type String

    Set-ADTRegistryKey -Key $AgentConfig.RegistryPath `
                       -Name 'Enabled' `
                       -Value 0 `
                       -Type DWord

    ##================================================
    ## MARK: Post-Uninstall
    ##================================================
    $adtSession.InstallPhase = "Post-$($adtSession.DeploymentType)"

    Write-ADTLogEntry -Message "=== Deinstallation abgeschlossen ===" -Severity 1

    Show-ADTInstallationPrompt -Message "PSADT Agent wurde deinstalliert.`n`nHinweis: Verzeichnisse und Konfiguration bleiben erhalten und müssen manuell gelöscht werden." `
                               -ButtonRightText 'OK' `
                               -Icon Information `
                               -NoWait
}

function Repair-ADTDeployment
{
    [CmdletBinding()]
    param()

    ##================================================
    ## MARK: Pre-Repair
    ##================================================
    $adtSession.InstallPhase = "Pre-$($adtSession.DeploymentType)"

    Write-ADTLogEntry -Message "=== PSADT Agent Reparatur wird gestartet ===" -Severity 1

    Show-ADTInstallationWelcome -CloseProcessesCountdown 60
    Show-ADTInstallationProgress -StatusMessage "Reparatur wird vorbereitet..."

    ##================================================
    ## MARK: Repair
    ##================================================
    $adtSession.InstallPhase = $adtSession.DeploymentType

    # Reparatur = Neuinstallation
    Write-ADTLogEntry -Message "Führe Reparatur durch (entspricht Neuinstallation)..." -Severity 1
    
    # Rufe Install-Funktion auf
    Install-ADTDeployment

    ##================================================
    ## MARK: Post-Repair
    ##================================================
    $adtSession.InstallPhase = "Post-$($adtSession.DeploymentType)"

    Write-ADTLogEntry -Message "=== Reparatur abgeschlossen ===" -Severity 1
}

##================================================
## MARK: Initialization
##================================================

$ErrorActionPreference = [System.Management.Automation.ActionPreference]::Stop
$ProgressPreference = [System.Management.Automation.ActionPreference]::SilentlyContinue
Set-StrictMode -Version 1

try
{
    if (Test-Path -LiteralPath "$PSScriptRoot\PSAppDeployToolkit\PSAppDeployToolkit.psd1" -PathType Leaf)
    {
        Get-ChildItem -LiteralPath "$PSScriptRoot\PSAppDeployToolkit" -Recurse -File | Unblock-File -ErrorAction Ignore
        Import-Module -FullyQualifiedName @{ ModuleName = "$PSScriptRoot\PSAppDeployToolkit\PSAppDeployToolkit.psd1"; Guid = '8c3c366b-8606-4576-9f2d-4051144f7ca2'; ModuleVersion = '4.1.7' } -Force
    }
    else
    {
        Import-Module -FullyQualifiedName @{ ModuleName = 'PSAppDeployToolkit'; Guid = '8c3c366b-8606-4576-9f2d-4051144f7ca2'; ModuleVersion = '4.1.7' } -Force
    }

    $iadtParams = Get-ADTBoundParametersAndDefaultValues -Invocation $MyInvocation
    $adtSession = Remove-ADTHashtableNullOrEmptyValues -Hashtable $adtSession
    $adtSession = Open-ADTSession @adtSession @iadtParams -PassThru
}
catch
{
    $Host.UI.WriteErrorLine((Out-String -InputObject $_ -Width ([System.Int32]::MaxValue)))
    exit 60008
}

##================================================
## MARK: Invocation
##================================================

try
{
    Get-ChildItem -LiteralPath $PSScriptRoot -Directory | & {
        process
        {
            if ($_.Name -match 'PSAppDeployToolkit\..+$')
            {
                Get-ChildItem -LiteralPath $_.FullName -Recurse -File | Unblock-File -ErrorAction Ignore
                Import-Module -Name $_.FullName -Force
            }
        }
    }

    & "$($adtSession.DeploymentType)-ADTDeployment"
    Close-ADTSession
}
catch
{
    $mainErrorMessage = "An unhandled error within [$($MyInvocation.MyCommand.Name)] has occurred.`n$(Resolve-ADTErrorRecord -ErrorRecord $_)"
    Write-ADTLogEntry -Message $mainErrorMessage -Severity 3
    Close-ADTSession -ExitCode 60001
}
```

  ##================================================
  ## MARK: Post-Install
  ##================================================
  $adtSession.InstallPhase = "Post-$($adtSession.DeploymentType)"

  ## <Perform Post-Installation tasks here>


  ## Display a message at the end of the install.
  if (!$adtSession.UseDefaultMsi)
  {
    Show-ADTInstallationPrompt -Message 'You can customize text to appear at the end of an install or remove it completely for unattended installations.' -ButtonRightText 'OK' -Icon Information -NoWait
  }


function Uninstall-ADTDeployment
{
    [CmdletBinding()]
    param
    (
    )

    ##================================================
    ## MARK: Pre-Uninstall
    ##================================================
    $adtSession.InstallPhase = "Pre-$($adtSession.DeploymentType)"

    ## If there are processes to close, show Welcome Message with a 60 second countdown before automatically closing.
    if ($adtSession.AppProcessesToClose.Count -gt 0)
    {
        Show-ADTInstallationWelcome -CloseProcesses $adtSession.AppProcessesToClose -CloseProcessesCountdown 60
    }

    ## Show Progress Message (with the default message).
    Show-ADTInstallationProgress

    ## <Perform Pre-Uninstallation tasks here>


    ##================================================
    ## MARK: Uninstall
    ##================================================
    $adtSession.InstallPhase = $adtSession.DeploymentType

    ## Handle Zero-Config MSI uninstallations.
    if ($adtSession.UseDefaultMsi)
    {
        $ExecuteDefaultMSISplat = @{ Action = $adtSession.DeploymentType; FilePath = $adtSession.DefaultMsiFile }
        if ($adtSession.DefaultMstFile)
        {
            $ExecuteDefaultMSISplat.Add('Transforms', $adtSession.DefaultMstFile)
        }
        Start-ADTMsiProcess @ExecuteDefaultMSISplat
    }

    ## <Perform Uninstallation tasks here>


    ##================================================
    ## MARK: Post-Uninstallation
    ##================================================
    $adtSession.InstallPhase = "Post-$($adtSession.DeploymentType)"

    ## <Perform Post-Uninstallation tasks here>
}

function Repair-ADTDeployment
{
    [CmdletBinding()]
    param
    (
    )

    ##================================================
    ## MARK: Pre-Repair
    ##================================================
    $adtSession.InstallPhase = "Pre-$($adtSession.DeploymentType)"

    ## If there are processes to close, show Welcome Message with a 60 second countdown before automatically closing.
    if ($adtSession.AppProcessesToClose.Count -gt 0)
    {
        Show-ADTInstallationWelcome -CloseProcesses $adtSession.AppProcessesToClose -CloseProcessesCountdown 60
    }

    ## Show Progress Message (with the default message).
    Show-ADTInstallationProgress

    ## <Perform Pre-Repair tasks here>


    ##================================================
    ## MARK: Repair
    ##================================================
    $adtSession.InstallPhase = $adtSession.DeploymentType

    ## Handle Zero-Config MSI repairs.
    if ($adtSession.UseDefaultMsi)
    {
        $ExecuteDefaultMSISplat = @{ Action = $adtSession.DeploymentType; FilePath = $adtSession.DefaultMsiFile }
        if ($adtSession.DefaultMstFile)
        {
            $ExecuteDefaultMSISplat.Add('Transforms', $adtSession.DefaultMstFile)
        }
        Start-ADTMsiProcess @ExecuteDefaultMSISplat
    }

    ## <Perform Repair tasks here>


    ##================================================
    ## MARK: Post-Repair
    ##================================================
    $adtSession.InstallPhase = "Post-$($adtSession.DeploymentType)"

    ## <Perform Post-Repair tasks here>
}


##================================================
## MARK: Initialization
##================================================

# Set strict error handling across entire operation.
$ErrorActionPreference = [System.Management.Automation.ActionPreference]::Stop
$ProgressPreference = [System.Management.Automation.ActionPreference]::SilentlyContinue
Set-StrictMode -Version 1

# Import the module and instantiate a new session.
try
{
    # Import the module locally if available, otherwise try to find it from PSModulePath.
    if (Test-Path -LiteralPath "$PSScriptRoot\PSAppDeployToolkit\PSAppDeployToolkit.psd1" -PathType Leaf)
    {
        Get-ChildItem -LiteralPath "$PSScriptRoot\PSAppDeployToolkit" -Recurse -File | Unblock-File -ErrorAction Ignore
        Import-Module -FullyQualifiedName @{ ModuleName = "$PSScriptRoot\PSAppDeployToolkit\PSAppDeployToolkit.psd1"; Guid = '8c3c366b-8606-4576-9f2d-4051144f7ca2'; ModuleVersion = '4.1.7' } -Force
    }
    else
    {
        Import-Module -FullyQualifiedName @{ ModuleName = 'PSAppDeployToolkit'; Guid = '8c3c366b-8606-4576-9f2d-4051144f7ca2'; ModuleVersion = '4.1.7' } -Force
    }

    # Open a new deployment session, replacing $adtSession with a DeploymentSession.
    $iadtParams = Get-ADTBoundParametersAndDefaultValues -Invocation $MyInvocation
    $adtSession = Remove-ADTHashtableNullOrEmptyValues -Hashtable $adtSession
    $adtSession = Open-ADTSession @adtSession @iadtParams -PassThru
}
catch
{
    $Host.UI.WriteErrorLine((Out-String -InputObject $_ -Width ([System.Int32]::MaxValue)))
    exit 60008
}


##================================================
## MARK: Invocation
##================================================

# Commence the actual deployment operation.
try
{
    # Import any found extensions before proceeding with the deployment.
    Get-ChildItem -LiteralPath $PSScriptRoot -Directory | & {
        process
        {
            if ($_.Name -match 'PSAppDeployToolkit\..+$')
            {
                Get-ChildItem -LiteralPath $_.FullName -Recurse -File | Unblock-File -ErrorAction Ignore
                Import-Module -Name $_.FullName -Force
            }
        }
    }

    # Invoke the deployment and close out the session.
    & "$($adtSession.DeploymentType)-ADTDeployment"
    Close-ADTSession
}
catch
{
    # An unhandled error has been caught.
    $mainErrorMessage = "An unhandled error within [$($MyInvocation.MyCommand.Name)] has occurred.`n$(Resolve-ADTErrorRecord -ErrorRecord $_)"
    Write-ADTLogEntry -Message $mainErrorMessage -Severity 3

    ## Error details hidden from the user by default. Show a simple dialog with full stack trace:
    # Show-ADTDialogBox -Text $mainErrorMessage -Icon Stop -NoWait

    ## Or, a themed dialog with basic error message:
    # Show-ADTInstallationPrompt -Message "$($adtSession.DeploymentType) failed at line $($_.InvocationInfo.ScriptLineNumber), char $($_.InvocationInfo.OffsetInLine):`n$($_.InvocationInfo.Line.Trim())`n`nMessage:`n$($_.Exception.Message)" -ButtonRightText OK -Icon Error -NoWait

    Close-ADTSession -ExitCode 60001
}

