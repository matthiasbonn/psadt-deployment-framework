param([string]$PackageRoot, [string]$SupportFiles)
$config = Get-Content -LiteralPath (Join-Path $SupportFiles 'browser-extensions.config.json') -Raw | ConvertFrom-Json
$edgePath = 'HKLM:\SOFTWARE\Policies\Microsoft\Edge\ExtensionInstallForcelist'
$chromePath = 'HKLM:\SOFTWARE\Policies\Google\Chrome\ExtensionInstallForcelist'
foreach ($item in @(@{ Path = $edgePath; Values = @($config.Edge.ExtensionInstallForcelist) }, @{ Path = $chromePath; Values = @($config.Chrome.ExtensionInstallForcelist) }))
{
    Remove-Item -Path $item.Path -Recurse -Force -ErrorAction SilentlyContinue
    New-Item -Path $item.Path -Force | Out-Null
    $index = 1
    foreach ($value in $item.Values)
    {
        if (-not [string]::IsNullOrWhiteSpace($value))
        {
            New-ItemProperty -Path $item.Path -Name ([string]$index) -Value $value -PropertyType String -Force | Out-Null
            $index++
        }
    }
}
foreach ($firefoxRoot in @("$env:ProgramFiles\Mozilla Firefox", "${env:ProgramFiles(x86)}\Mozilla Firefox"))
{
    if ([string]::IsNullOrWhiteSpace($firefoxRoot)) { continue }
    $distribution = Join-Path $firefoxRoot 'distribution'
    New-Item -ItemType Directory -Force -Path $distribution | Out-Null
    $policyFile = Join-Path $distribution 'policies.json'
    $current = @{ policies = @{} }
    if (Test-Path -LiteralPath $policyFile -PathType Leaf)
    {
        try
        {
            $currentObject = Get-Content -LiteralPath $policyFile -Raw | ConvertFrom-Json
            $current = @{ policies = @{} }
            foreach ($property in $currentObject.policies.PSObject.Properties)
            {
                $current.policies[$property.Name] = $property.Value
            }
        }
        catch
        {
            $current = @{ policies = @{} }
        }
    }
    $current.policies['ExtensionSettings'] = $config.Firefox.ExtensionSettings
    $current | ConvertTo-Json -Depth 10 | Set-Content -LiteralPath $policyFile -Encoding UTF8
}
