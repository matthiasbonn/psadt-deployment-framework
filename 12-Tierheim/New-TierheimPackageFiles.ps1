[CmdletBinding()]
param()

$PackageRoot = Split-Path -Parent $MyInvocation.MyCommand.Path
$ScriptDate = '2026-07-22'
$Author = 'Matthias Bonn'

$Packages = @(
    @{
        Folder = 'GIMP'
        Vendor = 'The GIMP Team'
        Name = 'GIMP'
        Version = '3.2.4'
        InstallerType = 'EXE'
        InstallerFile = 'gimp-3.2.4-setup.exe'
        SilentArgs = '/VERYSILENT /NORESTART /ALLUSERS'
        Processes = @('gimp-3.0', 'gimp')
        DisplayNameRegex = '^GIMP'
        InstallNote = 'Open-source image editor for animal profile photos, retouching, cropping, and web/social media exports.'
        SourceUrl = 'https://www.gimp.org/'
        EstimatedSizeMB = 600
    },
    @{
        Folder = 'IrfanView'
        Vendor = 'Irfan Skiljan'
        Name = 'IrfanView'
        Version = '4.75'
        InstallerType = 'EXE'
        InstallerFile = 'iview475g_x64_setup.exe'
        SilentArgs = '/silent /desktop=0 /thumbs=0 /group=1 /allusers=1'
        Processes = @('i_view64', 'i_view32')
        DisplayNameRegex = '^IrfanView'
        InstallNote = 'Fast image viewer and batch processor for intake folders and animal photo selection.'
        SourceUrl = 'https://www.irfanview.com/'
        EstimatedSizeMB = 12
    },
    @{
        Folder = 'ShareX'
        Vendor = 'ShareX Team'
        Name = 'ShareX'
        Version = '20.2.0'
        InstallerType = 'EXE'
        InstallerFile = 'ShareX-20.2.0-setup-x64.exe'
        SilentArgs = '/VERYSILENT /NORESTART /NORUN'
        Processes = @('ShareX')
        DisplayNameRegex = '^ShareX'
        InstallNote = 'Screenshot, annotation, OCR, and short screen recording tool for documentation and support.'
        SourceUrl = 'https://getsharex.com/'
        EstimatedSizeMB = 150
    },
    @{
        Folder = 'PDF24Creator'
        Vendor = 'geek software GmbH'
        Name = 'PDF24 Creator'
        Version = '11.30.1'
        InstallerType = 'MSI'
        InstallerFile = 'pdf24-creator-11.30.1-x64.msi'
        SilentArgs = '/qn /norestart'
        Processes = @('pdf24-Toolbox', 'pdf24-Creator', 'pdf24-Assistant')
        DisplayNameRegex = '^PDF24'
        InstallNote = 'Offline PDF toolbox for merging, compressing, scanning, OCR, and preparing shelter documents.'
        SourceUrl = 'https://tools.pdf24.org/de/creator'
        EstimatedSizeMB = 350
    },
    @{
        Folder = 'VLC'
        Vendor = 'VideoLAN'
        Name = 'VLC media player'
        Version = '3.0.23'
        InstallerType = 'MSI'
        InstallerFile = 'vlc-3.0.23-win64.msi'
        SilentArgs = '/qn /norestart'
        Processes = @('vlc')
        DisplayNameRegex = '^VLC media player'
        InstallNote = 'Reliable media playback for phone, camera, training, and documentation videos.'
        SourceUrl = 'https://www.videolan.org/vlc/'
        EstimatedSizeMB = 170
    },
    @{
        Folder = 'LibreOffice'
        Vendor = 'The Document Foundation'
        Name = 'LibreOffice'
        Version = '26.2.4'
        InstallerType = 'MSI'
        InstallerFile = 'LibreOffice_26.2.4_Win_x86-64.msi'
        SilentArgs = '/qn /norestart CREATEDESKTOPLINK=0 REGISTER_ALL_MSO_TYPES=0'
        Processes = @('soffice', 'soffice.bin')
        DisplayNameRegex = '^LibreOffice'
        InstallNote = 'Office suite for forms, lists, letters, intake documents, and spreadsheet work.'
        SourceUrl = 'https://www.libreoffice.org/download/'
        EstimatedSizeMB = 900
    },
    @{
        Folder = 'Thunderbird'
        Vendor = 'Mozilla'
        Name = 'Mozilla Thunderbird'
        Version = '153.0'
        InstallerType = 'MSI'
        InstallerFile = 'Thunderbird Setup 153.0.msi'
        SilentArgs = '/qn /norestart'
        Processes = @('thunderbird')
        DisplayNameRegex = '^(Mozilla )?Thunderbird'
        InstallNote = 'Email client option when the shelter does not standardize on Outlook or Microsoft 365.'
        SourceUrl = 'https://www.thunderbird.net/'
        EstimatedSizeMB = 250
    },
    @{
        Folder = 'darktable'
        Vendor = 'darktable project'
        Name = 'darktable'
        Version = '5.6.0'
        InstallerType = 'EXE'
        InstallerFile = 'darktable-5.6.0-win64.exe'
        SilentArgs = '/S'
        Processes = @('darktable')
        DisplayNameRegex = '^darktable'
        InstallNote = 'Photo workflow and RAW development tool for better camera-based animal portraits.'
        SourceUrl = 'https://www.darktable.org/install/'
        EstimatedSizeMB = 900
    },
    @{
        Folder = 'Audacity'
        Vendor = 'Audacity Team'
        Name = 'Audacity'
        Version = '3.7.8'
        InstallerType = 'EXE'
        InstallerFile = 'audacity-win-3.7.8-64bit.exe'
        SilentArgs = '/VERYSILENT /NORESTART'
        Processes = @('audacity')
        DisplayNameRegex = '^Audacity'
        InstallNote = 'Audio editor for short clips, voice notes, simple noise cleanup, and social media material.'
        SourceUrl = 'https://www.audacityteam.org/download/'
        EstimatedSizeMB = 120
    }
)

