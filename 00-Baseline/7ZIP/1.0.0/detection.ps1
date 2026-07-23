$displayNameRegex = '^7-Zip'
$minimumVersion = [version]'25.01'
$registryRoots = @(
    'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*',
    'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*'
)

foreach ($root in $registryRoots)
{
    $app = Get-ItemProperty -Path $root -ErrorAction SilentlyContinue |
        Where-Object { $_.DisplayName -match $displayNameRegex } |
        Select-Object -First 1

    if ($app)
    {
        $installedVersion = $null
        if ([version]::TryParse([string]$app.DisplayVersion, [ref]$installedVersion) -and $installedVersion -ge $minimumVersion)
        {
            Write-Output "Detected $($app.DisplayName) $($app.DisplayVersion)."
            exit 0
        }
    }
}

exit 1
