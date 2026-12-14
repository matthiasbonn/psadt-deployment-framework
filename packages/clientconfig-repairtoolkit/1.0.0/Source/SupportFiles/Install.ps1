param([string]$PackageRoot, [string]$SupportFiles)
$base = 'C:\ProgramData\Baseline.IT\RepairToolkit'
New-Item -ItemType Directory -Force -Path $base | Out-Null
@(
    'ipconfig /flushdns',
    'netsh winsock reset',
    'netsh int ip reset'
) | Set-Content -LiteralPath (Join-Path $base 'Reset-Network.cmd') -Encoding ASCII
@(
    'net stop spooler',
    'del /Q /F "%windir%\System32\spool\PRINTERS\*.*"',
    'net start spooler'
) | Set-Content -LiteralPath (Join-Path $base 'Reset-PrintSpooler.cmd') -Encoding ASCII
@(
    'net stop wuauserv',
    'net stop bits',
    'ren %windir%\SoftwareDistribution SoftwareDistribution.old',
    'net start bits',
    'net start wuauserv'
) | Set-Content -LiteralPath (Join-Path $base 'Reset-WindowsUpdate.cmd') -Encoding ASCII
