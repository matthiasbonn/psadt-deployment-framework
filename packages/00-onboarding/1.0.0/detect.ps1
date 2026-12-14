$registryPath = 'HKLM:\SOFTWARE\TierheimRW\PSADTAgent'
$minimumVersion = [version]'1.0.0'

if (-not (Test-Path -LiteralPath $registryPath))
{
    exit 1
}

$agent = Get-ItemProperty -LiteralPath $registryPath -ErrorAction SilentlyContinue
if (-not $agent)
{
    exit 1
}

# Das Paket schreibt die Version als "Version" (nicht "AgentVersion"); die Deinstallation setzt Enabled = 0
# und lässt den Schlüssel stehen. Installiert = Enabled 1 und Version >= Mindestversion.
if ([int]$agent.Enabled -ne 1)
{
    exit 1
}

$installedVersion = $null
if ([version]::TryParse([string]$agent.Version, [ref]$installedVersion) -and $installedVersion -ge $minimumVersion)
{
    Write-Output "Detected PSADT Agent Client Setup $($agent.Version)."
    exit 0
}

exit 1
