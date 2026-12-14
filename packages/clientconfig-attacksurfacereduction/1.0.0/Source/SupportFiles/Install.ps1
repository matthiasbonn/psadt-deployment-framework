param([string]$PackageRoot, [string]$SupportFiles)
$config = Get-Content -LiteralPath (Join-Path $SupportFiles 'asr-rules.config.json') -Raw | ConvertFrom-Json
$actionMap = @{ Disabled = 0; Enabled = 1; AuditMode = 2; Warn = 6 }
$action = $actionMap[$config.Action]
if ($null -eq $action) { throw "Unsupported ASR action: $($config.Action)" }
$ids = @($config.Rules | ForEach-Object { $_.Id })
$actions = @($ids | ForEach-Object { $action })
Set-MpPreference -AttackSurfaceReductionRules_Ids $ids -AttackSurfaceReductionRules_Actions $actions
New-Item -ItemType Directory -Force -Path 'C:\ProgramData\Baseline.IT\ASR' | Out-Null
$config | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath 'C:\ProgramData\Baseline.IT\ASR\applied-rules.json' -Encoding UTF8
