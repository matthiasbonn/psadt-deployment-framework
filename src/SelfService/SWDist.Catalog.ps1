#Requires -Version 5.1
<#
.SYNOPSIS
    SWDist Software-Katalog (Self-Service). Läuft im Benutzerkontext, ohne Adminrechte.
.DESCRIPTION
    Liest die lokale Katalogsicht C:\ProgramData\SWDist\State\catalog-view.json, die der Agent schreibt.
    Ein Klick legt nur einen Auftrag in C:\ProgramData\SWDist\Queue\ ab und startet den Agent-Task.
    Installiert wird ausschließlich vom Agenten (SYSTEM) über PSADT.

    Start: powershell.exe -NoProfile -STA -WindowStyle Hidden -ExecutionPolicy Bypass -File SWDist.Catalog.ps1
#>
[CmdletBinding()]
param(
    [string]$Root = (Join-Path $env:ProgramData 'SWDist'),
    [string]$TaskPath = '\SWDist\',
    [string]$TaskName = 'SWDist Agent'
)

if ([System.Threading.Thread]::CurrentThread.ApartmentState -ne 'STA') {
    Start-Process -FilePath "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe" `
        -ArgumentList @('-NoProfile', '-STA', '-WindowStyle', 'Hidden', '-ExecutionPolicy', 'Bypass', '-File', "`"$PSCommandPath`"")
    return
}

Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase

$viewFile  = Join-Path $Root 'State\catalog-view.json'
$queueDir  = Join-Path $Root 'Queue'

$statusText = @{
    Installed       = 'Installiert'
    NotInstalled    = 'Nicht installiert'
    UpdateAvailable = 'Update verfügbar'
    Failed          = 'Fehlgeschlagen'
    Requested       = 'Angefordert …'
}

[xml]$xaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Software-Katalog" Height="560" Width="820" WindowStartupLocation="CenterScreen"
        FontFamily="Segoe UI" FontSize="13" Background="#FAFAFA">
  <Grid Margin="16">
    <Grid.RowDefinitions>
      <RowDefinition Height="Auto"/>
      <RowDefinition Height="Auto"/>
      <RowDefinition Height="*"/>
      <RowDefinition Height="Auto"/>
    </Grid.RowDefinitions>
    <TextBlock Grid.Row="0" Text="Software-Katalog" FontSize="22" FontWeight="SemiBold" Margin="0,0,0,4"/>
    <DockPanel Grid.Row="1" Margin="0,8,0,8">
      <ComboBox x:Name="CategoryBox" DockPanel.Dock="Right" Width="180" Margin="8,0,0,0"/>
      <TextBox x:Name="SearchBox" Height="28" VerticalContentAlignment="Center" ToolTip="Suchen"/>
    </DockPanel>
    <ListView x:Name="List" Grid.Row="2" SelectionMode="Single">
      <ListView.View>
        <GridView>
          <GridViewColumn Header="Name" Width="220" DisplayMemberBinding="{Binding name}"/>
          <GridViewColumn Header="Version" Width="90" DisplayMemberBinding="{Binding version}"/>
          <GridViewColumn Header="Kategorie" Width="120" DisplayMemberBinding="{Binding category}"/>
          <GridViewColumn Header="Status" Width="140" DisplayMemberBinding="{Binding statusText}"/>
          <GridViewColumn Header="Beschreibung" Width="210" DisplayMemberBinding="{Binding description}"/>
        </GridView>
      </ListView.View>
    </ListView>
    <DockPanel Grid.Row="3" Margin="0,10,0,0">
      <StackPanel DockPanel.Dock="Right" Orientation="Horizontal">
        <Button x:Name="RepairButton" Content="Reparieren" Width="110" Height="30" Margin="8,0,0,0" IsEnabled="False"/>
        <Button x:Name="UninstallButton" Content="Deinstallieren" Width="110" Height="30" Margin="8,0,0,0" IsEnabled="False"/>
        <Button x:Name="InstallButton" Content="Installieren" Width="110" Height="30" Margin="8,0,0,0" IsEnabled="False"/>
      </StackPanel>
      <TextBlock x:Name="StatusBar" VerticalAlignment="Center" Foreground="#555" TextWrapping="Wrap"/>
    </DockPanel>
  </Grid>
</Window>
'@

$window = [Windows.Markup.XamlReader]::Load((New-Object System.Xml.XmlNodeReader $xaml))
$ui = @{}
foreach ($n in @('CategoryBox', 'SearchBox', 'List', 'InstallButton', 'UninstallButton', 'RepairButton', 'StatusBar')) { $ui[$n] = $window.FindName($n) }

$script:Items = @()
$script:Requested = @{}   # id -> Zeitpunkt der Anforderung, bis der Agent den Status ändert

function Read-View {
    if (-not (Test-Path -LiteralPath $viewFile)) { return $null }
    try { return ([System.IO.File]::ReadAllText($viewFile) | ConvertFrom-Json) } catch { return $null }
}

