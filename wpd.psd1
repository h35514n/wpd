@{
    RootModule           = 'wpd.psm1'
    ModuleVersion        = '0.1.0'
    GUID                 = '6f0f3d9e-5c1a-4f57-9d6e-3b2a7c8e41d2'
    Author               = 'J.M. Romer'
    Copyright            = '(c) 2026 J.M. Romer. Apache-2.0.'
    Description          = 'Fuzzy project switcher for PowerShell, after pd. Picks a project with fzf and changes to it.'
    PowerShellVersion    = '7.0'
    CompatiblePSEditions = @('Core')
    FunctionsToExport    = @(
        'wpd'
        'Invoke-WpdPicker'
        'Get-WpdRoot'
        'Find-WpdProject'
        'Get-WpdDirectory'
        'Get-WpdListing'
        'Write-WpdList'
        'Enable-WpdKeyHandler'
        'Install-WpdProfile'
    )
    CmdletsToExport      = @()
    VariablesToExport    = @()
    AliasesToExport      = @()
    PrivateData          = @{
        PSData = @{
            Tags = @('fzf', 'cd', 'projects')
        }
    }
}
