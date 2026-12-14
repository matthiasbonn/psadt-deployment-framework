#Requires -Version 5.1
# SWDist.Agent - lädt alle Teilskripte. Private Funktionen bleiben im Modul, damit Admin-Modul und Tests sie nutzen können.
foreach ($folder in @('Private', 'Public')) {
    foreach ($file in (Get-ChildItem -Path (Join-Path $PSScriptRoot $folder) -Filter '*.ps1' -File | Sort-Object Name)) {
        . $file.FullName
    }
}
Export-ModuleMember -Function @(
    'Invoke-SWDistAgent',
    # Reine Logik, exportiert für Admin-Vorschau und Tests
    'Resolve-SWDistIdentity', 'Get-SWDistDesiredState', 'Get-SWDistActionPlan', 'Get-SWDistRingReleaseDate',
    'Test-SWDistQueueRequest', 'Get-SWDistCatalogView', 'Compare-SWDistVersion', 'Read-SWDistJson', 'Write-SWDistJson',
    'Get-SWDistFacts', 'Get-SWDistPaths'
)