function Update-List {
    $view = Read-View
    if (-not $view) {
        $ui.StatusBar.Text = 'Noch keine Katalogdaten. Der Agent hat sich noch nicht gemeldet.'
        $ui.List.ItemsSource = $null
        return
    }
    $items = foreach ($p in @($view.packages)) {
        $status = [string]$p.status
        if ($script:Requested.ContainsKey($p.id)) {
            if ($status -ne $script:Requested[$p.id].Status -or ((Get-Date) - $script:Requested[$p.id].At).TotalMinutes -gt 30) {
                $script:Requested.Remove($p.id)
            } else { $status = 'Requested' }
        }
        $text = $statusText[$status]
        if (-not $text) { $text = $status }
        if ($p.managed) { $text = "$text (verwaltet)" }
        [pscustomobject]@{
            id = $p.id; name = $p.name; version = $p.version; category = $p.category; description = $p.description
            status = $status; statusText = $text; canInstall = [bool]$p.canInstall -and $status -ne 'Requested'
            canUninstall = [bool]$p.canUninstall -and $status -ne 'Requested'; canRepair = [bool]$p.canRepair -and $status -ne 'Requested'
        }
    }
    $script:Items = @($items | Sort-Object name)

    $selectedCategory = [string]$ui.CategoryBox.SelectedItem
    $cats = @('Alle Kategorien') + @($script:Items | ForEach-Object { $_.category } | Sort-Object -Unique)
    if (@($ui.CategoryBox.ItemsSource) -join '|' -ne $cats -join '|') {
        $ui.CategoryBox.ItemsSource = $cats
        if ($selectedCategory -and $cats -contains $selectedCategory) { $ui.CategoryBox.SelectedItem = $selectedCategory } else { $ui.CategoryBox.SelectedIndex = 0 }
    }
    Set-Filter
    $ui.StatusBar.Text = "Stand: $($view.generatedAt)"
}

function Set-Filter {
    $selectedId = $null
    if ($ui.List.SelectedItem) { $selectedId = $ui.List.SelectedItem.id }
    $q = $ui.SearchBox.Text
    $cat = [string]$ui.CategoryBox.SelectedItem
    $filtered = @($script:Items | Where-Object {
        ((-not $q) -or $_.name -like "*$q*" -or $_.description -like "*$q*") -and
        ((-not $cat) -or $cat -eq 'Alle Kategorien' -or $_.category -eq $cat)
    })
    $ui.List.ItemsSource = $filtered
    if ($selectedId) { $ui.List.SelectedItem = $filtered | Where-Object { $_.id -eq $selectedId } | Select-Object -First 1 }
    Update-Buttons
}

function Update-Buttons {
    $sel = $ui.List.SelectedItem
    $ui.InstallButton.IsEnabled   = [bool]($sel -and $sel.canInstall)
    $ui.UninstallButton.IsEnabled = [bool]($sel -and $sel.canUninstall)
    $ui.RepairButton.IsEnabled    = [bool]($sel -and $sel.canRepair)
}

function Submit-Request([string]$Action) {
    $sel = $ui.List.SelectedItem
    if (-not $sel) { return }
    $request = [pscustomobject]@{
        package     = $sel.id
        action      = $Action
        user        = "$env:USERDOMAIN\$env:USERNAME"   # nur Info; der Agent nimmt den Dateibesitzer
        requestedAt = (Get-Date).ToString('o')
    }
    try {
        $file = Join-Path $queueDir ("{0}.json" -f [guid]::NewGuid())
        [System.IO.File]::WriteAllText($file, ($request | ConvertTo-Json), (New-Object System.Text.UTF8Encoding($false)))
    } catch {
        $ui.StatusBar.Text = "Auftrag konnte nicht abgelegt werden: $($_.Exception.Message)"
        return
    }
    $script:Requested[$sel.id] = @{ At = Get-Date; Status = $sel.status }
    # Agent-Task starten. Benutzer dürfen diesen Task starten (Sicherheitsbeschreibung beim Onboarding gesetzt).
    $out = & "$env:SystemRoot\System32\schtasks.exe" /Run /TN ($TaskPath + $TaskName) 2>&1
    if ($LASTEXITCODE -ne 0) {
        $ui.StatusBar.Text = "Auftrag gespeichert. Der Agent startet beim nächsten Lauf. ($out)"
    } else {
        $ui.StatusBar.Text = "Auftrag für '$($sel.name)' übergeben. Hinweise von der Installation erscheinen gleich."
    }
    Update-List
}

$ui.SearchBox.Add_TextChanged({ Set-Filter })
$ui.CategoryBox.Add_SelectionChanged({ Set-Filter })
$ui.List.Add_SelectionChanged({ Update-Buttons })
$ui.InstallButton.Add_Click({ Submit-Request 'Install' })
$ui.UninstallButton.Add_Click({
    $r = [System.Windows.MessageBox]::Show("'$($ui.List.SelectedItem.name)' wirklich deinstallieren?", 'Software-Katalog', 'YesNo', 'Question')
    if ($r -eq 'Yes') { Submit-Request 'Uninstall' }
})
$ui.RepairButton.Add_Click({ Submit-Request 'Repair' })

# Katalogsicht alle 3 Sekunden neu lesen (der Agent aktualisiert sie während des Laufs).
$timer = New-Object System.Windows.Threading.DispatcherTimer
$timer.Interval = [TimeSpan]::FromSeconds(3)
$timer.Add_Tick({ Update-List })
$timer.Start()

Update-List
[void]$window.ShowDialog()
$timer.Stop()
