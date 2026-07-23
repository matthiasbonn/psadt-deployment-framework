$DisplayNameRegex = '^(Mozilla )?Thunderbird'
$MinimumVersion = [version]'153.0'

$registryRoots = @(
    'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*',
    'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*'
)

$apps = foreach ($root in $registryRoots)
{
    Get-ItemProperty -Path $root -ErrorAction SilentlyContinue |
        Where-Object { $_.DisplayName -match $DisplayNameRegex }
}

foreach ($app in $apps)
{
    if ([string]::IsNullOrWhiteSpace($app.DisplayVersion))
    {
        Write-Output "Detected $($app.DisplayName) without DisplayVersion."
        exit 0
    }

    try
    {
        if ([version]$app.DisplayVersion -ge $MinimumVersion)
        {
            Write-Output "Detected $($app.DisplayName) $($app.DisplayVersion)."
            exit 0
        }
    }
    catch
    {
        Write-Output "Detected $($app.DisplayName) $($app.DisplayVersion)."
        exit 0
    }
}

exit 1
