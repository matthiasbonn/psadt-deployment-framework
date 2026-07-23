param([string]$PackageRoot, [string]$SupportFiles)
$out = 'C:\ProgramData\Baseline.IT\DeploymentEvidence'
New-Item -ItemType Directory -Force -Path $out | Out-Null
$markers = Get-ChildItem 'HKLM:\SOFTWARE\Baseline.IT' -ErrorAction SilentlyContinue | ForEach-Object {
    $props = Get-ItemProperty -Path $_.PSPath
    [pscustomobject]@{ Package = $_.PSChildName; Version = $props.Version; AppliedOn = $props.AppliedOn }
}
$evidence = [ordered]@{
    ComputerName = $env:COMPUTERNAME
    GeneratedOn = Get-Date -Format s
    Packages = @($markers)
}
$evidence | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath (Join-Path $out 'deployment-evidence.json') -Encoding UTF8
