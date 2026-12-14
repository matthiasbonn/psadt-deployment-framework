@{
    RootModule        = 'SWDist.Agent.psm1'
    ModuleVersion     = '0.4.0'
    GUID              = '5b0f1d7e-6a43-4c55-9e0a-0c9d3c2b7a11'
    Author            = 'SWDist PoC'
    Description       = 'SWDist Client-Agent: Pull-basierte Softwareverteilung mit PSADT v4 über einen SMB-Share (PoC).'
    PowerShellVersion = '5.1'
    FunctionsToExport = @(
        'Invoke-SWDistAgent', 'Resolve-SWDistIdentity', 'Get-SWDistDesiredState', 'Get-SWDistActionPlan',
        'Get-SWDistRingReleaseDate', 'Test-SWDistQueueRequest', 'Get-SWDistCatalogView', 'Compare-SWDistVersion',
        'Read-SWDistJson', 'Write-SWDistJson', 'Get-SWDistFacts', 'Get-SWDistPaths'
    )
    CmdletsToExport   = @()
    VariablesToExport = @()
    AliasesToExport   = @()
}
