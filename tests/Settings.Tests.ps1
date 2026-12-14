#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.3' }
# Einstellungen ohne JSON-Handarbeit: Kategorien, Wartungsfenster, Ringe. Prüft Validierung, Verweise beim
# Umbenennen, Schutz vor dem Löschen verwendeter Kategorien und dass jede Änderung signiert wird.
BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '..\src\SWDist.Agent\SWDist.Agent.psd1') -Force
    Import-Module (Join-Path $PSScriptRoot '..\src\SWDist.Admin\SWDist.Admin.psd1') -Force
    $script:Share = Join-Path ([System.IO.Path]::GetTempPath()) ('SWDistSettingsTest_' + [guid]::NewGuid().ToString('N'))
    Initialize-SWDistRepository -Path $Share
    Set-SWDistShare -Path $Share

    function Read-Config([string]$Name) { Read-SWDistJson -Path (Join-Path $Share "Repository/Config/$Name.json") }

    # Ein Client im Register und eine Zuweisung, die die Kategorie Buchhaltung verwenden
    $script:ClientId = '0c6f0f5e-2222-4a6b-9c3d-000000000077'
    Write-SWDistJson -Path (Join-Path $Share "Inbox/register/$ClientId.json") -InputObject ([pscustomobject]@{ clientId = $ClientId; hostname = 'PC-BUERO1'; chassis = 'Desktop' })
    Get-SWDistPendingClient | Approve-SWDistClient -Ring 2 -Category Alle, Buchhaltung | Out-Null
    $dir = (New-SWDistPackage -Id notepad -Version '1.0' -CatalogCategory Werkzeuge -SkipTemplate).FullName
    Set-Content -Path (Join-Path $dir 'Source/Invoke-AppDeployToolkit.ps1') -Value '# placeholder'
    New-Item -Path (Join-Path $dir 'Source/PSAppDeployToolkit') -ItemType Directory -Force | Out-Null
    Publish-SWDistPackage -Path $dir | Out-Null
    Add-SWDistAssignment -Package notepad -Version '1.0' -Category Buchhaltung -Intent Available | Out-Null
}
AfterAll {
    InModuleScope SWDist.Admin { $script:SWDistSigningCert = $null }
    Remove-Item -LiteralPath $Share -Recurse -Force -ErrorAction SilentlyContinue
}

