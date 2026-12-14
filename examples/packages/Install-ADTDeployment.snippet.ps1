<#
    SWDist-Konvention für Invoke-AppDeployToolkit.ps1 (PSADT 4.1.x)
    ---------------------------------------------------------------
    Das Paket bleibt ein Standard-PSADT-Paket. Zwei kleine Ergänzungen:

    1) Deadline: Ist die Deadline einer Zuweisung abgelaufen, setzt der Agent die
       Umgebungsvariable SWDIST_NODEFER=1. Das Paket lässt dann kein Verschieben mehr zu.
       Manuell oder über Intune gestartet, ist die Variable nicht gesetzt: Verhalten wie gewohnt.

    2) DeployMode wird nicht im Skript gesetzt. Der Agent übergibt -DeployMode
       (Pflicht: Auto aus package.json, Self-Service: Interactive).
#>

# --- in function Install-ADTDeployment, direkt nach der Definition von $saiwParams einfügen ---
if ($env:SWDIST_NODEFER -eq '1')
{
    $saiwParams.Remove('AllowDefer')
    $saiwParams.Remove('DeferTimes')
    Write-ADTLogEntry -Message 'SWDist: Deadline abgelaufen, Verschieben deaktiviert.'
}

# --- Beispiel Installationsteil für 7-Zip (MSI liegt in Files\) ---
# Install-ADTDeployment, Abschnitt "Installation":
#   Start-ADTMsiProcess -Action Install -FilePath '7z2409-x64.msi'
# Uninstall-ADTDeployment, Abschnitt "Uninstallation":
#   Uninstall-ADTApplication -Name '7-Zip' -ApplicationType MSI