function ConvertTo-PowerShellArrayLiteral
{
    param([string[]]$Values)

    if (-not $Values -or $Values.Count -eq 0)
    {
        return '@()'
    }

    return '@(' + (($Values | ForEach-Object { "'" + ($_ -replace "'", "''") + "'" }) -join ', ') + ')'
}

function New-InvokeScript
{
    param([hashtable]$Package)

    $processes = ConvertTo-PowerShellArrayLiteral -Values $Package.Processes
    $runner = if ($Package.InstallerType -eq 'MSI') {
        "    Start-ADTMsiProcess -Action 'Install' -FilePath '$($Package.InstallerFile)' -AdditionalArgumentList '$($Package.SilentArgs)'"
    }
    else {
        "    Start-ADTProcess -FilePath '$($Package.InstallerFile)' -ArgumentList '$($Package.SilentArgs)' -WindowStyle 'Hidden'"
    }

@"
<#
.SYNOPSIS
PSAppDeployToolkit package for $($Package.Name).

.DESCRIPTION
Installs, uninstalls, or repairs $($Package.Name) for the Tierheim application set.
Place the expected installer in the Files directory before packaging.
#>

[CmdletBinding()]
param
(
    [Parameter(Mandatory = `$false)]
    [ValidateSet('Install', 'Uninstall', 'Repair')]
    [System.String]`$DeploymentType,

    [Parameter(Mandatory = `$false)]
    [ValidateSet('Auto', 'Interactive', 'NonInteractive', 'Silent')]
    [System.String]`$DeployMode,

    [Parameter(Mandatory = `$false)]
    [System.Management.Automation.SwitchParameter]`$SuppressRebootPassThru,

    [Parameter(Mandatory = `$false)]
    [System.Management.Automation.SwitchParameter]`$TerminalServerMode,

    [Parameter(Mandatory = `$false)]
    [System.Management.Automation.SwitchParameter]`$DisableLogging
)

`$adtSession = @{
    AppVendor = '$($Package.Vendor)'
    AppName = '$($Package.Name)'
    AppVersion = '$($Package.Version)'
    AppArch = 'x64'
    AppLang = 'Multi'
    AppRevision = '01'
    AppSuccessExitCodes = @(0)
    AppRebootExitCodes = @(1641, 3010)
    AppProcessesToClose = $processes
    AppScriptVersion = '1.0.0'
    AppScriptDate = '$ScriptDate'
    AppScriptAuthor = '$Author'
    RequireAdmin = `$true
    InstallName = ''
    InstallTitle = ''
    DeployAppScriptFriendlyName = `$MyInvocation.MyCommand.Name
    DeployAppScriptParameters = `$PSBoundParameters
    DeployAppScriptVersion = '4.1.7'
}

function Install-ADTDeployment
{
    [CmdletBinding()]
    param()

    `$adtSession.InstallPhase = "Pre-`$(`$adtSession.DeploymentType)"
    `$welcomeParams = @{
        AllowDefer = `$true
        DeferTimes = 3
        CheckDiskSpace = `$true
        PersistPrompt = `$true
    }
    if (`$adtSession.AppProcessesToClose.Count -gt 0)
    {
        `$welcomeParams.Add('CloseProcesses', `$adtSession.AppProcessesToClose)
    }
    Show-ADTInstallationWelcome @welcomeParams
    Show-ADTInstallationProgress

    `$adtSession.InstallPhase = `$adtSession.DeploymentType
    `$installerPath = Join-Path -Path `$adtSession.DirFiles -ChildPath '$($Package.InstallerFile)'
    if (-not (Test-Path -LiteralPath `$installerPath -PathType Leaf))
    {
        throw "Expected installer not found: `$installerPath"
    }

$runner

    `$adtSession.InstallPhase = "Post-`$(`$adtSession.DeploymentType)"
}

function Uninstall-ADTDeployment
{
    [CmdletBinding()]
    param()

    `$adtSession.InstallPhase = "Pre-`$(`$adtSession.DeploymentType)"
    if (`$adtSession.AppProcessesToClose.Count -gt 0)
    {
        Show-ADTInstallationWelcome -CloseProcesses `$adtSession.AppProcessesToClose -CloseProcessesCountdown 60
    }
    Show-ADTInstallationProgress

    `$adtSession.InstallPhase = `$adtSession.DeploymentType
    Uninstall-ADTApplication -Name '$($Package.Name)' -NameMatch 'Contains'

    `$adtSession.InstallPhase = "Post-`$(`$adtSession.DeploymentType)"
}

function Repair-ADTDeployment
{
    [CmdletBinding()]
    param()

    `$adtSession.InstallPhase = "Pre-`$(`$adtSession.DeploymentType)"
    if (`$adtSession.AppProcessesToClose.Count -gt 0)
    {
        Show-ADTInstallationWelcome -CloseProcesses `$adtSession.AppProcessesToClose -CloseProcessesCountdown 60
    }
    Show-ADTInstallationProgress

    `$adtSession.InstallPhase = `$adtSession.DeploymentType
    Install-ADTDeployment

    `$adtSession.InstallPhase = "Post-`$(`$adtSession.DeploymentType)"
}

`$ErrorActionPreference = [System.Management.Automation.ActionPreference]::Stop
`$ProgressPreference = [System.Management.Automation.ActionPreference]::SilentlyContinue
Set-StrictMode -Version 1

try
{
    if (Test-Path -LiteralPath "`$PSScriptRoot\PSAppDeployToolkit\PSAppDeployToolkit.psd1" -PathType Leaf)
    {
        Get-ChildItem -LiteralPath "`$PSScriptRoot\PSAppDeployToolkit" -Recurse -File | Unblock-File -ErrorAction Ignore
        Import-Module -FullyQualifiedName @{ ModuleName = "`$PSScriptRoot\PSAppDeployToolkit\PSAppDeployToolkit.psd1"; Guid = '8c3c366b-8606-4576-9f2d-4051144f7ca2'; ModuleVersion = '4.1.7' } -Force
    }
    else
    {
        Import-Module -FullyQualifiedName @{ ModuleName = 'PSAppDeployToolkit'; Guid = '8c3c366b-8606-4576-9f2d-4051144f7ca2'; ModuleVersion = '4.1.7' } -Force
    }

    `$iadtParams = Get-ADTBoundParametersAndDefaultValues -Invocation `$MyInvocation
    `$adtSession = Remove-ADTHashtableNullOrEmptyValues -Hashtable `$adtSession
    `$adtSession = Open-ADTSession @adtSession @iadtParams -PassThru
}
catch
{
    `$Host.UI.WriteErrorLine((Out-String -InputObject `$_ -Width ([System.Int32]::MaxValue)))
    exit 60008
}

try
{
    Get-ChildItem -LiteralPath `$PSScriptRoot -Directory | & {
        process
        {
            if (`$_.Name -match 'PSAppDeployToolkit\..+`$')
            {
                Get-ChildItem -LiteralPath `$_.FullName -Recurse -File | Unblock-File -ErrorAction Ignore
                Import-Module -Name `$_.FullName -Force
            }
        }
    }

    & "`$(`$adtSession.DeploymentType)-ADTDeployment"
    Close-ADTSession
}
catch
{
    `$mainErrorMessage = "An unhandled error within [`$(`$MyInvocation.MyCommand.Name)] has occurred.``n`$(Resolve-ADTErrorRecord -ErrorRecord `$_)"
    Write-ADTLogEntry -Message `$mainErrorMessage -Severity 3
    Close-ADTSession -ExitCode 60001
}
"@
}

foreach ($Package in $Packages)
{
    $Target = Join-Path $PackageRoot (Join-Path $Package.Folder '1.0.0')
    $FilesDir = Join-Path $Target 'Files'
    $SupportDir = Join-Path $Target 'SupportFiles'
    New-Item -ItemType Directory -Force -Path $FilesDir, $SupportDir | Out-Null

    New-InvokeScript -Package $Package | Set-Content -LiteralPath (Join-Path $Target 'Invoke-AppDeployToolkit.ps1') -Encoding UTF8

    $manifest = [ordered]@{
        PackageName = $Package.Folder
        PackageVersion = '1.0.0'
        SoftwareVersion = $Package.Version
        Maintainer = 'Tierheim.IT'
        BuildDate = $ScriptDate
        InstallerType = $Package.InstallerType
        InstallerFile = $Package.InstallerFile
        SilentArgs = $Package.SilentArgs
        EstimatedSizeMB = $Package.EstimatedSizeMB
        Dependencies = @()
        Description = $Package.InstallNote
        DetectionScript = 'detection.ps1'
        SourceUrl = $Package.SourceUrl
        Notes = 'Place installer in Files before building/deploying. Validate silent arguments against the downloaded installer version.'
    }
    $manifest | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath (Join-Path $Target 'package.json.txt') -Encoding UTF8

    @"
`$DisplayNameRegex = '$($Package.DisplayNameRegex)'
`$MinimumVersion = [version]'$($Package.Version)'

`$registryRoots = @(
    'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*',
    'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*'
)

`$apps = foreach (`$root in `$registryRoots)
{
    Get-ItemProperty -Path `$root -ErrorAction SilentlyContinue |
        Where-Object { `$_.DisplayName -match `$DisplayNameRegex }
}

foreach (`$app in `$apps)
{
    if ([string]::IsNullOrWhiteSpace(`$app.DisplayVersion))
    {
        Write-Output "Detected `$(`$app.DisplayName) without DisplayVersion."
        exit 0
    }

    try
    {
        if ([version]`$app.DisplayVersion -ge `$MinimumVersion)
        {
            Write-Output "Detected `$(`$app.DisplayName) `$(`$app.DisplayVersion)."
            exit 0
        }
    }
    catch
    {
        Write-Output "Detected `$(`$app.DisplayName) `$(`$app.DisplayVersion)."
        exit 0
    }
}

exit 1
"@ | Set-Content -LiteralPath (Join-Path $Target 'detection.ps1') -Encoding UTF8

    @"
Place this installer here before packaging:

$($Package.InstallerFile)

Source:
$($Package.SourceUrl)

Silent install:
$($Package.SilentArgs)
"@ | Set-Content -LiteralPath (Join-Path $FilesDir 'Add Setup Files Here.txt') -Encoding UTF8
}
