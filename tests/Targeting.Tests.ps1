#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.3' }
BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '..\src\SWDist.Agent\SWDist.Agent.psd1') -Force
    $configDir = Join-Path $PSScriptRoot '..\share-template\Repository\Config'

    function New-TestJson([string]$Json) { return ($Json | ConvertFrom-Json) }

    $script:Rings = Read-SWDistJson -Path (Join-Path $configDir 'rings.json')
    $script:Categories = Read-SWDistJson -Path (Join-Path $configDir 'categories.json')
    $script:Clients = New-TestJson @'
{
  "defaults": { "ring": 2, "categories": ["Alle"] },
  "clients": [
    { "clientId": "11111111-aaaa-4aaa-8aaa-000000000001", "hostname": "PC-ADMIN01", "ring": 0, "categories": ["Alle", "Admin"] },
    { "clientId": "11111111-aaaa-4aaa-8aaa-000000000002", "hostname": "PC-0142",    "ring": 1, "categories": ["Alle", "Buchhaltung", "Gibtsnicht"] }
  ]
}
'@
    function New-Facts([string]$ClientId, [string]$Hostname = 'PC-X', [string]$Chassis = 'Desktop', [int]$Build = 19045, [hashtable]$Tags = @{}) {
        [pscustomobject]@{ ClientId = $ClientId; Hostname = $Hostname; Chassis = $Chassis; Manufacturer = 'Dell'; Model = 'Latitude 5440'
            OsCaption = 'Microsoft Windows 11 Pro'; OsBuild = $Build; Is64Bit = $true; Tags = $Tags }
    }
}

Describe 'Compare-SWDistVersion' {
    It 'vergleicht numerisch statt alphabetisch' {
        Compare-SWDistVersion '24.10' '24.9' | Should -Be 1
        Compare-SWDistVersion '3.0.4' '3.0.10' | Should -Be -1
        Compare-SWDistVersion '24.09' '24.9' | Should -Be 0
    }
    It 'berücksichtigt die Paketrevision bei gleicher Version' {
        Compare-SWDistVersion '24.09' '24.09' 2 1 | Should -Be 1
    }
    It 'ignoriert Suffixe' {
        Compare-SWDistVersion '2.4.1-beta' '2.4.1' | Should -Be 0
    }
}

Describe 'Resolve-SWDistIdentity' {
    It 'nimmt Ring und Kategorien aus dem Client-Register' {
        $id = Resolve-SWDistIdentity -Facts (New-Facts '11111111-aaaa-4aaa-8aaa-000000000001' 'PC-ADMIN01') -Clients $Clients -Categories $Categories -Rings $Rings
        $id.Registered | Should -BeTrue
        $id.Ring | Should -Be 0
        $id.Categories | Should -Contain 'Admin'
        $id.Categories | Should -Contain 'Alle'
    }
    It 'ignoriert unbekannte Register-Kategorien' {
        $id = Resolve-SWDistIdentity -Facts (New-Facts '11111111-aaaa-4aaa-8aaa-000000000002') -Clients $Clients -Categories $Categories -Rings $Rings
        $id.Categories | Should -Not -Contain 'Gibtsnicht'
        $id.Categories | Should -Contain 'Buchhaltung'
    }
    It 'ergänzt regelbasierte Kategorien (Chassis, Hostname, OS, Tag)' {
        $facts = New-Facts 'unbekannt' 'KIOSK-01' 'Laptop' 22631 @{ Werkstatt = '1' }
        $id = Resolve-SWDistIdentity -Facts $facts -Clients $Clients -Categories $Categories -Rings $Rings
        $id.Categories | Should -Contain 'Notebooks'
        $id.Categories | Should -Contain 'Kiosk'
        $id.Categories | Should -Contain 'Win11'
        $id.Categories | Should -Contain 'Werkstatt'
        $id.Categories | Should -Not -Contain 'Buchhaltung'
    }
    It 'gibt unbekannten Clients die Defaults' {
        $id = Resolve-SWDistIdentity -Facts (New-Facts 'unbekannt' 'PC-NEU' 'Desktop' 19045) -Clients $Clients -Categories $Categories -Rings $Rings
        $id.Registered | Should -BeFalse
        $id.Ring | Should -Be 2
        $id.Categories | Should -Be @('Alle')
    }
    It 'nutzt den lokalen Ring-Tag, wenn der Client nicht im Register steht' {
        $id = Resolve-SWDistIdentity -Facts (New-Facts 'unbekannt' -Tags @{ Ring = '1' }) -Clients $Clients -Categories $Categories -Rings $Rings
        $id.Ring | Should -Be 1
    }
    It 'Register-Ring schlägt lokalen Tag' {
        $id = Resolve-SWDistIdentity -Facts (New-Facts '11111111-aaaa-4aaa-8aaa-000000000001' -Tags @{ Ring = '3' }) -Clients $Clients -Categories $Categories -Rings $Rings
        $id.Ring | Should -Be 0
    }
    It 'strikter Modus: leere defaults.categories => keine Kategorien für unbekannte Clients' {
        $strict = New-TestJson '{ "defaults": { "ring": 2, "categories": [] }, "clients": [] }'
        $id = Resolve-SWDistIdentity -Facts (New-Facts 'unbekannt' 'KIOSK-01' 'Laptop') -Clients $strict -Categories $Categories -Rings $Rings
        $id.Categories.Count | Should -Be 0
    }
}