Describe 'Kategorien' {
    It 'Get-SWDistCategory zeigt Regel in Klartext und Verwendung' {
        $b = Get-SWDistCategory -Id Buchhaltung
        $b.Type | Should -Be 'Register'
        $b.Clients | Should -Be 1
        $b.Assignments | Should -Be 1
        (Get-SWDistCategory -Id Kiosk).Description | Should -Be 'PC-Name wie KIOSK-*'
    }
    It 'Add-SWDistCategory legt Register- und Regel-Kategorien an' {
        (Add-SWDistCategory -Id Tierpflege).Type | Should -Be 'Register'
        Add-SWDistCategory -Id Info -Type Hostname -Value 'INFO-*', 'EMPFANG-*' | Out-Null
        $rule = (Read-Config categories).categories | Where-Object id -eq 'Info' | ForEach-Object rule
        @($rule.value) | Should -Be @('INFO-*', 'EMPFANG-*')
        Add-SWDistCategory -Id Alt -Type OS -MaxBuild 19045 | Out-Null
        (Get-SWDistCategory -Id Alt).Description | Should -Be 'Windows: Build bis 19045'
    }
    It 'Add-SWDistCategory lehnt ungültige Angaben ab' {
        { Add-SWDistCategory -Id 'Büro' } | Should -Throw '*ungültig*'
        { Add-SWDistCategory -Id 'Mit Leerzeichen' } | Should -Throw '*ungültig*'
        { Add-SWDistCategory -Id Tierpflege } | Should -Throw '*existiert bereits*'
        { Add-SWDistCategory -Id X1 -Type Chassis -Value Tablet } | Should -Throw '*Laptop*'
        { Add-SWDistCategory -Id X2 -Type Hostname } | Should -Throw '*Namensmuster*'
        { Add-SWDistCategory -Id X3 -Type OS } | Should -Throw '*MinBuild*'
    }
    It 'neue Regel-Kategorie wirkt in der Vorschau' {
        Add-SWDistCategory -Id Bueros -Type Hostname -Value 'PC-BUERO*' | Out-Null
        (Get-SWDistTargetPreview -Hostname 'PC-BUERO1').Identity.Categories | Should -Contain 'Bueros'
    }
    It 'Set-SWDistCategory ändert die Regel' {
        Set-SWDistCategory -Id Bueros -Type Hostname -Value 'BUERO-*' | Out-Null
        (Get-SWDistTargetPreview -Hostname 'PC-BUERO1').Identity.Categories | Should -Not -Contain 'Bueros'
        { Set-SWDistCategory -Id GibtsNicht -Type All } | Should -Throw '*existiert nicht*'
        { Set-SWDistCategory -Id Bueros } | Should -Throw '*Nichts zu ändern*'
    }
    It 'Set-SWDistCategory -NewId stellt Zuweisungen, Clients und Standardkategorien mit um' {
        Set-SWDistCategory -Id Buchhaltung -NewId Buero | Out-Null
        $ids = (Read-Config categories).categories.id
        $ids | Should -Contain 'Buero'
        $ids | Should -Not -Contain 'Buchhaltung'
        (Get-SWDistAssignment -Package notepad).category | Should -Be 'Buero'
        (Get-SWDistClient -Hostname 'PC-BUERO1').categories | Should -Contain 'Buero'
        (Get-SWDistClient -Hostname 'PC-BUERO1').categories | Should -Not -Contain 'Buchhaltung'
        ((Get-SWDistTargetPreview -Hostname 'PC-BUERO1' -Date (Get-Date).AddDays(8)).Desired | Where-Object Id -eq 'notepad') | Should -Not -BeNullOrEmpty   # Ring 2: 7 Tage

        Set-SWDistCategory -Id Alle -NewId Jeder | Out-Null
        (Read-Config clients).defaults.categories | Should -Be @('Jeder')
        Set-SWDistCategory -Id Jeder -NewId Alle | Out-Null
        { Set-SWDistCategory -Id Buero -NewId Tierpflege } | Should -Throw '*existiert bereits*'
    }
    It 'Remove-SWDistCategory verweigert verwendete Kategorien und nennt die Verwendung' {
        { Remove-SWDistCategory -Id Buero } | Should -Throw '*Zuweisung notepad 1.0*Client PC-BUERO1*'
        { Remove-SWDistCategory -Id Alle } | Should -Throw '*Standardkategorie*'
        Remove-SWDistCategory -Id Marketing
        (Read-Config categories).categories.id | Should -Not -Contain 'Marketing'
        { Remove-SWDistCategory -Id Marketing } | Should -Throw '*existiert nicht*'
    }
}

Describe 'Wartungsfenster' {
    It 'Get-SWDistMaintenanceWindow nummeriert und beschreibt die Vorlage' {
        $w = @(Get-SWDistMaintenanceWindow)
        $w.Count | Should -Be 3
        $w[0].Description | Should -Be 'Mo, Di, Mi, Do, Fr 12:00 bis 13:00'
        $w[2].Description | Should -Be 'Sa, So 00:00 bis 23:59'
    }
    It 'Add-SWDistMaintenanceWindow versteht deutsche Tage und Gruppen' {
        Add-SWDistMaintenanceWindow -Days Montag, Donnerstag -Start '07:00' -End '08:00' | Out-Null
        Add-SWDistMaintenanceWindow -Days Täglich -Start '22:00' -End '05:00' | Out-Null
        $w = @(Get-SWDistMaintenanceWindow)
        $w.Count | Should -Be 5
        @($w[3].Days) | Should -Be @('Monday', 'Thursday')
        $w[4].Description | Should -Be 'täglich 22:00 bis 05:00 (über Mitternacht)'
        @(@((Read-Config framework).maintenanceWindows)[3].days) | Should -Be @('Monday', 'Thursday')
    }
    It 'neues Fenster wirkt in der Agent-Logik (-At)' {
        (Get-SWDistMaintenanceWindow -At '2026-12-17 07:30').InMaintenanceWindow | Should -BeTrue    # Donnerstag
        (Get-SWDistMaintenanceWindow -At '2026-12-16 07:30').InMaintenanceWindow | Should -BeFalse   # Mittwoch
        (Get-SWDistMaintenanceWindow -At '2026-12-16 03:00').InMaintenanceWindow | Should -BeTrue    # Nachtfenster
    }
    It 'Add-SWDistMaintenanceWindow lehnt ungültige Angaben ab' {
        { Add-SWDistMaintenanceWindow -Days Werktage -Start '7:00' -End '08:00' } | Should -Throw '*HH:mm*'
        { Add-SWDistMaintenanceWindow -Days Werktage -Start '12:00' -End '24:00' } | Should -Throw '*HH:mm*'
        { Add-SWDistMaintenanceWindow -Days Feiertag -Start '12:00' -End '13:00' } | Should -Throw '*Unbekannter Tag*'
        { Add-SWDistMaintenanceWindow -Days Werktage -Start '12:00' -End '12:00' } | Should -Throw '*gleich*'
        { Add-SWDistMaintenanceWindow -Days Werktags -Start '12:00' -End '13:00' } | Should -Throw '*gibt es schon*'
    }
    It 'Remove-SWDistMaintenanceWindow entfernt per Nummer und schützt das letzte Fenster' {
        Remove-SWDistMaintenanceWindow -Number 4, 5 | Out-Null
        @(Get-SWDistMaintenanceWindow).Count | Should -Be 3
        { Remove-SWDistMaintenanceWindow -Number 9 } | Should -Throw '*gibt es nicht*'
        { Remove-SWDistMaintenanceWindow -Number 1, 2, 3 } | Should -Throw '*kein Wartungsfenster mehr*'
        @(Get-SWDistMaintenanceWindow).Count | Should -Be 3
        # Andere Einstellungen in framework.json bleiben erhalten
        (Read-Config framework).reboot.delayMinutes | Should -Be 5
    }
}

