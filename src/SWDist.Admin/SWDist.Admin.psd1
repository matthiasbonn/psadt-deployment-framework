@{
    RootModule        = 'SWDist.Admin.psm1'
    ModuleVersion     = '0.5.1'
    GUID              = 'c4e8a2f1-3b6d-4f1e-9a7c-2d5b8e0f6a22'
    Author            = 'SWDist PoC'
    Description       = 'SWDist Admin-Modul: Repository, Pakete, Zuweisungen, Client-Register, Reporting (PoC). Benötigt SWDist.Agent im Nachbarordner.'
    PowerShellVersion = '5.1'
    FunctionsToExport = @(
        'Set-SWDistShare', 'Initialize-SWDistRepository',
        'New-SWDistPackage', 'Test-SWDistPackageDefinition', 'Publish-SWDistPackage', 'Get-SWDistPackage',
        'Get-SWDistAssignment', 'Add-SWDistAssignment', 'Set-SWDistAssignment', 'Suspend-SWDistAssignment', 'Resume-SWDistAssignment', 'Remove-SWDistAssignment',
        'Get-SWDistClient', 'Set-SWDistClient', 'Get-SWDistPendingClient', 'Approve-SWDistClient',
        'Get-SWDistTargetPreview', 'Get-SWDistClientStatus', 'Get-SWDistStaleClients', 'Get-SWDistPackageCompliance',
        'ConvertFrom-SWDistTierheimPackage', 'ConvertFrom-SWDistTierheimRepository', 'Import-SWDistTierheimCatalog', 'Get-SWDistTierheimClientMapping', 'Publish-SWDistBootstrap', 'Get-SWDistBootstrap', 'New-SWDistStatusReport',
        'New-SWDistSigningCertificate', 'Set-SWDistSigningCertificate', 'Enable-SWDistSigning', 'Update-SWDistSignature', 'Test-SWDistRepositorySignature',
        'New-SWDistPackageVersion', 'Get-SWDistInstallerVersion', 'Test-SWDistPackageReadiness',
        'Get-SWDistCategory', 'Add-SWDistCategory', 'Set-SWDistCategory', 'Remove-SWDistCategory', 'Get-SWDistMaintenanceWindow', 'Add-SWDistMaintenanceWindow', 'Remove-SWDistMaintenanceWindow', 'Get-SWDistRing', 'Set-SWDistRing'
    )
    CmdletsToExport   = @()
    VariablesToExport = @()
    AliasesToExport   = @()
}