Describe 'Ring-Freigabe' {
    BeforeAll {
        $script:A = New-TestJson '{ "package": "7zip", "version": "24.09", "revision": 1, "category": "Alle", "intent": "Required", "publishedAt": "2026-12-01" }'
    }
    It 'Ring 0 sofort, Ring 2 nach 7 Tagen' {
        (Get-SWDistRingReleaseDate -Assignment $A -Ring 0 -Rings $Rings).Date | Should -Be ([datetime]'2026-12-01')
        (Get-SWDistRingReleaseDate -Assignment $A -Ring 2 -Rings $Rings).Date | Should -Be ([datetime]'2026-12-08')
    }
    It 'Ring mit delayDays null wird nie automatisch freigegeben' {
        Get-SWDistRingReleaseDate -Assignment $A -Ring 3 -Rings $Rings | Should -BeNullOrEmpty
    }
    It 'ringOverrides gewinnt (auch für manuelle Ringe)' {
        $o = New-TestJson '{ "package": "7zip", "version": "24.09", "category": "Alle", "intent": "Required", "publishedAt": "2026-12-01", "ringOverrides": { "3": "2027-01-10" } }'
        (Get-SWDistRingReleaseDate -Assignment $o -Ring 3 -Rings $Rings).Date | Should -Be ([datetime]'2027-01-10')
    }
}

