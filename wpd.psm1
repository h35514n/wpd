#Requires -Version 7.0
Set-StrictMode -Version 3.0

$script:PreviewScript = Join-Path $PSScriptRoot 'wpd-preview.cmd'
$script:ManifestPath = Join-Path $PSScriptRoot 'wpd.psd1'

$script:DefaultRoots = '~\development;~\.dotfiles'

# A directory under a root is a project if it contains one of these. Same as
# pd's defaults. A trailing '/' means the marker must be a directory.
$script:ProjectMarkers = @(
    '.git', '.projectile', 'Makefile', 'go.mod', 'package.json',
    'pyproject.toml', 'Cargo.toml', 'src/', 'lib/'
)

# Inside a project, only a nested repository counts as another project.
# Otherwise every 'src' or 'spec' folder with a 'lib' subfolder would match.
$script:NestedProjectMarkers = @('.git', '.projectile')

$script:ExcludedNames = [Collections.Generic.HashSet[string]]::new(
    [string[]]@('node_modules', 'vendor', 'bin', 'obj', 'dist', 'tmp', 'log'),
    [StringComparer]::OrdinalIgnoreCase)

$script:ProjectMaxDepth = 5
$script:DirectoryMaxDepth = 8

$script:Color = @{
    Name  = "`e[34m"
    Path  = "`e[38;5;246m"
    Reset = "`e[0m"
}

$script:SetupMarkerStart = '# >>> wpd setup >>>'
$script:SetupMarkerEnd = '# <<< wpd setup <<<'

