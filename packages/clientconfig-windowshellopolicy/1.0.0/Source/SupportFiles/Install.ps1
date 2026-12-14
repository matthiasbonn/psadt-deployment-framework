param([string]$PackageRoot, [string]$SupportFiles)
$config = Get-Content -LiteralPath (Join-Path $SupportFiles 'windows-hello-policy.config.json') -Raw | ConvertFrom-Json
$passport = 'HKLM:\SOFTWARE\Policies\Microsoft\PassportForWork'
$pin = Join-Path $passport 'PINComplexity'
New-Item -Path $passport -Force | Out-Null
New-Item -Path $pin -Force | Out-Null
New-ItemProperty -Path $passport -Name 'Enabled' -Value ([int]$config.Enabled) -PropertyType DWord -Force | Out-Null
New-ItemProperty -Path $passport -Name 'RequireSecurityDevice' -Value ([int]$config.RequireSecurityDevice) -PropertyType DWord -Force | Out-Null
New-ItemProperty -Path $passport -Name 'UseBiometrics' -Value ([int]$config.UseBiometrics) -PropertyType DWord -Force | Out-Null
New-ItemProperty -Path $pin -Name 'MinimumPINLength' -Value ([int]$config.MinimumPINLength) -PropertyType DWord -Force | Out-Null
New-ItemProperty -Path $pin -Name 'MaximumPINLength' -Value ([int]$config.MaximumPINLength) -PropertyType DWord -Force | Out-Null
