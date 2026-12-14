# Detection (SWDist): Uninstall-Eintrag mit Mindestversion. Exit 0 = installiert, sonst 1.
# $minimumVersion setzt New-SWDistPackageVersion beim Anlegen einer festen Version.
# $null heißt "nur Vorhandensein": Publish-SWDistPackage lehnt solche Pakete ab.
$displayNameRegex = '^(Microsoft )?Visual Studio Code'
$minimumVersion = $null   # SWDIST:MINIMUMVERSION

function ConvertTo-DetectVersion([string]$Text) {
    $m = [regex]::Match([string]$Text, '^\d+(\.\d+){0,3}')
    if (-not $m.Success) { return $null }
    $v = $m.Value; if ($v -notmatch '\.') { $v += '.0' }
    return [version]$v
}

$registryRoots = @(
    'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*',
    'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*'
)
foreach ($root in $registryRoots) {
    foreach ($app in (Get-ItemProperty -Path $root -ErrorAction SilentlyContinue | Where-Object { $_.DisplayName -match $displayNameRegex })) {
        if ($null -eq $minimumVersion) { Write-Output "Detected $($app.DisplayName) $($app.DisplayVersion)."; exit 0 }
        $installed = ConvertTo-DetectVersion $app.DisplayVersion
        if ($installed -and $installed -ge (ConvertTo-DetectVersion $minimumVersion)) {
            Write-Output "Detected $($app.DisplayName) $($app.DisplayVersion) (>= $minimumVersion)."
            exit 0
        }
    }
}
exit 1
