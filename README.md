# wpd

`wpd` is a fuzzy project switcher for PowerShell 7 on Windows. It finds the projects under a few root directories,
shows them in [fzf](https://github.com/junegunn/fzf) with a README or tree preview, and changes to the one you pick.

It is a small Windows counterpart to [pd](https://github.com/h35514n/pd). Unlike `pd`, it keeps no history, has no
frecency ranking, and searches only its roots, not all of `$HOME`.

## Requirements

- PowerShell 7
- `fzf` (required)
- `glow`, `bat`, `eza` (optional, for previews)

```powershell
scoop install fzf glow bat eza
```

## Install

```powershell
Import-Module ~\development\wpd\wpd.psd1
Install-WpdProfile
```

`Install-WpdProfile` adds this block to `$PROFILE`, or updates it if it is already there:

```powershell
# >>> wpd setup >>>
Import-Module 'C:\Users\<you>\development\wpd\wpd.psd1'
Enable-WpdKeyHandler -Chord 'Ctrl+h'
# <<< wpd setup <<<
```

Use `-Path` to write the block to another file, and `-Chord` to choose another key. The block must run after any
`Set-PSReadLineOption -EditMode`, because that command resets key bindings. Open a new shell to activate it.

## Usage

| Command | Effect |
|---|---|
| `wpd` or Ctrl+h | Pick a project and change to it. |
| `wpd <path>` | Change to `<path>`, or to its parent if it is a file. |
| `wpd <text>` | If `<text>` is not a path, open the picker with `<text>` as the query. A single match is chosen at once. |
| `wpd -`, `wpd +` | Go back or forward in the location history. |

Keys in the picker:

| Key | Effect |
|---|---|
| Ctrl+h | Replace the list with every directory under the roots. |
| Ctrl+b, Ctrl+f | Scroll the preview up or down. |
| Enter | Change to the selected entry. |
| Esc | Cancel. |

Ctrl+h replaces the PSReadLine default for that key, which deletes the previous character. Backspace still does that.

## Configuration

| Variable | Default | Meaning |
|---|---|---|
| `WPD_ROOTS` | `~\development;~\.dotfiles` | Semicolon-separated search roots. Missing roots are skipped. |

## How it finds projects

`wpd` walks each root breadth-first on every call. A scan of 83 projects takes about 0.4 s, and results stream into
fzf, so there is no cache.

- Outside a project, a directory is a project if it contains one of these markers: `.git`, `.projectile`, `Makefile`,
  `go.mod`, `package.json`, `pyproject.toml`, `Cargo.toml`, `src\`, `lib\`. These are the `pd` defaults.
- Inside a project, only a child with `.git` or `.projectile` is another project. A `.git` file counts, so worktrees
  and submodules are found. Paths listed in `.gitmodules` are also included.
- A root that is itself a project is listed as a project.
- The walk skips dot-directories below a root, reparse points, and `node_modules`, `vendor`, `bin`, `obj`, `dist`,
  `tmp`, `log`. It stops at depth 5 (depth 8 for the Ctrl+h directory list).

## Preview

fzf runs `wpd-preview.cmd` through `cmd.exe` for the highlighted entry:

1. `README.md`: rendered with `glow`, else `bat`, else printed as text.
2. Other `README*` files: `bat`, else printed as text.
3. No README: `eza --tree -L2`, else `dir /b`.

The preview is a `.cmd` script because each `pwsh` start costs about 700 ms, against about 100 ms for `cmd`.

## Tests

```powershell
Install-Module Pester -MinimumVersion 5.5 -Scope CurrentUser
Invoke-Pester .\tests
```

## License

Apache-2.0. See [LICENSE](LICENSE).
