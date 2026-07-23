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

$installedVersion = $null
if ([version]::TryParse([string]$agent.AgentVersion, [ref]$installedVersion) -and $installedVersion -ge $minimumVersion)
{
    Write-Output "Detected PSADT Agent Client Setup $($agent.AgentVersion)."
    exit 0
}

exit 1
