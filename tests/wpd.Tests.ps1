BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '..\wpd.psd1') -Force

    function New-TestTree {
        param([string]$Root, [string[]]$Directory = @(), [string[]]$File = @())
        foreach ($d in $Directory) { New-Item -ItemType Directory -Force -Path (Join-Path $Root $d) | Out-Null }
        foreach ($f in $File) {
            $path = Join-Path $Root $f
            New-Item -ItemType Directory -Force -Path (Split-Path $path) | Out-Null
            Set-Content -LiteralPath $path -Value '' -NoNewline
        }
    }

    function Get-Relative {
        param([string]$Root, [string[]]$Path)
        $Path | ForEach-Object { [IO.Path]::GetRelativePath($Root, $_) }
    }
}

Describe 'Find-WpdProject' {
    BeforeEach {
        $root = Join-Path $TestDrive ([guid]::NewGuid())
        New-Item -ItemType Directory -Path $root | Out-Null
    }

    It 'finds top-level projects by marker and does not list a plain root' {
        New-TestTree $root -Directory 'repos\a\.git', 'repos\b\src', 'plain\child' -File 'tools\Makefile', 'notes\src'

        $found = Get-Relative $root (Find-WpdProject -Root $root)

        $found | Should -Be @('tools', 'repos\a', 'repos\b')
    }

    It 'lists a root that is itself a project' {
        New-TestTree $root -Directory '.git'

        Get-Relative $root (Find-WpdProject -Root $root) | Should -Be @('.')
    }

    It 'inside a project lists only nested repositories, including worktree .git files' {
        New-TestTree $root `
            -Directory 'ws\.git', 'ws\inner\.git', 'ws\spec\lib', 'ws\docs\deep\.git' `
            -File 'ws\worktree\.git'

        $found = Get-Relative $root (Find-WpdProject -Root $root)

        $found | Should -Be @('ws', 'ws\inner', 'ws\worktree')
    }

    It 'follows .gitmodules paths below the top level' {
        New-TestTree $root -Directory 'dots\.git', 'dots\share\plug' -File 'dots\share\plug\.git'
        Set-Content -LiteralPath (Join-Path $root 'dots\.gitmodules') -Value "[submodule `"plug`"]`n`tpath = share/plug"

        Get-Relative $root (Find-WpdProject -Root $root) | Should -Be @('dots', 'dots\share\plug')
    }

    It 'skips dot-directories and excluded names below a root' {
        New-TestTree $root -Directory '.hidden\p\.git', 'node_modules\p\.git', 'vendor\p\.git', 'ok\.git'

        Get-Relative $root (Find-WpdProject -Root $root) | Should -Be @('ok')
    }

    It 'walks several roots' {
        $second = Join-Path $TestDrive ([guid]::NewGuid())
        New-TestTree $root -Directory 'one\.git'
        New-TestTree $second -Directory '.git'

        $found = Find-WpdProject -Root $root, $second

        $found | Should -Be @($second, (Join-Path $root 'one'))
    }
}

Describe 'Get-WpdListing' {
    It 'lists the roots first and each project once' {
        $root = Join-Path $TestDrive 'listing'
        $dots = Join-Path $TestDrive 'dots'
        New-TestTree $root -Directory 'p\.git'
        New-TestTree $dots -Directory '.git'

        Get-WpdListing -Root $root, $dots | Should -Be @($root, $dots, (Join-Path $root 'p'))
    }
}

Describe 'Get-WpdRoot' {
    BeforeEach { $saved = $env:WPD_ROOTS }
    AfterEach { $env:WPD_ROOTS = $saved }

    It 'expands ~, drops missing and duplicate roots' {
        $existing = Join-Path $TestDrive 'r1'
        New-Item -ItemType Directory -Force -Path $existing | Out-Null
        $env:WPD_ROOTS = "$existing; $existing\ ;$TestDrive\missing;~"

        Get-WpdRoot | Should -Be @($existing, $HOME.TrimEnd('\'))
    }
}

Describe 'Format-WpdLine' {
    It 'puts the absolute path before a tab and abbreviates the parent with ~' {
        $path = Join-Path $HOME 'development\pd'

        $line = InModuleScope wpd -Parameters @{ Path = $path } { Format-WpdLine $Path }
        $abs, $label = $line -split "`t", 2

        $abs | Should -Be $path
        ($label -replace "`e\[[0-9;]*m", '') | Should -Be 'pd ~\development'
    }
}

Describe 'Resolve-WpdTarget' {
    It 'resolves a directory, a file to its parent, and a missing path to nothing' {
        New-TestTree $TestDrive -File 'proj\README.md'
        $proj = Join-Path $TestDrive 'proj'

        InModuleScope wpd -Parameters @{ Proj = $proj } {
            Resolve-WpdTarget $Proj | Should -Be $Proj
            Resolve-WpdTarget (Join-Path $Proj 'README.md') | Should -Be $Proj
            Resolve-WpdTarget (Join-Path $Proj 'missing') | Should -BeNullOrEmpty
        }
    }
}

Describe 'Set-WpdManagedBlock' {
    It 'appends a block once and replaces it on later runs' {
        InModuleScope wpd {
            $first = Set-WpdManagedBlock -Content "line`r`n" -Block "$SetupMarkerStart`nold`n$SetupMarkerEnd"
            $second = Set-WpdManagedBlock -Content $first -Block "$SetupMarkerStart`nnew`n$SetupMarkerEnd"

            $first | Should -Be "line`r`n`n$SetupMarkerStart`nold`n$SetupMarkerEnd`n"
            $second | Should -Be "line`r`n`n$SetupMarkerStart`nnew`n$SetupMarkerEnd`n"
        }
    }
}
