param([string]$PackageRoot, [string]$SupportFiles)
$config = Get-Content -LiteralPath (Join-Path $SupportFiles 'word-default-font.config.json') -Raw | ConvertFrom-Json
$basePath = 'C:\ProgramData\Baseline.IT\WordDefaultFont'
New-Item -ItemType Directory -Force -Path $basePath | Out-Null
Copy-Item -LiteralPath (Join-Path $SupportFiles 'word-default-font.config.json') -Destination (Join-Path $basePath 'word-default-font.config.json') -Force
$scriptPath = Join-Path $basePath 'Set-WordDefaultFont.ps1'
$scriptLines = @(
    '$configPath = Join-Path $PSScriptRoot ''word-default-font.config.json''',
    '$config = Get-Content -LiteralPath $configPath -Raw | ConvertFrom-Json',
    '$markerPath = "HKCU:\SOFTWARE\Baseline.IT\$($config.MarkerName)"',
    'if ($config.RunOncePerUser -and (Test-Path -LiteralPath $markerPath)) { exit 0 }',
    '',
    '$word = $null',
    'try',
    '{',
    '    $word = New-Object -ComObject Word.Application',
    '    $word.Visible = $false',
    '    $doc = $word.Documents.Add()',
    '    $normalStyle = $doc.Styles.Item(''Normal'')',
    '    $normalStyle.Font.Name = $config.FontName',
    '    $normalStyle.Font.Size = [float]$config.FontSize',
    '    if ($config.ApplyHeadings)',
    '    {',
    '        foreach ($styleName in @(''Heading 1'', ''Heading 2'', ''Heading 3'', ''Titel'', ''Title''))',
    '        {',
    '            try',
    '            {',
    '                $style = $doc.Styles.Item($styleName)',
    '                $style.Font.Name = $config.HeadingFontName',
    '            }',
    '            catch {}',
    '        }',
    '    }',
    '    $word.NormalTemplate.Save()',
    '    $doc.Close($false)',
    '    New-Item -Path $markerPath -Force | Out-Null',
    '    New-ItemProperty -Path $markerPath -Name ''Version'' -Value ''1.0.0'' -PropertyType String -Force | Out-Null',
    '    New-ItemProperty -Path $markerPath -Name ''AppliedOn'' -Value (Get-Date -Format s) -PropertyType String -Force | Out-Null',
    '}',
    'finally',
    '{',
    '    if ($word)',
    '    {',
    '        $word.Quit()',
    '        [System.Runtime.InteropServices.Marshal]::ReleaseComObject($word) | Out-Null',
    '    }',
    '}'
)
$scriptLines | Set-Content -LiteralPath $scriptPath -Encoding UTF8
$action = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$scriptPath`""
$trigger = New-ScheduledTaskTrigger -AtLogOn
$principal = New-ScheduledTaskPrincipal -GroupId 'S-1-5-32-545' -RunLevel LeastPrivilege
Register-ScheduledTask -TaskName $config.TaskName -Action $action -Trigger $trigger -Principal $principal -Description 'Applies the configured Microsoft Word default font for each user.' -Force | Out-Null