function ConvertFrom-WpdTildePath {
    param([Parameter(Mandatory)][string]$Path)

    if ($Path -eq '~' -or $Path -match '^~[\\/]') {
        $Path = $HOME + $Path.Substring(1)
    }
    $full = [IO.Path]::GetFullPath($Path)
    if ($full.Length -gt [IO.Path]::GetPathRoot($full).Length) {
        $full = $full.TrimEnd('\', '/')
    }
    $full
}

function ConvertTo-WpdTildePath {
    param([Parameter(Mandatory)][AllowEmptyString()][string]$Path)

    $homeDir = $HOME.TrimEnd('\')
    if ($Path -eq $homeDir) { return '~' }
    if ($Path.StartsWith("$homeDir\", [StringComparison]::OrdinalIgnoreCase)) {
        return '~' + $Path.Substring($homeDir.Length)
    }
    $Path
}

function Get-WpdRoot {
    <#
    .SYNOPSIS
      Returns the existing search roots from $env:WPD_ROOTS (semicolon-separated).
      Default: ~\development;~\.dotfiles
    #>
    [CmdletBinding()]
    param()

    $spec = if ($env:WPD_ROOTS) { $env:WPD_ROOTS } else { $script:DefaultRoots }
    $seen = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    foreach ($entry in $spec -split ';') {
        $entry = $entry.Trim()
        if (-not $entry) { continue }
        $path = ConvertFrom-WpdTildePath $entry
        if ([IO.Directory]::Exists($path) -and $seen.Add($path)) { $path }
    }
}

function Test-WpdProject {
    param(
        [Parameter(Mandatory)][string]$Path,
        [string[]]$Marker = $script:ProjectMarkers
    )

    foreach ($m in $Marker) {
        if ($m.EndsWith('/')) {
            if ([IO.Directory]::Exists([IO.Path]::Combine($Path, $m.TrimEnd('/')))) { return $true }
            continue
        }
        $candidate = [IO.Path]::Combine($Path, $m)
        if ([IO.File]::Exists($candidate) -or [IO.Directory]::Exists($candidate)) { return $true }
    }
    $false
}

function Get-WpdSubmodulePath {
    param([Parameter(Mandatory)][string]$Path)

    $file = [IO.Path]::Combine($Path, '.gitmodules')
    if (-not [IO.File]::Exists($file)) { return }
    foreach ($line in [IO.File]::ReadLines($file)) {
        if ($line -match '^\s*path\s*=\s*(.+?)\s*$') {
            $relative = $Matches[1]
            if ([IO.Path]::IsPathRooted($relative)) { continue }
            [IO.Path]::GetFullPath([IO.Path]::Combine($Path, $relative))
        }
    }
}

function Test-WpdSkippedDirectory {
    param([Parameter(Mandatory)][IO.DirectoryInfo]$Directory)

    $Directory.Name.StartsWith('.') -or
        $script:ExcludedNames.Contains($Directory.Name) -or
        $Directory.Attributes.HasFlag([IO.FileAttributes]::ReparsePoint)
}

function Get-WpdChildDirectory {
    param([Parameter(Mandatory)][string]$Path)

    try {
        foreach ($child in [IO.DirectoryInfo]::new($Path).EnumerateDirectories()) {
            if (-not (Test-WpdSkippedDirectory $child)) { $child.FullName }
        }
    } catch [UnauthorizedAccessException], [IO.IOException] {
        Write-Verbose "wpd: cannot list $Path ($($_.Exception.Message))"
    }
}

function Find-WpdProject {
    <#
    .SYNOPSIS
      Streams the absolute path of every project under the roots.
    .DESCRIPTION
      Walks each root breadth-first. Outside a project, a directory with any
      project marker is a project. Inside a project, only children with a
      .git or .projectile marker, and paths in .gitmodules, are projects.
      Skips dot-directories below a root, excluded names, and reparse points.
    #>
    [CmdletBinding()]
    param([string[]]$Root = @(Get-WpdRoot))

    $visited = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    $queue = [Collections.Generic.Queue[Tuple[string, int, bool]]]::new()
    foreach ($r in $Root) {
        if ($visited.Add($r)) { $queue.Enqueue([Tuple]::Create($r, 0, $false)) }
    }

    while ($queue.Count -gt 0) {
        $item = $queue.Dequeue()
        $path = $item.Item1
        $depth = $item.Item2
        $inProject = $item.Item3

        $marker = if ($inProject) { $script:NestedProjectMarkers } else { $script:ProjectMarkers }
        $isProject = Test-WpdProject -Path $path -Marker $marker
        if ($isProject) { $path }
        if ($inProject -and -not $isProject) { continue }

        if ($isProject) {
            foreach ($sub in Get-WpdSubmodulePath $path) {
                $name = [IO.Path]::GetFileName($sub)
                if ($script:ExcludedNames.Contains($name)) { continue }
                if ([IO.Directory]::Exists($sub) -and $visited.Add($sub)) {
                    $queue.Enqueue([Tuple]::Create($sub, $depth + 1, $true))
                }
            }
        }

        if ($depth -ge $script:ProjectMaxDepth) { continue }
        foreach ($child in Get-WpdChildDirectory $path) {
            if ($visited.Add($child)) {
                $queue.Enqueue([Tuple]::Create($child, $depth + 1, ($inProject -or $isProject)))
            }
        }
    }
}

function Get-WpdDirectory {
    <#
    .SYNOPSIS
      Streams every directory under the roots, breadth-first, with the same
      skip rules as Find-WpdProject.
    #>
    [CmdletBinding()]
    param([string[]]$Root = @(Get-WpdRoot))

    $queue = [Collections.Generic.Queue[Tuple[string, int]]]::new()
    foreach ($r in $Root) { $queue.Enqueue([Tuple]::Create($r, 0)) }

    while ($queue.Count -gt 0) {
        $item = $queue.Dequeue()
        $item.Item1
        if ($item.Item2 -ge $script:DirectoryMaxDepth) { continue }
        foreach ($child in Get-WpdChildDirectory $item.Item1) {
            $queue.Enqueue([Tuple]::Create($child, $item.Item2 + 1))
        }
    }
}

function Get-WpdListing {
    <#
    .SYNOPSIS
      Streams the picker entries: the roots first, then each project once.
    #>
    [CmdletBinding()]
    param([string[]]$Root = @(Get-WpdRoot))

    $emitted = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    foreach ($r in $Root) {
        if ($emitted.Add($r)) { $r }
    }
    foreach ($p in Find-WpdProject -Root $Root) {
        if ($emitted.Add($p)) { $p }
    }
}

function Format-WpdLine {
    <#
    .SYNOPSIS
      Formats a path as an fzf line: "<abs path><TAB><name> <~ parent>".
      fzf shows and searches only the part after the tab.
    #>
    param([Parameter(Mandatory, ValueFromPipeline)][string]$Path)

    process {
        $name = [IO.Path]::GetFileName($Path)
        $parent = [IO.Path]::GetDirectoryName($Path)
        if (-not $name) { $name = $Path; $parent = '' }
        $c = $script:Color
        "$Path`t$($c.Name)$name$($c.Reset) $($c.Path)$(ConvertTo-WpdTildePath $parent)$($c.Reset)"
    }
}

function Write-WpdList {
    <#
    .SYNOPSIS
      Writes picker lines to stdout. fzf's ctrl-h reload calls this with
      -Directory in a child pwsh.
    #>
    [CmdletBinding()]
    param([switch]$Directory)

    [Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)
    & { if ($Directory) { Get-WpdDirectory } else { Get-WpdListing } } | ForEach-Object {
        [Console]::Out.WriteLine((Format-WpdLine $_))
    }
}

function Get-WpdFzfArgument {
    param(
        [string]$Query,
        [switch]$SelectOne
    )

    # fzf runs preview and reload commands as: cmd /s/c "<command>".
    # --with-shell pins that even if $SHELL is set (for example by Git Bash).
    $preview = "`"$script:PreviewScript`" {1}"
    $manifest = $script:ManifestPath.Replace("'", "''")
    $reload = "pwsh -NoProfile -NonInteractive -Command `"Import-Module '$manifest'; Write-WpdList -Directory`""

    $fzfArgs = @(
        '--with-shell=cmd /s/c'
        '--ansi'
        # Muted current-line highlight; the terminal theme's default is too bright.
        '--color=bg+:#3b4048,fg+:#e6e6e6,hl:#e5c07b,hl+:#e5c07b,gutter:-1'
        '--cycle'
        '--exact'
        '--no-multi'
        '--reverse'
        "--delimiter=`t"
        '--with-nth=2..'
        '--prompt=wpd> '
        "--preview=$preview"
        '--preview-window=right,60%,<50(bottom,80%)'
        '--bind=ctrl-b:preview-up'
        '--bind=ctrl-f:preview-down'
        "--bind=ctrl-h:change-prompt(dirs> )+reload:$reload"
    )
    if ($Query) { $fzfArgs += "--query=$Query" }
    if ($SelectOne) { $fzfArgs += '--select-1', '--exit-0' }
    $fzfArgs
}

function Invoke-WpdPicker {
    <#
    .SYNOPSIS
      Opens fzf over the projects under the roots and returns the selected
      absolute path, or nothing if cancelled.
    #>
    [CmdletBinding()]
    param(
        [string]$Query,
        [switch]$SelectOne
    )

    if (-not (Get-Command fzf -CommandType Application -ErrorAction SilentlyContinue)) {
        throw 'wpd: fzf is not on PATH. Install it with: scoop install fzf'
    }

    $fzfArgs = Get-WpdFzfArgument -Query $Query -SelectOne:$SelectOne
    $previousEncoding = [Console]::OutputEncoding
    [Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)
    try {
        $selection = Get-WpdListing | Format-WpdLine | fzf @fzfArgs
        $exitCode = $LASTEXITCODE
    } finally {
        [Console]::OutputEncoding = $previousEncoding
    }

    if ($exitCode -ne 0 -or -not $selection) { return }
    (@($selection)[0] -split "`t", 2)[0]
}

function Resolve-WpdTarget {
    <#
    .SYNOPSIS
      Resolves a path argument to a directory. A file resolves to its parent.
      Returns nothing if the path does not exist.
    #>
    param([Parameter(Mandatory)][string]$Target)

    $expanded = if ($Target -eq '~' -or $Target -match '^~[\\/]') { $HOME + $Target.Substring(1) } else { $Target }
    $path = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($expanded)
    if ([IO.Directory]::Exists($path)) { return [IO.Path]::GetFullPath($path) }
    if ([IO.File]::Exists($path)) { return [IO.Path]::GetDirectoryName([IO.Path]::GetFullPath($path)) }
}

function wpd {
    <#
    .SYNOPSIS
      Changes to a project directory.
    .DESCRIPTION
      wpd            Pick a project under the roots with fzf.
      wpd <path>     Change to <path>, or to its parent if it is a file.
                     If <path> does not exist, open the picker with it as
                     the query (a single match is chosen at once).
      wpd - / wpd +  Go back / forward in the location history.

      In the picker: ctrl-h lists every directory under the roots;
      ctrl-b / ctrl-f scroll the preview.
    #>
    $target = ($args -join ' ').Trim()

    if ($target -eq '-' -or $target -eq '+') {
        Set-Location $target
        return
    }

    $destination = if (-not $target) {
        Invoke-WpdPicker
    } else {
        $resolved = Resolve-WpdTarget $target
        if ($resolved) { $resolved } else { Invoke-WpdPicker -Query $target -SelectOne }
    }

    if ($destination) { Set-Location -LiteralPath $destination }
}

function Enable-WpdKeyHandler {
    <#
    .SYNOPSIS
      Binds a PSReadLine key (default Ctrl+h) to the wpd picker.
      Call it after any Set-PSReadLineOption -EditMode, which resets bindings.
    #>
    [CmdletBinding()]
    param([string]$Chord = 'Ctrl+h')

    if (-not (Get-Module PSReadLine)) {
        Write-Warning 'wpd: PSReadLine is not loaded; key handler not bound.'
        return
    }

    $handler = {
        $destination = Invoke-WpdPicker
        if ($destination) { Set-Location -LiteralPath $destination }
        [Microsoft.PowerShell.PSConsoleReadLine]::InvokePrompt()
    }
    $common = @{
        Chord            = $Chord
        BriefDescription = 'wpd'
        Description      = 'Pick a project with wpd and change to it'
        ScriptBlock      = $handler
    }

    if ((Get-PSReadLineOption).EditMode -eq 'Vi') {
        Set-PSReadLineKeyHandler @common -ViMode Insert
        Set-PSReadLineKeyHandler @common -ViMode Command
    } else {
        Set-PSReadLineKeyHandler @common
    }
}

function Get-WpdSetupBlock {
    param([string]$Chord = 'Ctrl+h')

    $manifest = $script:ManifestPath.Replace("'", "''")
    @(
        $script:SetupMarkerStart
        "Import-Module '$manifest'"
        "Enable-WpdKeyHandler -Chord '$Chord'"
        $script:SetupMarkerEnd
    ) -join "`n"
}

function Set-WpdManagedBlock {
    param(
        [Parameter(Mandatory)][AllowEmptyString()][string]$Content,
        [Parameter(Mandatory)][string]$Block
    )

    $start = $Content.IndexOf($script:SetupMarkerStart)
    $end = $Content.IndexOf($script:SetupMarkerEnd)
    if ($start -ge 0 -and $end -ge $start) {
        $end += $script:SetupMarkerEnd.Length
        if ($end -lt $Content.Length -and $Content[$end] -eq "`r") { $end++ }
        if ($end -lt $Content.Length -and $Content[$end] -eq "`n") { $end++ }
        return $Content.Substring(0, $start) + $Block + "`n" + $Content.Substring($end)
    }

    if ($Content -eq '') { return $Block + "`n" }
    if (-not $Content.EndsWith("`n")) { $Content += "`n" }
    $Content + "`n" + $Block + "`n"
}

function Install-WpdProfile {
    <#
    .SYNOPSIS
      Writes (or updates) a managed wpd block in a PowerShell profile file.
    .PARAMETER Path
      Profile file to edit. Default: $PROFILE.
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param(
        [string]$Path = $PROFILE,
        [string]$Chord = 'Ctrl+h'
    )

    $current = if ([IO.File]::Exists($Path)) { [IO.File]::ReadAllText($Path) } else { '' }
    $next = Set-WpdManagedBlock -Content $current -Block (Get-WpdSetupBlock -Chord $Chord)
    if ($next -eq $current) {
        Write-Host "wpd setup in $Path is up to date."
        return
    }
    if ($PSCmdlet.ShouldProcess($Path, 'Write wpd setup block')) {
        [IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($Path)) | Out-Null
        [IO.File]::WriteAllText($Path, $next)
        Write-Host "Installed wpd setup in $Path. Open a new shell to activate it."
    }
}

Export-ModuleMember -Function @(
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