Describe 'Ringe' {
    It 'Get-SWDistRing zeigt Verzögerung, Standard und Anzahl Clients' {
        $r = @(Get-SWDistRing)
        $r.Count | Should -Be 4
        ($r | Where-Object Id -eq 2).Default | Should -BeTrue
        ($r | Where-Object Id -eq 2).Clients | Should -Be 1
        ($r | Where-Object Id -eq 3).Description | Should -Match 'ausdrücklicher Freigabe'
    }
    It 'Set-SWDistRing ändert Verzögerung, Name und Standard' {
        Set-SWDistRing -Id 2 -DelayDays 3 -Name 'Alle Arbeitsplätze' | Out-Null
        $r2 = (Read-Config rings).rings | Where-Object id -eq 2
        $r2.delayDays | Should -Be 3
        $r2.name | Should -Be 'Alle Arbeitsplätze'
        Add-SWDistAssignment -Package notepad -Version '1.0' -Category Alle -Intent Required -PublishedAt '2026-12-14' | Out-Null
        @((Get-SWDistTargetPreview -Hostname 'PC-BUERO1' -Date '2026-12-17').Desired | Where-Object { $_.Id -eq 'notepad' -and $_.Intent -eq 'Required' }).Count | Should -Be 1

        Set-SWDistRing -Id 1 -Default | Out-Null
        (Read-Config rings).defaultRing | Should -Be 1
        (Read-Config clients).defaults.ring | Should -Be 1
        Set-SWDistRing -Id 1 -ManualOnly -WarningAction SilentlyContinue | Out-Null
        ((Read-Config rings).rings | Where-Object id -eq 1).delayDays | Should -BeNullOrEmpty
        { Set-SWDistRing -Id 1 -DelayDays 2 -ManualOnly } | Should -Throw '*schließen sich aus*'
        { Set-SWDistRing -Id 7 -DelayDays 1 } | Should -Throw '*existiert nicht*'
    }
}

Describe 'Sicherung und Signierung' {
    It 'jede Änderung landet in Admin\History' {
        @(Get-ChildItem (Join-Path $Share 'Admin/History') -Filter 'categories_*.json').Count | Should -BeGreaterThan 3
        @(Get-ChildItem (Join-Path $Share 'Admin/History') -Filter 'framework_*.json').Count | Should -BeGreaterThan 2
    }
    It 'mit eingeschalteter Signierung bleiben alle Dateien gültig signiert' {
        $rsa = [System.Security.Cryptography.RSA]::Create(2048)
        $req = New-Object System.Security.Cryptography.X509Certificates.CertificateRequest -ArgumentList 'CN=SWDist Settings Test', $rsa,
            ([System.Security.Cryptography.HashAlgorithmName]::SHA256), ([System.Security.Cryptography.RSASignaturePadding]::Pkcs1)
        $cert = $req.CreateSelfSigned([datetimeoffset]::Now.AddDays(-1), [datetimeoffset]::Now.AddYears(1))
        Set-SWDistSigningCertificate -Certificate $cert | Out-Null
        Enable-SWDistSigning -Thumbprint $cert.Thumbprint 6>$null
        Add-SWDistCategory -Id Signiert | Out-Null
        Add-SWDistMaintenanceWindow -Days Sonntag -Start '06:00' -End '07:00' | Out-Null
        Set-SWDistRing -Id 0 -Name 'Test-PC' | Out-Null
        Set-SWDistCategory -Id Signiert -NewId Signiert2 | Out-Null
        @(Test-SWDistRepositorySignature | Where-Object { -not $_.Valid }).Count | Should -Be 0
    }
}
