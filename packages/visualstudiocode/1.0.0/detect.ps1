$DisplayNameRegex = '^(Microsoft )?Visual Studio Code'
$registryRoots = @(
    'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*',
    'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*'
)

foreach ($root in $registryRoots)
{
    $app = Get-ItemProperty -Path $root -ErrorAction SilentlyContinue |
        Where-Object { $_.DisplayName -match $DisplayNameRegex } |
        Select-Object -First 1
    if ($app)
    {
        Write-Output "Detected $($app.DisplayName) $($app.DisplayVersion)."
        exit 0
    }
}

exit 1