Describe 'Get-SWDistDesiredState' {
    BeforeAll {
        $script:Assignments = New-TestJson @'
{
  "assignments": [
    { "package": "7zip", "version": "24.08", "revision": 1, "category": "Alle", "intent": "Required", "publishedAt": "2026-10-01" },
    { "package": "7zip", "version": "24.09", "revision": 1, "category": "Alle", "intent": "Required", "publishedAt": "2026-12-10", "deadline": "2026-12-20T18:00" },
    { "package": "gimp", "version": "3.0.4", "revision": 1, "category": "Marketing", "intent": "Available", "publishedAt": "2026-12-01" },
    { "package": "winrar", "category": "Alle", "intent": "Uninstall", "publishedAt": "2026-12-10" },
    { "package": "putty", "version": "0.81", "revision": 1, "category": "Alle", "intent": "Required", "publishedAt": "2026-11-01" },
    { "package": "putty", "category": "Alle", "intent": "Uninstall", "publishedAt": "2026-12-10" },
    { "package": "ccleaner", "category": "Alle", "intent": "Uninstall", "publishedAt": "2026-12-10", "halted": true },
    { "package": "anydesk", "category": "Alle", "intent": "Uninstall", "publishedAt": "2026-12-10", "immediate": true },
    { "package": "teamv-alt", "category": "Alle", "intent": "Uninstall", "publishedAt": "2026-12-10", "immediate": true, "halted": true },
    { "package": "altlast", "category": "Alle", "intent": "Uninstall" },
    { "package": "teamviewer", "version": "15.0", "category": "Alle", "intent": "Required", "publishedAt": "2026-12-01" },
    { "package": "teamviewer", "category": "Kiosk", "intent": "Excluded" },
    { "package": "notepadpp", "version": "8.7", "category": "Alle", "intent": "Available", "publishedAt": "2026-12-01" },
    { "package": "notepadpp", "version": "8.6", "category": "Buchhaltung", "intent": "Required", "publishedAt": "2026-12-01" },
    { "package": "firefox", "version": "133.0", "category": "Alle", "intent": "Required", "publishedAt": "2026-12-01", "halted": true },
    { "package": "firefox", "version": "132.0", "category": "Alle", "intent": "Required", "publishedAt": "2026-11-01" },
    { "package": "..\\..\\evil", "version": "1.0", "category": "Alle", "intent": "Required", "publishedAt": "2026-01-01" }
  ]
}
'@
        function Get-Desired($Ring, $Categories, $Now) {
            $identity = [pscustomobject]@{ Ring = $Ring; Categories = $Categories }
            return Get-SWDistDesiredState -Assignments $Assignments -Identity $identity -Rings $Rings -Now ([datetime]$Now)
        }
    }
    It 'Ring 0 bekommt die neue Version sofort' {
        $d = Get-Desired 0 @('Alle') '2026-12-10T09:00'
        ($d | Where-Object Id -eq '7zip').Version | Should -Be '24.09'
        ($d | Where-Object Id -eq '7zip').Deadline | Should -Be ([datetime]'2026-12-20T18:00')
    }
    It 'Ring 2 behält die Vorversion, bis die neue freigegeben ist' {
        (Get-Desired 2 @('Alle') '2026-12-12' | Where-Object Id -eq '7zip').Version | Should -Be '24.08'
        (Get-Desired 2 @('Alle') '2026-12-17' | Where-Object Id -eq '7zip').Version | Should -Be '24.09'
    }
    It 'Excluded schlägt Required' {
        (Get-Desired 0 @('Alle', 'Kiosk') '2026-12-12' | Where-Object Id -eq 'teamviewer').Intent | Should -Be 'Excluded'
    }
    It 'Uninstall ohne Version wird übernommen, sobald der Ring freigegeben ist' {
        $w = Get-Desired 0 @('Alle') '2026-12-10' | Where-Object Id -eq 'winrar'
        $w.Intent | Should -Be 'Uninstall'
        $w.Version | Should -BeNullOrEmpty
        $w.Reason | Should -Match 'Ring 0 freigegeben'
    }
    It 'Uninstall läuft über die Ringe: Ring 2 erst nach delayDays' {
        (Get-Desired 2 @('Alle') '2026-12-12' | Where-Object Id -eq 'winrar') | Should -BeNullOrEmpty
        (Get-Desired 2 @('Alle') '2026-12-17' | Where-Object Id -eq 'winrar').Intent | Should -Be 'Uninstall'
    }
    It 'bis zur Uninstall-Freigabe gilt die bisherige Required-Zuweisung weiter' {
        (Get-Desired 2 @('Alle') '2026-12-12' | Where-Object Id -eq 'putty').Intent | Should -Be 'Required'
        (Get-Desired 0 @('Alle') '2026-12-12' | Where-Object Id -eq 'putty').Intent | Should -Be 'Uninstall'
        (Get-Desired 2 @('Alle') '2026-12-17' | Where-Object Id -eq 'putty').Intent | Should -Be 'Uninstall'
    }
    It 'Ring 3 (manuell) deinstalliert nur mit Override' {
        (Get-Desired 3 @('Alle') '2027-06-01' | Where-Object Id -eq 'winrar') | Should -BeNullOrEmpty
    }
    It 'Notbremse (halted) stoppt eine Deinstallation' {
        (Get-Desired 0 @('Alle') '2026-12-12' | Where-Object Id -eq 'ccleaner') | Should -BeNullOrEmpty
    }
    It 'immediate gibt eine Deinstallation sofort für alle Ringe frei, halted gilt trotzdem' {
        (Get-Desired 3 @('Alle') '2026-12-10' | Where-Object Id -eq 'anydesk').Intent | Should -Be 'Uninstall'
        (Get-Desired 3 @('Alle') '2026-12-10' | Where-Object Id -eq 'teamv-alt') | Should -BeNullOrEmpty
    }
    It 'Uninstall ohne publishedAt wird nie freigegeben (Admin-Modul setzt es immer)' {
        (Get-Desired 0 @('Alle') '2027-06-01' | Where-Object Id -eq 'altlast') | Should -BeNullOrEmpty
    }
    It 'Required schlägt Available, auch bei höherer Available-Version' {
        $n = Get-Desired 0 @('Alle', 'Buchhaltung') '2026-12-12' | Where-Object Id -eq 'notepadpp'
        $n.Intent | Should -Be 'Required'
        $n.Version | Should -Be '8.6'
    }
    It 'Available nur für passende Kategorie' {
        (Get-Desired 0 @('Alle') '2026-12-12' | Where-Object Id -eq 'gimp') | Should -BeNullOrEmpty
        (Get-Desired 0 @('Alle', 'Marketing') '2026-12-12' | Where-Object Id -eq 'gimp').Intent | Should -Be 'Available'
    }
    It 'halted hält die neue Version an, die Vorversion bleibt' {
        (Get-Desired 0 @('Alle') '2026-12-12' | Where-Object Id -eq 'firefox').Version | Should -Be '132.0'
    }
    It 'verwirft ungültige Paket-IDs' {
        (Get-Desired 0 @('Alle') '2026-12-12' | Where-Object Id -like '*evil*') | Should -BeNullOrEmpty
    }
    It 'Ring 3 (manuell) bekommt nichts ohne Override' {
        (Get-Desired 3 @('Alle') '2027-06-01' | Where-Object Id -eq '7zip') | Should -BeNullOrEmpty
    }
}
